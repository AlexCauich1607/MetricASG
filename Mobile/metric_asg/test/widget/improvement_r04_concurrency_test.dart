import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/features/analysis/data/analysis_repository.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
import 'package:metric_asg/features/improvement/data/improvement_repository.dart';
import 'package:metric_asg/features/improvement/models/improvement_models.dart';
import 'package:metric_asg/features/improvement/presentation/improvement_screen.dart';

import '../fixtures/api_fixtures.dart';

class _MutableAuthNotifier extends AuthStateNotifier {
  _MutableAuthNotifier(super.ref, AuthState initial) {
    state = initial;
  }

  void setTestState(AuthState next) => state = next;
}

class _MutableCompanyNotifier extends CompanyContextNotifier {
  _MutableCompanyNotifier(super.ref, CompanyContextState initial) {
    state = initial;
  }

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {}

  void setTestState(CompanyContextState next) => state = next;
}

class _QueuedImprovementRepo extends ImprovementRepository {
  _QueuedImprovementRepo(super.client);

  final List<Completer<ImprovementAction>> statusCompleters = [];
  final List<Completer<List<AiRecommendationItem>>> generateCompleters = [];
  final List<Completer<void>> reviewCompleters = [];

  int statusCalls = 0;
  int generateCalls = 0;
  int reviewCalls = 0;

  @override
  Future<ImprovementAction> updateActionStatus({
    required int evaluationId,
    required int actionId,
    required ImprovementStatus status,
  }) {
    statusCalls++;
    final c = Completer<ImprovementAction>();
    statusCompleters.add(c);
    return c.future;
  }

  @override
  Future<List<AiRecommendationItem>> generateAiRecommendations(
    int evaluationId,
  ) {
    generateCalls++;
    final c = Completer<List<AiRecommendationItem>>();
    generateCompleters.add(c);
    return c.future;
  }

  @override
  Future<void> reviewAiRecommendation({
    required int evaluationId,
    required int recommendationId,
    required String decision,
    String? description,
    ImprovementPriority? priority,
    String? responsible,
    DateTime? targetDate,
  }) {
    reviewCalls++;
    final c = Completer<void>();
    reviewCompleters.add(c);
    return c.future;
  }
}

ImprovementAction _makeAction(int id, int evalId) =>
    ImprovementAction.fromJson({
      ...fixtureImprovementActionJson,
      'id': id,
      'evaluation_id': evalId,
      'title': 'Acción $id',
      'status': 'PENDING',
    });

AiRecommendationItem _makeRec(int id) => AiRecommendationItem(
  id: id,
  title: 'Propuesta IA $id',
  description: 'Detalle IA $id',
  gapDescription: 'Brecha IA $id',
  priority: ImprovementPriority.medium,
  status: AiRecommendationStatus.pending,
);

EvaluationResult _makeResult(int evalId) => EvaluationResult.fromJson({
  ...fixtureLatestResultsJson,
  'evaluation_id': evalId,
});

HistoryEvaluationItem _makeHistory(int evalId) => HistoryEvaluationItem(
  evaluationId: evalId,
  date: DateTime(2026, 12, 1),
  globalScore: 7.5,
  ambits: const [],
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  group('M12.14-R01 DT-M12-05/06/07/13 concurrency in Improvement', () {
    testWidgets(
      '_updateStatus lock ownership survives company A->B->A switch without pump and stale completion/error does not unlock new op',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(753, 1205));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final client = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        );
        final repo = _QueuedImprovementRepo(client);
        late _MutableCompanyNotifier companyNotifier;

        final membershipA = UserCompanyMembership(
          membershipId: 1,
          companyId: 1,
          companyName: 'Empresa A',
          role: CompanyRole.companyAdmin,
          joinedAt: DateTime(2026, 1, 1),
        );
        final membershipB = UserCompanyMembership(
          membershipId: 2,
          companyId: 2,
          companyName: 'Empresa B',
          role: CompanyRole.companyAdmin,
          joinedAt: DateTime(2026, 1, 1),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              apiClientProvider.overrideWithValue(client),
              improvementRepositoryProvider.overrideWithValue(repo),
              authStateProvider.overrideWith(
                (ref) => _MutableAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: StoredUserSummary(
                      id: 1,
                      name: 'Alex',
                      email: 'a@b.com',
                      role: 'user',
                    ),
                  ),
                ),
              ),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _MutableCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [membershipA, membershipB],
                    selectedCompanyId: 1,
                    contextRevision: 1,
                  ),
                );
                return companyNotifier;
              }),
              completedEvaluationsForPlanProvider.overrideWith(
                (ref) async => [_makeHistory(10)],
              ),
              improvementPlanBundleProvider.overrideWith(
                (ref, evalId) async => ImprovementPlanBundle(
                  evaluationId: evalId,
                  actions: [_makeAction(1, evalId)],
                  progress: ImprovementProgress(
                    evaluationId: evalId,
                    total: 1,
                    pending: 1,
                    inProgress: 0,
                    completed: 0,
                    cancelled: 0,
                    progressPercentage: 0,
                  ),
                ),
              ),
              latestAnalysisResultProvider.overrideWith(
                (ref) async => _makeResult(10),
              ),
              evaluationResultByIdProvider(10).overrideWith(
                (ref) async => _makeResult(10),
              ),
              evaluationResultByIdProvider(20).overrideWith(
                (ref) async => _makeResult(20),
              ),
              aiRecommendationsProvider.overrideWith((ref, evalId) async => []),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const ImprovementScreen(
                initialTab: ImprovementInitialTab.plan,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Start op 1 on action 1 in context revision 1 via status menu
        await tester.ensureVisible(find.byIcon(Icons.more_vert_rounded).first);
        await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('En progreso').last);
        await tester.pump();
        expect(repo.statusCalls, 1);

        // Switch company A -> B -> A without intermediate pump (contextRevision: 1 -> 2 -> 3)
        companyNotifier.setTestState(
          CompanyContextState(
            memberships: [membershipA, membershipB],
            selectedCompanyId: 2,
            contextRevision: 2,
          ),
        );
        companyNotifier.setTestState(
          CompanyContextState(
            memberships: [membershipA, membershipB],
            selectedCompanyId: 1,
            contextRevision: 3,
          ),
        );
        await tester.pumpAndSettle();

        // Visual lock was retired by context change; start op 2 in rev 3
        await tester.ensureVisible(find.byIcon(Icons.more_vert_rounded).first);
        await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('En progreso').last);
        await tester.pump();
        expect(repo.statusCalls, 2);

        // Complete op 1 with ApiException -> must NOT show snackbar or release op 2's lock
        repo.statusCompleters[0].completeError(
          const ApiException(statusCode: 500, message: 'Error obsoleto'),
        );
        await tester.pump();
        expect(find.text('Error obsoleto'), findsNothing);

        // Op 2's lock is still active: menu is disabled while updating
        await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
        await tester.pump();
        expect(repo.statusCalls, 2);

        // Complete op 2 cleanly
        repo.statusCompleters[1].complete(_makeAction(1, 10));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '_generate lock ownership survives company switch and stale error/completion does not unlock new op',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(753, 1205));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final client = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        );
        final repo = _QueuedImprovementRepo(client);
        late _MutableCompanyNotifier companyNotifier;

        final membershipA = UserCompanyMembership(
          membershipId: 1,
          companyId: 1,
          companyName: 'Empresa A',
          role: CompanyRole.companyAdmin,
          joinedAt: DateTime(2026, 1, 1),
        );
        final membershipB = UserCompanyMembership(
          membershipId: 2,
          companyId: 2,
          companyName: 'Empresa B',
          role: CompanyRole.companyAdmin,
          joinedAt: DateTime(2026, 1, 1),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              apiClientProvider.overrideWithValue(client),
              improvementRepositoryProvider.overrideWithValue(repo),
              authStateProvider.overrideWith(
                (ref) => _MutableAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: StoredUserSummary(
                      id: 1,
                      name: 'Alex',
                      email: 'a@b.com',
                      role: 'user',
                    ),
                  ),
                ),
              ),
              companyContextProvider.overrideWith((ref) {
                companyNotifier = _MutableCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [membershipA, membershipB],
                    selectedCompanyId: 1,
                    contextRevision: 1,
                  ),
                );
                return companyNotifier;
              }),
              completedEvaluationsForPlanProvider.overrideWith(
                (ref) async => [_makeHistory(10)],
              ),
              latestAnalysisResultProvider.overrideWith(
                (ref) async => _makeResult(10),
              ),
              evaluationResultByIdProvider(10).overrideWith(
                (ref) async => _makeResult(10),
              ),
              evaluationResultByIdProvider(20).overrideWith(
                (ref) async => _makeResult(20),
              ),
              aiRecommendationsProvider.overrideWith((ref, evalId) async => []),
              improvementPlanBundleProvider.overrideWith(
                (ref, evalId) async => null,
              ),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const ImprovementScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Generar recomendaciones IA'));
        await tester.tap(find.text('Generar recomendaciones IA'));
        await tester.pump();
        expect(repo.generateCalls, 1);

        // Switch company A -> B -> A without intermediate pump
        companyNotifier.setTestState(
          CompanyContextState(
            memberships: [membershipA, membershipB],
            selectedCompanyId: 2,
            contextRevision: 2,
          ),
        );
        companyNotifier.setTestState(
          CompanyContextState(
            memberships: [membershipA, membershipB],
            selectedCompanyId: 1,
            contextRevision: 3,
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Generar recomendaciones IA'));
        await tester.tap(find.text('Generar recomendaciones IA'));
        await tester.pump();
        expect(repo.generateCalls, 2);

        // Old generate fails -> must not show message or clear new lock
        repo.generateCompleters[0].completeError(
          const ApiException(statusCode: 500, message: 'IA obsoleta'),
        );
        await tester.pump();
        expect(find.text('IA obsoleta'), findsNothing);
        expect(find.text('Generando...'), findsOneWidget);

        repo.generateCompleters[1].complete(const []);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '_rejectRecommendation guards confirmation phase, prevents duplicates, and aborts if context changes before confirm',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(753, 1205));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final client = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        );
        final repo = _QueuedImprovementRepo(client);
        late _MutableAuthNotifier authNotifier;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              apiClientProvider.overrideWithValue(client),
              improvementRepositoryProvider.overrideWithValue(repo),
              authStateProvider.overrideWith((ref) {
                authNotifier = _MutableAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: StoredUserSummary(
                      id: 1,
                      name: 'Alex',
                      email: 'a@b.com',
                      role: 'user',
                    ),
                  ),
                );
                return authNotifier;
              }),
              companyContextProvider.overrideWith(
                (ref) => _MutableCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [
                      UserCompanyMembership(
                        membershipId: 1,
                        companyId: 1,
                        companyName: 'Empresa A',
                        role: CompanyRole.companyAdmin,
                        joinedAt: DateTime(2026, 1, 1),
                      ),
                    ],
                    selectedCompanyId: 1,
                    contextRevision: 1,
                  ),
                ),
              ),
              completedEvaluationsForPlanProvider.overrideWith(
                (ref) async => [_makeHistory(10)],
              ),
              latestAnalysisResultProvider.overrideWith(
                (ref) async => _makeResult(10),
              ),
              evaluationResultByIdProvider(10).overrideWith(
                (ref) async => _makeResult(10),
              ),
              evaluationResultByIdProvider(20).overrideWith(
                (ref) async => _makeResult(20),
              ),
              aiRecommendationsProvider.overrideWith(
                (ref, evalId) async => [_makeRec(50)],
              ),
              improvementPlanBundleProvider.overrideWith(
                (ref, evalId) async => null,
              ),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const ImprovementScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open reject confirmation
        await tester.drag(find.byType(ListView).first, const Offset(0, -800));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Rechazar'));
        await tester.tap(find.text('Rechazar'));
        await tester.pumpAndSettle();
        expect(find.text('Descartar recomendación'), findsOneWidget);

        // Session changes (same user, new authGeneration) while dialog is open
        client.bumpGeneration();
        authNotifier.setTestState(
          const AuthState(
            status: AuthStatus.authenticated,
            user: StoredUserSummary(
              id: 1,
              name: 'Alex Relogin',
              email: 'a@b.com',
              role: 'user',
            ),
          ),
        );

        // Confirming stale dialog must NOT fire reviewAiRecommendation
        await tester.tap(find.widgetWithText(FilledButton, 'Rechazar'));
        await tester.pumpAndSettle();
        expect(repo.reviewCalls, 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AUD-M12-02: Plan evaluation A -> B -> A within same company invalidates stale _updateStatus error & preserves new lock, while ordinary refresh keeps active op',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(753, 1205));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final client = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        );
        final repo = _QueuedImprovementRepo(client);
        late WidgetRef capturedRef;

        final membershipA = UserCompanyMembership(
          membershipId: 1,
          companyId: 1,
          companyName: 'Empresa A',
          role: CompanyRole.companyAdmin,
          joinedAt: DateTime(2026, 1, 1),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              apiClientProvider.overrideWithValue(client),
              improvementRepositoryProvider.overrideWithValue(repo),
              authStateProvider.overrideWith(
                (ref) => _MutableAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: StoredUserSummary(
                      id: 1,
                      name: 'Alex',
                      email: 'a@b.com',
                      role: 'user',
                    ),
                  ),
                ),
              ),
              companyContextProvider.overrideWith(
                (ref) => _MutableCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [membershipA],
                    selectedCompanyId: 1,
                    contextRevision: 1,
                  ),
                ),
              ),
              completedEvaluationsForPlanProvider.overrideWith(
                (ref) async => [_makeHistory(10), _makeHistory(20)],
              ),
              improvementPlanBundleProvider.overrideWith(
                (ref, evalId) async => ImprovementPlanBundle(
                  evaluationId: evalId,
                  actions: [_makeAction(evalId, evalId)],
                  progress: ImprovementProgress(
                    evaluationId: evalId,
                    total: 1,
                    pending: 1,
                    inProgress: 0,
                    completed: 0,
                    cancelled: 0,
                    progressPercentage: 0,
                  ),
                ),
              ),
              latestAnalysisResultProvider.overrideWith(
                (ref) async => _makeResult(10),
              ),
              evaluationResultByIdProvider(10).overrideWith(
                (ref) async => _makeResult(10),
              ),
              evaluationResultByIdProvider(20).overrideWith(
                (ref) async => _makeResult(20),
              ),
              aiRecommendationsProvider.overrideWith((ref, evalId) async => []),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  return const ImprovementScreen(
                    initialTab: ImprovementInitialTab.plan,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Start op 1 in evaluation 10
        await tester.ensureVisible(find.byIcon(Icons.more_vert_rounded).first);
        await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('En progreso').last);
        await tester.pump();
        expect(repo.statusCalls, 1);

        // Switch evaluation 10 -> 20 -> 10 within SAME company
        await tester.drag(find.byType(ListView).first, const Offset(0, 400));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Cambiar evaluación'));
        await tester.tap(find.text('Cambiar evaluación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Evaluación #20'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Cambiar evaluación'));
        await tester.tap(find.text('Cambiar evaluación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Evaluación #10'));
        await tester.pumpAndSettle();

        // Start op 2 in fresh evaluation 10 revision
        await tester.drag(find.byType(ListView).first, const Offset(0, -400));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byIcon(Icons.more_vert_rounded).first);
        await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('En progreso').last);
        await tester.pump();
        expect(repo.statusCalls, 2);

        // Ordinary refresh of same evaluation 10 must NOT clear op 2's lock
        capturedRef.invalidate(improvementPlanBundleProvider(10));
        await tester.pump();

        // Stale op 1 fails -> must NOT show snackbar or clear op 2's lock
        repo.statusCompleters[0].completeError(
          const ApiException(statusCode: 500, message: 'Error eval 10 viejo'),
        );
        await tester.pump();
        expect(find.text('Error eval 10 viejo'), findsNothing);

        // Op 2 is still locked
        await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
        await tester.pump();
        expect(repo.statusCalls, 2);

        repo.statusCompleters[1].complete(_makeAction(10, 10));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'HU-076 T02 DT-M12-13: _openLinkedActionFromRecommendation ignora apertura obsoleta tras A->B->A y preserva lock de nueva operación',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(753, 1205));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final client = ApiClient(
          baseUri: Uri.parse('https://api.metricasg.test'),
          sessionStore: InMemorySessionStore(),
        );
        final repo = _QueuedImprovementRepo(client);
        final bundleCompleters = <int, List<Completer<ImprovementPlanBundle>>>{
          10: [],
          20: [],
        };
        var bundleCalls10 = 0;

        final membershipA = UserCompanyMembership(
          membershipId: 1,
          companyId: 1,
          companyName: 'Empresa A',
          role: CompanyRole.companyAdmin,
          joinedAt: DateTime(2026, 1, 1),
        );

        final linkedRec10 = AiRecommendationItem(
          id: 501,
          title: 'Rec vinculada 10',
          description: 'Detalle 10',
          gapDescription: 'Brecha 10',
          priority: ImprovementPriority.medium,
          status: AiRecommendationStatus.accepted,
          improvementActionId: 701,
        );
        final linkedAction10 = ImprovementAction.fromJson({
          ...fixtureImprovementActionJson,
          'id': 701,
          'evaluation_id': 10,
          'ai_recommendation_id': 501,
          'title': 'Acción vinculada 701',
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              apiClientProvider.overrideWithValue(client),
              improvementRepositoryProvider.overrideWithValue(repo),
              authStateProvider.overrideWith(
                (ref) => _MutableAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: StoredUserSummary(
                      id: 1,
                      name: 'Alex',
                      email: 'a@b.com',
                      role: 'user',
                    ),
                  ),
                ),
              ),
              companyContextProvider.overrideWith(
                (ref) => _MutableCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [membershipA],
                    selectedCompanyId: 1,
                    contextRevision: 1,
                  ),
                ),
              ),
              completedEvaluationsForPlanProvider.overrideWith(
                (ref) async => [_makeHistory(10), _makeHistory(20)],
              ),
              improvementPlanBundleProvider.overrideWith((ref, evalId) {
                if (evalId == 10) {
                  bundleCalls10++;
                  final c = Completer<ImprovementPlanBundle>();
                  bundleCompleters[10]!.add(c);
                  return c.future;
                }
                return Future.value(
                  ImprovementPlanBundle(
                    evaluationId: evalId,
                    actions: const [],
                    progress: ImprovementProgress(
                      evaluationId: evalId,
                      total: 0,
                      pending: 0,
                      inProgress: 0,
                      completed: 0,
                      cancelled: 0,
                      progressPercentage: 0,
                    ),
                  ),
                );
              }),
              latestAnalysisResultProvider.overrideWith(
                (ref) async => _makeResult(10),
              ),
              evaluationResultByIdProvider(10).overrideWith(
                (ref) async => _makeResult(10),
              ),
              evaluationResultByIdProvider(20).overrideWith(
                (ref) async => _makeResult(20),
              ),
              evaluationResultByIdProvider(10).overrideWith(
                (ref) async => _makeResult(10),
              ),
              evaluationResultByIdProvider(20).overrideWith(
                (ref) async => _makeResult(20),
              ),
              aiRecommendationsProvider(10).overrideWith(
                (ref) async => [linkedRec10],
              ),
              aiRecommendationsProvider(20).overrideWith(
                (ref) async => const <AiRecommendationItem>[],
              ),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: const ImprovementScreen(
                initialTab: ImprovementInitialTab.recommendations,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Iniciar apertura vinculada (op 1) en evaluación 10.
        final recScrollable =
            find
                .descendant(
                  of: find.byType(TabBarView),
                  matching: find.byType(Scrollable),
                )
                .first;
        await tester.drag(recScrollable, const Offset(0, -900));
        await tester.pumpAndSettle();
        final openLinkedBtn = find.text('Ver acción de mejora');
        await tester.ensureVisible(openLinkedBtn);
        await tester.pumpAndSettle();
        await tester.tap(openLinkedBtn);
        await tester.pump();
        expect(bundleCalls10, 1);

        // Cambiar a Plan de mejora y hacer cambio de evaluación 10 -> 20 -> 10.
        await tester.tap(find.text('Plan de mejora'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Cambiar evaluación'));
        await tester.tap(find.text('Cambiar evaluación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Evaluación #20'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Cambiar evaluación'));
        await tester.tap(find.text('Cambiar evaluación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Evaluación #10'));
        await tester.pump();

        // Volver a Recomendaciones e iniciar op 2 en la revisión fresca de evaluación 10.
        await tester.tap(find.text('Recomendaciones'));
        await tester.pumpAndSettle();
        final recScrollable2 =
            find
                .descendant(
                  of: find.byType(TabBarView),
                  matching: find.byType(Scrollable),
                )
                .first;
        await tester.drag(recScrollable2, const Offset(0, -900));
        await tester.pumpAndSettle();
        final openLinkedBtn2 = find.text('Ver acción de mejora');
        await tester.ensureVisible(openLinkedBtn2);
        await tester.pumpAndSettle();
        await tester.tap(openLinkedBtn2);
        await tester.pump();

        // Si el lock viejo no se limpió en cambio de evaluación, op 2 ni siquiera iniciará (RED).
        expect(bundleCalls10, 2);

        // Completar op 1 obsoleta con éxito -> NO debe abrir diálogo ni liberar el lock de op 2.
        bundleCompleters[10]![0].complete(
          ImprovementPlanBundle(
            evaluationId: 10,
            actions: [linkedAction10],
            progress: const ImprovementProgress(
              evaluationId: 10,
              total: 1,
              pending: 1,
              inProgress: 0,
              completed: 0,
              cancelled: 0,
              progressPercentage: 0,
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Detalles de la acción'), findsNothing);

        // El lock de op 2 sigue activo: otro tap no debe disparar op 3.
        await tester.tap(find.text('Ver acción de mejora'));
        await tester.pump();
        expect(bundleCalls10, 2);

        // Completar op 2 vigente -> abre diálogo de detalle de la acción vinculada.
        bundleCompleters[10]![1].complete(
          ImprovementPlanBundle(
            evaluationId: 10,
            actions: [linkedAction10],
            progress: const ImprovementProgress(
              evaluationId: 10,
              total: 1,
              pending: 1,
              inProgress: 0,
              completed: 0,
              cancelled: 0,
              progressPercentage: 0,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Detalles de la acción'), findsOneWidget);
        expect(find.text('Acción vinculada 701'), findsWidgets);

        await tester.tap(find.text('Cerrar'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
