import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:metric_asg/app/config/env.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
import 'package:metric_asg/features/analysis/data/analysis_repository.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
import 'package:metric_asg/features/analysis/presentation/analysis_screen.dart';
import 'package:metric_asg/features/evidence/data/evidence_repository.dart';
import 'package:metric_asg/features/evidence/models/evaluation_evidence.dart';
import 'package:open_filex/open_filex.dart';

class _TestAuthNotifier extends AuthStateNotifier {
  _TestAuthNotifier(super.ref, AuthState initial) {
    state = initial;
  }

  void setAuthState(AuthState next) {
    state = next;
  }
}

class _TestCompanyNotifier extends CompanyContextNotifier {
  _TestCompanyNotifier(super.ref, CompanyContextState initial) {
    state = initial;
  }

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {}

  void selectCompanyForTest(int? companyId) {
    state = state.copyWith(
      selectedCompanyId: companyId,
      clearSelectedCompanyId: companyId == null,
      contextRevision: state.contextRevision + 1,
    );
  }
}

class _FakeEvidenceRepository extends EvidenceRepository {
  _FakeEvidenceRepository(super.client);

  Completer<File>? nextDownloadCompleter;
  Object? nextDownloadError;

  @override
  Future<File> downloadEvidenceToTemp({
    required int evaluationId,
    required EvaluationEvidence evidence,
  }) {
    if (nextDownloadError != null) {
      final err = nextDownloadError!;
      nextDownloadError = null;
      return Future<File>.error(err);
    }
    final completer = nextDownloadCompleter;
    if (completer != null) {
      nextDownloadCompleter = null;
      return completer.future;
    }
    return Future<File>.value(File('fake_evidence_$evaluationId.pdf'));
  }
}

class _FakeAnalysisRepository extends AnalysisRepository {
  _FakeAnalysisRepository(super.client, _FakeEvidenceRepository super.evRepo);

  Completer<File>? nextPdfCompleter;
  Object? nextPdfError;
  Completer<AiExplanationResult>? nextAiCompleter;
  Object? nextAiError;

  @override
  Future<File> downloadCorporateReportPdf(int evaluationId) {
    if (nextPdfError != null) {
      final err = nextPdfError!;
      nextPdfError = null;
      return Future<File>.error(err);
    }
    final completer = nextPdfCompleter;
    if (completer != null) {
      nextPdfCompleter = null;
      return completer.future;
    }
    return Future<File>.value(File('fake_report_$evaluationId.pdf'));
  }

  @override
  Future<AiExplanationResult> generateAiExplanation(int evaluationId) {
    if (nextAiError != null) {
      final err = nextAiError!;
      nextAiError = null;
      return Future<AiExplanationResult>.error(err);
    }
    final completer = nextAiCompleter;
    if (completer != null) {
      nextAiCompleter = null;
      return completer.future;
    }
    return Future<AiExplanationResult>.value(
      AiExplanationResult(
        evaluationId: evaluationId,
        explanation: 'Explicación oficial para evaluación $evaluationId',
        generatedByAi: true,
      ),
    );
  }
}

ResultAmbit _ambit({
  required int id,
  required String letter,
  required String name,
  required String color,
  required double? score,
  String maturityLevel = 'Intermedio',
  String maturityColor = '#5D9732',
  String? feedback,
  List<ResultComponent> components = const <ResultComponent>[],
}) {
  return ResultAmbit(
    ambitId: id,
    ambitName: name,
    score: score,
    letter: letter,
    color: color,
    maturityLevel: maturityLevel,
    maturityColor: maturityColor,
    feedback: feedback,
    components: components,
  );
}

EvaluationResult _result({
  required int evaluationId,
  required double? globalScore,
  required List<ResultAmbit> ambits,
  String globalMaturityLevel = 'Consolidado',
  String? globalMaturityColor = '#2E7D32',
  DateTime? date,
}) {
  return EvaluationResult(
    evaluationId: evaluationId,
    methodologyId: 1,
    methodologyVersion: '1.0',
    date: date ?? DateTime.utc(2026, 2, 15),
    globalScore: globalScore,
    globalMaturityLevel: globalMaturityLevel,
    globalMaturityColor: globalMaturityColor,
    ambits: ambits,
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  final companyA = UserCompanyMembership(
    membershipId: 1,
    companyId: 10,
    companyName: 'Plenumsoft',
    role: CompanyRole.asgManager,
    joinedAt: DateTime(2026, 1, 1),
  );
  final companyB = UserCompanyMembership(
    membershipId: 2,
    companyId: 20,
    companyName: 'BioEnergía',
    role: CompanyRole.asgManager,
    joinedAt: DateTime(2026, 1, 1),
  );

  const defaultUser = StoredUserSummary(
    id: 1,
    name: 'Alex',
    email: 'alex@empresa.com',
    role: 'user',
  );

  Widget buildHarness({
    required _FakeAnalysisRepository analysisRepo,
    required _FakeEvidenceRepository evidenceRepo,
    required EvaluationResult? latestResult,
    Map<int, EvaluationResult?> resultsById = const {},
    List<HistoryEvaluationItem> history = const [],
    List<EvaluationEvidence> evidences = const [],
    _TestAuthNotifier? Function(Ref ref)? authBuilder,
    _TestCompanyNotifier? Function(Ref ref)? companyBuilder,
    ApiClient? apiClient,
    Future<OpenResult> Function(String path)? openFileHandler,
    Future<bool> Function(Uri uri)? launchUrlHandler,
    void Function(_TestAuthNotifier auth, _TestCompanyNotifier company)?
    onNotifiersReady,
    Size viewport = const Size(390, 844),
    double textScale = 1.0,
  }) {
    _TestAuthNotifier? capturedAuth;
    _TestCompanyNotifier? capturedCompany;

    return ProviderScope(
      overrides: [
        sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
        if (apiClient != null) apiClientProvider.overrideWithValue(apiClient),
        authStateProvider.overrideWith((ref) {
          final notifier =
              authBuilder?.call(ref) ??
              _TestAuthNotifier(
                ref,
                const AuthState(
                  status: AuthStatus.authenticated,
                  user: defaultUser,
                ),
              );
          capturedAuth = notifier;
          if (capturedAuth != null && capturedCompany != null) {
            onNotifiersReady?.call(capturedAuth!, capturedCompany!);
          }
          return notifier;
        }),
        companyContextProvider.overrideWith((ref) {
          final notifier =
              companyBuilder?.call(ref) ??
              _TestCompanyNotifier(
                ref,
                CompanyContextState(
                  memberships: <UserCompanyMembership>[companyA, companyB],
                  selectedCompanyId: 10,
                ),
              );
          capturedCompany = notifier;
          if (capturedAuth != null && capturedCompany != null) {
            onNotifiersReady?.call(capturedAuth!, capturedCompany!);
          }
          return notifier;
        }),
        analysisRepositoryProvider.overrideWithValue(analysisRepo),
        latestAnalysisResultProvider.overrideWith((ref) async {
          final cid = ref.watch(companyContextProvider).selectedCompanyId;
          if (cid == 20 && resultsById.containsKey(200)) {
            return resultsById[200];
          }
          return latestResult;
        }),
        evaluationResultByIdProvider.overrideWith((ref, id) async {
          return resultsById[id];
        }),
        historicalDashboardProvider.overrideWith((ref) async => history),
        evaluationEvidencesReadOnlyProvider.overrideWith(
          (ref, id) async => evidences,
        ),
      ],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: MediaQuery(
          data: MediaQueryData(
            size: viewport,
            textScaler: TextScaler.linear(textScale),
          ),
          child: AnalysisScreen(
            openFileHandler: openFileHandler,
            launchUrlHandler: launchUrlHandler,
          ),
        ),
      ),
    );
  }

  (_FakeAnalysisRepository, _FakeEvidenceRepository) createFakes() {
    final client = ApiClient(
      baseUri: AppEnv.baseUri,
      sessionStore: InMemorySessionStore(),
    );
    final evRepo = _FakeEvidenceRepository(client);
    final anRepo = _FakeAnalysisRepository(client, evRepo);
    return (anRepo, evRepo);
  }

  group('M12.11.3 Resultados institucionales — integridad y estados', () {
    testWidgets(
      'A & D: renders complete results with official maturity, company header, ambit cards, and components',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        final res = _result(
          evaluationId: 42,
          globalScore: 8.4,
          globalMaturityLevel: 'Consolidado',
          ambits: <ResultAmbit>[
            _ambit(
              id: 1,
              letter: 'E',
              name: 'Ambiental',
              color: '#2E7D32',
              score: 9.0,
              feedback: 'Mantener gestión energética.',
              components: const <ResultComponent>[
                ResultComponent(
                  componentId: 101,
                  name: 'Energía',
                  displayOrder: 1,
                  indicatorCount: 1,
                  answeredCount: 1,
                  score: 9.0,
                  indicators: <ResultIndicator>[
                    ResultIndicator(
                      indicatorId: 1001,
                      title: 'Consumo eléctrico renovable',
                      score: 9.0,
                      answerText: '100% renovable',
                    ),
                  ],
                ),
              ],
            ),
            _ambit(
              id: 2,
              letter: 'S',
              name: 'Social',
              color: '#0288D1',
              score: 7.8,
            ),
            _ambit(
              id: 3,
              letter: 'G',
              name: 'Gobernanza',
              color: '#6A1B9A',
              score: 8.4,
            ),
          ],
        );

        await tester.pumpWidget(
          buildHarness(
            analysisRepo: anRepo,
            evidenceRepo: evRepo,
            latestResult: res,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Resultados de tu evaluación ASG'), findsOneWidget);
        expect(find.text('Plenumsoft'), findsWidgets);
        await tester.scrollUntilVisible(
          find.text('Consolidado'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Consolidado'), findsOneWidget);
        expect(find.text('8.4'), findsWidgets);
        expect(find.text('Ambiental'), findsWidgets);
        await tester.scrollUntilVisible(
          find.text('Mayor puntuación'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Mayor puntuación'), findsOneWidget);
        expect(find.text('Menor puntuación'), findsOneWidget);
        expect(find.textContaining('Ambiental (9.0/10)'), findsOneWidget);
        expect(find.textContaining('Social (7.8/10)'), findsOneWidget);
      },
    );

    testWidgets(
      'B & D: distinguishes valid 0.0 from missing null score and does not infer maturity from 0',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        final res = _result(
          evaluationId: 43,
          globalScore: 0.0,
          globalMaturityLevel: '',
          globalMaturityColor: null,
          ambits: <ResultAmbit>[
            _ambit(
              id: 1,
              letter: 'E',
              name: 'Ambiental',
              color: '#2E7D32',
              score: 0.0,
              maturityLevel: '',
            ),
            _ambit(
              id: 2,
              letter: 'S',
              name: 'Social',
              color: '#0288D1',
              score: null,
              maturityLevel: '',
            ),
          ],
        );

        await tester.pumpWidget(
          buildHarness(
            analysisRepo: anRepo,
            evidenceRepo: evRepo,
            latestResult: res,
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('0.0'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('0.0'), findsWidgets);
        expect(find.text('No disponible'), findsWidgets);
        await tester.scrollUntilVisible(
          find.text(
            'Madurez oficial del servidor no disponible para esta evaluación.',
          ),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(
          find.text(
            'Madurez oficial del servidor no disponible para esta evaluación.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('N/D'), findsWidgets);
        // Only 1 valid score (0.0) -> neutral summary, NO Mayor puntuación / Menor puntuación.
        await tester.scrollUntilVisible(
          find.text('Único ámbito con puntuación'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Único ámbito con puntuación'), findsOneWidget);
        expect(find.textContaining('Ambiental (0.0/10)'), findsOneWidget);
        expect(find.text('Mayor puntuación'), findsNothing);
        expect(find.text('Menor puntuación'), findsNothing);
      },
    );

    test(
      'C: computeAmbitHighlights handles empty, single valid score, all-tied, partial-tied, and multi-tie without ?? 0',
      () {
        expect(computeAmbitHighlights(const <ResultAmbit>[]).isEmpty, isTrue);

        final singleValid = computeAmbitHighlights(<ResultAmbit>[
          _ambit(
            id: 1,
            letter: 'E',
            name: 'Ambiental',
            color: '#2E7D32',
            score: 0.0,
          ),
          _ambit(
            id: 2,
            letter: 'S',
            name: 'Social',
            color: '#0288D1',
            score: null,
          ),
        ]);
        expect(singleValid.singleValidAmbit?.letter, 'E');
        expect(singleValid.isPartialProfile, isTrue);
        expect(singleValid.highest, isEmpty);
        expect(singleValid.lowest, isEmpty);

        final allTied = computeAmbitHighlights(<ResultAmbit>[
          _ambit(
            id: 1,
            letter: 'E',
            name: 'Ambiental',
            color: '#2E7D32',
            score: 5.0,
          ),
          _ambit(
            id: 2,
            letter: 'S',
            name: 'Social',
            color: '#0288D1',
            score: 5.0,
          ),
        ]);
        expect(allTied.allTiedScore, 5.0);
        expect(allTied.isPartialProfile, isFalse);
        expect(allTied.highest, isEmpty);
        expect(allTied.lowest, isEmpty);

        final partialTied = computeAmbitHighlights(<ResultAmbit>[
          _ambit(
            id: 1,
            letter: 'E',
            name: 'Ambiental',
            color: '#2E7D32',
            score: 5.0,
          ),
          _ambit(
            id: 2,
            letter: 'S',
            name: 'Social',
            color: '#0288D1',
            score: 5.0,
          ),
          _ambit(
            id: 3,
            letter: 'G',
            name: 'Gobernanza',
            color: '#6A1B9A',
            score: null,
          ),
        ]);
        expect(partialTied.allTiedScore, 5.0);
        expect(partialTied.isPartialProfile, isTrue);

        final multiTie = computeAmbitHighlights(<ResultAmbit>[
          _ambit(
            id: 1,
            letter: 'E',
            name: 'Ambiental',
            color: '#2E7D32',
            score: 8.5,
          ),
          _ambit(
            id: 2,
            letter: 'S',
            name: 'Social',
            color: '#0288D1',
            score: 8.5,
          ),
          _ambit(
            id: 3,
            letter: 'G',
            name: 'Gobernanza',
            color: '#6A1B9A',
            score: 0.0,
          ),
        ]);
        expect(multiTie.highest.map((a) => a.letter), <String>['E', 'S']);
        expect(multiTie.lowest.map((a) => a.letter), <String>['G']);
      },
    );
  });

  group('M12.11.3 AUD-M11-01 Seguridad funcional asíncrona', () {
    testWidgets(
      'E, F, G: changes evaluation via dropdown and discards late AI response from old context',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        final aiCompleter = Completer<AiExplanationResult>();
        anRepo.nextAiCompleter = aiCompleter;

        final res42 = _result(
          evaluationId: 42,
          globalScore: 7.0,
          ambits: <ResultAmbit>[
            _ambit(
              id: 1,
              letter: 'E',
              name: 'Ambiental',
              color: '#2E7D32',
              score: 7.0,
            ),
          ],
        );
        final res41 = _result(
          evaluationId: 41,
          globalScore: 5.0,
          date: DateTime.utc(2025, 8, 1),
          ambits: <ResultAmbit>[
            _ambit(
              id: 1,
              letter: 'E',
              name: 'Ambiental',
              color: '#2E7D32',
              score: 5.0,
            ),
          ],
        );
        final history = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 41,
            date: DateTime.utc(2025, 8, 1),
            globalScore: 5.0,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 42,
            date: DateTime.utc(2026, 2, 15),
            globalScore: 7.0,
            ambits: const <HistoryAmbitScore>[],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            analysisRepo: anRepo,
            evidenceRepo: evRepo,
            latestResult: res42,
            resultsById: <int, EvaluationResult?>{41: res41, 42: res42},
            history: history,
          ),
        );
        await tester.pumpAndSettle();

        // Trigger AI explanation on eval 42.
        final aiBtn = find.text('Generar interpretación');
        await tester.scrollUntilVisible(
          aiBtn,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(aiBtn);
        await tester.pumpAndSettle();
        await tester.tap(aiBtn);
        await tester.pump();
        expect(find.text('Generando interpretación...'), findsOneWidget);

        // Switch evaluation to 41 via Evolución -> Consultar datos históricos -> Ver detalle while AI is pending.
        await tester.tap(find.text('Evolución'));
        await tester.pumpAndSettle();
        final toggle = find.text('Consultar datos históricos');
        await tester.scrollUntilVisible(
          toggle,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(toggle.first);
        await tester.pumpAndSettle();
        await tester.tap(toggle.first);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('01/08/2025'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        final detailBtn = find.text('Ver detalle').last;
        await tester.ensureVisible(detailBtn);
        await tester.pumpAndSettle();
        await tester.tap(detailBtn);
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('EVALUACIÓN HISTÓRICA ASG'),
          -200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('EVALUACIÓN HISTÓRICA ASG'), findsOneWidget);
        expect(find.text('Volver a la última evaluación'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('5.0'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('5.0'), findsWidgets);

        // Complete late AI response for eval 42 -> must be discarded!
        aiCompleter.complete(
          const AiExplanationResult(
            evaluationId: 42,
            explanation: 'RESPUESTA OBSOLETA EVAL 42',
            generatedByAi: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('RESPUESTA OBSOLETA EVAL 42'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Generar interpretación'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Generar interpretación'), findsOneWidget);
      },
    );

    testWidgets(
      'H & I: pending PDF and evidence downloads do NOT invoke openFileHandler after company switch',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        final pdfCompleter = Completer<File>();
        final evCompleter = Completer<File>();
        anRepo.nextPdfCompleter = pdfCompleter;
        evRepo.nextDownloadCompleter = evCompleter;

        final openedPaths = <String>[];
        late _TestCompanyNotifier companyNotifier;

        final res10 = _result(
          evaluationId: 42,
          globalScore: 8.0,
          ambits: <ResultAmbit>[
            _ambit(
              id: 1,
              letter: 'E',
              name: 'Ambiental',
              color: '#2E7D32',
              score: 8.0,
            ),
          ],
        );
        final res20 = _result(
          evaluationId: 200,
          globalScore: 6.0,
          ambits: <ResultAmbit>[
            _ambit(
              id: 1,
              letter: 'E',
              name: 'Ambiental',
              color: '#2E7D32',
              score: 6.0,
            ),
          ],
        );
        final fileEvidence = EvaluationEvidence(
          id: 77,
          evaluationId: 42,
          indicatorId: 1,
          type: EvidenceType.file,
          originalFilename: 'politica_ambiental.pdf',
          createdAt: DateTime.utc(2026, 2, 1),
          updatedAt: DateTime.utc(2026, 2, 1),
        );

        await tester.pumpWidget(
          buildHarness(
            analysisRepo: anRepo,
            evidenceRepo: evRepo,
            latestResult: res10,
            resultsById: <int, EvaluationResult?>{200: res20},
            evidences: <EvaluationEvidence>[fileEvidence],
            openFileHandler: (path) async {
              openedPaths.add(path);
              return OpenResult(type: ResultType.done);
            },
            onNotifiersReady: (_, company) => companyNotifier = company,
          ),
        );
        await tester.pumpAndSettle();

        // Start PDF download & file evidence download on company 10.
        final pdfBtn = find.text('Descargar reporte ASG');
        await tester.ensureVisible(pdfBtn);
        await tester.pumpAndSettle();
        expect(pdfBtn.hitTestable(), findsOneWidget);

        await tester.tap(pdfBtn);
        await tester.pump();

        // Confirm that the pending PDF operation actually started.
        expect(anRepo.nextPdfCompleter, isNull);
        expect(pdfCompleter.isCompleted, isFalse);

        final openEvBtn = find.byTooltip('Abrir');
        await tester.scrollUntilVisible(
          openEvBtn,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(openEvBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(openEvBtn.hitTestable(), findsOneWidget);
        await tester.tap(openEvBtn);
        await tester.pump();

        // Confirm that the pending evidence operation actually started.
        expect(evRepo.nextDownloadCompleter, isNull);
        expect(evCompleter.isCompleted, isFalse);
        expect(pdfCompleter.isCompleted, isFalse);
        expect(openedPaths, isEmpty);

        // Switch company to 20 while both downloads are pending.
        companyNotifier.selectCompanyForTest(20);
        await tester.pumpAndSettle();
        expect(find.text('BioEnergía'), findsWidgets);

        // Resolve obsolete downloads -> openFileHandler must NEVER be called.
        pdfCompleter.complete(File('obsolete_report.pdf'));
        evCompleter.complete(File('obsolete_evidence.pdf'));
        await tester.pumpAndSettle();

        expect(openedPaths, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'J: unmount and session change during pending operations do not invoke openFileHandler or throw',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        final pdfCompleter = Completer<File>();
        anRepo.nextPdfCompleter = pdfCompleter;
        final openedPaths = <String>[];
        late _TestAuthNotifier authNotifier;

        final res = _result(
          evaluationId: 42,
          globalScore: 8.0,
          ambits: <ResultAmbit>[
            _ambit(
              id: 1,
              letter: 'E',
              name: 'Ambiental',
              color: '#2E7D32',
              score: 8.0,
            ),
          ],
        );

        await tester.pumpWidget(
          buildHarness(
            analysisRepo: anRepo,
            evidenceRepo: evRepo,
            latestResult: res,
            openFileHandler: (path) async {
              openedPaths.add(path);
              return OpenResult(type: ResultType.done);
            },
            onNotifiersReady: (auth, _) => authNotifier = auth,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Descargar reporte ASG'));
        await tester.pump();

        // Session logout mid-request.
        authNotifier.setAuthState(
          const AuthState(status: AuthStatus.unauthenticated),
        );
        await tester.pumpAndSettle();

        // Unmount screen.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        pdfCompleter.complete(File('after_logout_unmount.pdf'));
        await tester.pumpAndSettle();

        expect(openedPaths, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'K: errors safely release busy states for PDF, Evidence, and AI so user can retry',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        anRepo.nextPdfError = const ApiException(
          message: 'Error PDF temporal',
          statusCode: 500,
        );
        evRepo.nextDownloadError = const ApiException(
          message: 'Error evidencia temporal',
          statusCode: 500,
        );
        anRepo.nextAiError = const ApiException(
          message: 'Error IA temporal',
          statusCode: 503,
        );

        final res = _result(
          evaluationId: 42,
          globalScore: 8.0,
          ambits: <ResultAmbit>[
            _ambit(
              id: 1,
              letter: 'E',
              name: 'Ambiental',
              color: '#2E7D32',
              score: 8.0,
            ),
          ],
        );
        final fileEvidence = EvaluationEvidence(
          id: 77,
          evaluationId: 42,
          indicatorId: 1,
          type: EvidenceType.file,
          originalFilename: 'anexo.pdf',
          createdAt: DateTime.utc(2026, 2, 1),
          updatedAt: DateTime.utc(2026, 2, 1),
        );

        await tester.pumpWidget(
          buildHarness(
            analysisRepo: anRepo,
            evidenceRepo: evRepo,
            latestResult: res,
            evidences: <EvaluationEvidence>[fileEvidence],
          ),
        );
        await tester.pumpAndSettle();

        // PDF error -> button re-enabled.
        await tester.tap(find.text('Descargar reporte ASG'));
        await tester.pumpAndSettle();
        expect(find.text('Error PDF temporal'), findsOneWidget);
        expect(find.text('Descargar reporte ASG'), findsOneWidget);

        // AI error -> error message shown and button re-enabled.
        final aiBtn = find.text('Generar interpretación');
        await tester.scrollUntilVisible(
          aiBtn,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(aiBtn);
        await tester.pumpAndSettle();
        await tester.tap(aiBtn);
        await tester.pumpAndSettle();
        expect(find.text('Error IA temporal'), findsOneWidget);
        expect(find.text('Generar interpretación'), findsOneWidget);

        // Retry AI succeeds cleanly.
        await tester.tap(aiBtn);
        await tester.pumpAndSettle();
        expect(
          find.text('Explicación oficial para evaluación 42'),
          findsOneWidget,
        );
      },
    );
  });

  group(
    'M12.11.3B AUD-M11-12/13/14/16 Identidad, cambio implícito, apertura y evidencias',
    () {
      testWidgets(
        'A & B: invalidates pending PDF/AI on A->B->A company switch without intermediate pump and on logout->login of same user',
        (tester) async {
          final apiClient = ApiClient(
            baseUri: AppEnv.baseUri,
            sessionStore: InMemorySessionStore(),
          );
          final evRepo = _FakeEvidenceRepository(apiClient);
          final anRepo = _FakeAnalysisRepository(apiClient, evRepo);
          final pdfCompleter = Completer<File>();
          final aiCompleter = Completer<AiExplanationResult>();
          anRepo.nextPdfCompleter = pdfCompleter;
          anRepo.nextAiCompleter = aiCompleter;

          final openedPaths = <String>[];
          late _TestAuthNotifier authNotifier;
          late _TestCompanyNotifier companyNotifier;

          final res = _result(
            evaluationId: 42,
            globalScore: 8.0,
            ambits: <ResultAmbit>[
              _ambit(
                id: 1,
                letter: 'E',
                name: 'Ambiental',
                color: '#2E7D32',
                score: 8.0,
              ),
            ],
          );

          await tester.pumpWidget(
            buildHarness(
              apiClient: apiClient,
              analysisRepo: anRepo,
              evidenceRepo: evRepo,
              latestResult: res,
              openFileHandler: (path) async {
                openedPaths.add(path);
                return OpenResult(type: ResultType.done);
              },
              onNotifiersReady: (auth, company) {
                authNotifier = auth;
                companyNotifier = company;
              },
            ),
          );
          await tester.pumpAndSettle();

          // Start PDF & AI on company 10.
          await tester.tap(find.text('Descargar reporte ASG'));
          await tester.pump();
          final aiBtn = find.text('Generar interpretación');
          await tester.scrollUntilVisible(
            aiBtn,
            200,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(aiBtn);
          await tester.pumpAndSettle();
          await tester.tap(aiBtn);
          await tester.pump();

          // A -> B -> A WITHOUT intermediate pump (contextRevision advances).
          companyNotifier.selectCompanyForTest(20);
          companyNotifier.selectCompanyForTest(10);
          await tester.pumpAndSettle();

          pdfCompleter.complete(File('stale_aba.pdf'));
          aiCompleter.complete(
            const AiExplanationResult(
              evaluationId: 42,
              explanation: 'STALE ABA AI',
              generatedByAi: true,
            ),
          );
          await tester.pumpAndSettle();
          expect(openedPaths, isEmpty);
          expect(find.text('STALE ABA AI'), findsNothing);

          // Now test logout -> login of SAME user (user.id == 1) while mounted.
          final pdfCompleter2 = Completer<File>();
          anRepo.nextPdfCompleter = pdfCompleter2;
          await tester.scrollUntilVisible(
            find.text('Descargar reporte ASG'),
            -200,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.drag(find.byType(Scrollable).last, const Offset(0, 120));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Descargar reporte ASG'));
          await tester.pump();

          apiClient.bumpGeneration();
          authNotifier.setAuthState(
            const AuthState(status: AuthStatus.unauthenticated),
          );
          authNotifier.setAuthState(
            const AuthState(
              status: AuthStatus.authenticated,
              user: defaultUser,
            ),
          );
          await tester.pumpAndSettle();

          pdfCompleter2.complete(File('stale_relogin.pdf'));
          await tester.pumpAndSettle();
          expect(openedPaths, isEmpty);
        },
      );

      testWidgets(
        'C & D: implicit latest evaluation change discards stale AI while preserving same-evaluation refresh',
        (tester) async {
          final (anRepo, evRepo) = createFakes();
          var currentLatest = _result(
            evaluationId: 42,
            globalScore: 7.0,
            ambits: <ResultAmbit>[
              _ambit(
                id: 1,
                letter: 'E',
                name: 'Ambiental',
                color: '#2E7D32',
                score: 7.0,
              ),
            ],
          );

          late WidgetRef capturedRef;
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
                authStateProvider.overrideWith(
                  (ref) => _TestAuthNotifier(
                    ref,
                    const AuthState(
                      status: AuthStatus.authenticated,
                      user: defaultUser,
                    ),
                  ),
                ),
                companyContextProvider.overrideWith(
                  (ref) => _TestCompanyNotifier(
                    ref,
                    CompanyContextState(
                      memberships: <UserCompanyMembership>[companyA],
                      selectedCompanyId: 10,
                    ),
                  ),
                ),
                analysisRepositoryProvider.overrideWithValue(anRepo),
                latestAnalysisResultProvider.overrideWith((ref) async {
                  return currentLatest;
                }),
                evaluationEvidencesReadOnlyProvider.overrideWith(
                  (ref, id) async => const <EvaluationEvidence>[],
                ),
              ],
              child: MaterialApp(
                theme: ThemeData(useMaterial3: true),
                home: Consumer(
                  builder: (context, ref, _) {
                    capturedRef = ref;
                    return const AnalysisScreen();
                  },
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Generate AI on eval 42.
          final aiBtn = find.text('Generar interpretación');
          await tester.scrollUntilVisible(
            aiBtn,
            200,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(aiBtn);
          await tester.pumpAndSettle();
          await tester.tap(aiBtn);
          await tester.pumpAndSettle();
          expect(
            find.text('Explicación oficial para evaluación 42'),
            findsOneWidget,
          );

          // Same evaluation refresh MUST preserve AI explanation!
          capturedRef.invalidate(latestAnalysisResultProvider);
          await tester.pumpAndSettle();
          expect(
            find.text('Explicación oficial para evaluación 42'),
            findsOneWidget,
          );

          // Implicit change to eval 99 MUST clear eval 42 AI explanation!
          currentLatest = _result(
            evaluationId: 99,
            globalScore: 9.1,
            ambits: <ResultAmbit>[
              _ambit(
                id: 1,
                letter: 'E',
                name: 'Ambiental',
                color: '#2E7D32',
                score: 9.1,
              ),
            ],
          );
          capturedRef.invalidate(latestAnalysisResultProvider);
          await tester.pumpAndSettle();
          expect(
            find.text('Explicación oficial para evaluación 42'),
            findsNothing,
          );
          expect(find.text('Generar interpretación'), findsOneWidget);
        },
      );

      testWidgets(
        'E, F, I, J, K, L: handles obsolete responses, HTTPS scheme validation, OpenResult failure, and pending local open guard',
        (tester) async {
          final (anRepo, evRepo) = createFakes();
          final openCompleter = Completer<OpenResult>();
          var openCalls = 0;
          final launchedUris = <Uri>[];
          var launchReturnValue = false;

          final res = _result(
            evaluationId: 42,
            globalScore: 8.0,
            ambits: <ResultAmbit>[
              _ambit(
                id: 1,
                letter: 'E',
                name: 'Ambiental',
                color: '#2E7D32',
                score: 8.0,
                components: const <ResultComponent>[
                  ResultComponent(
                    componentId: 101,
                    name: 'Energía',
                    displayOrder: 1,
                    indicatorCount: 1,
                    answeredCount: 1,
                    score: 8.0,
                    indicators: <ResultIndicator>[
                      ResultIndicator(
                        indicatorId: 1001,
                        title: 'Consumo renovable',
                        score: 8.0,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          );

          final evidences = <EvaluationEvidence>[
            EvaluationEvidence(
              id: 1,
              evaluationId: 42,
              indicatorId: 1001,
              type: EvidenceType.url,
              content: 'http://insecure.example.com',
              createdAt: DateTime.utc(2026, 2, 1),
              updatedAt: DateTime.utc(2026, 2, 1),
            ),
            EvaluationEvidence(
              id: 2,
              evaluationId: 42,
              indicatorId: 9999,
              type: EvidenceType.url,
              content: 'https://valid.example.com/reporte',
              createdAt: DateTime.utc(2026, 2, 1),
              updatedAt: DateTime.utc(2026, 2, 1),
            ),
            EvaluationEvidence(
              id: 3,
              evaluationId: 42,
              indicatorId: 1001,
              type: EvidenceType.comment,
              content:
                  'Título sumamente extenso de evidencia documental para validar que no se trunca con puntos suspensivos en pantalla ni en lectores de pantalla.',
              createdAt: DateTime.utc(2026, 2, 1),
              updatedAt: DateTime.utc(2026, 2, 1),
            ),
          ];

          await tester.pumpWidget(
            buildHarness(
              analysisRepo: anRepo,
              evidenceRepo: evRepo,
              latestResult: res,
              evidences: evidences,
              openFileHandler: (path) {
                openCalls++;
                return openCompleter.future;
              },
              launchUrlHandler: (uri) async {
                launchedUris.add(uri);
                return launchReturnValue;
              },
            ),
          );
          await tester.pumpAndSettle();

          // L: Start PDF download -> stays busy while local open is pending!
          await tester.tap(find.text('Descargar reporte ASG'));
          await tester.pump();
          expect(find.text('Descargando reporte...'), findsOneWidget);
          expect(openCalls, 1);
          // Second tap while local open is pending is ignored (button disabled).
          await tester.tap(
            find.text('Descargando reporte...'),
            warnIfMissed: false,
          );
          await tester.pump();
          expect(openCalls, 1);

          // K: OpenResult non-done shows recoverable message and releases busy.
          openCompleter.complete(
            OpenResult(
              type: ResultType.noAppToOpen,
              message: 'Sin visor PDF instalado',
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Sin visor PDF instalado'), findsOneWidget);
          expect(find.text('Descargar reporte ASG'), findsOneWidget);

          // AUD-M11-16: grouped indicator vs unassociated, and unwrapped long title.
          await tester.scrollUntilVisible(
            find.text('Evidencias sin indicador identificable'),
            200,
            scrollable: find.byType(Scrollable).last,
          );
          expect(find.text('E · Consumo renovable'), findsOneWidget);
          expect(
            find.text('Evidencias sin indicador identificable'),
            findsOneWidget,
          );
          expect(
            find.text(
              'Título sumamente extenso de evidencia documental para validar que no se trunca con puntos suspensivos en pantalla ni en lectores de pantalla.',
            ),
            findsOneWidget,
          );

          // J & K: http:// rejected, https:// attempted and false return shows snackbar.
          final openButtons = find.byTooltip('Abrir');
          await tester.scrollUntilVisible(
            openButtons.first,
            160,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(openButtons.first);
          await tester.pumpAndSettle();
          await tester.tap(openButtons.first);
          await tester.pumpAndSettle();
          expect(launchedUris, isEmpty);
          expect(
            find.text(
              'El enlace de evidencia no utiliza un esquema HTTPS válido.',
            ),
            findsOneWidget,
          );

          await tester.scrollUntilVisible(
            openButtons.last,
            160,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(openButtons.last);
          await tester.pumpAndSettle();
          await tester.tap(openButtons.last);
          await tester.pumpAndSettle();
          expect(launchedUris, hasLength(1));
          expect(
            find.text('No se pudo abrir el enlace externo de evidencia.'),
            findsOneWidget,
          );
        },
      );
    },
  );

  group(
    'M12.11.3B AUD-M11-17: Responsive matrix (15 combinations) con contenido completo',
    () {
      for (final viewport in const <Size>[
        Size(320, 640),
        Size(390, 844),
        Size(753, 1205),
        Size(1205, 753),
        Size(640, 320),
      ]) {
        for (final scale in const <double>[1.0, 1.3, 2.0]) {
          testWidgets(
            'renders full Resultados content cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} (${scale}x)',
            (tester) async {
              tester.view.physicalSize = viewport;
              tester.view.devicePixelRatio = 1.0;
              addTearDown(() {
                tester.view.resetPhysicalSize();
                tester.view.resetDevicePixelRatio();
              });

              final (anRepo, evRepo) = createFakes();
              final res = _result(
                evaluationId: 42,
                globalScore: 8.2,
                ambits: <ResultAmbit>[
                  _ambit(
                    id: 1,
                    letter: 'E',
                    name: 'Ambiental',
                    color: '#2E7D32',
                    score: 8.5,
                    feedback:
                        'Consolidar la transición energética y el control de emisiones.',
                    components: const <ResultComponent>[
                      ResultComponent(
                        componentId: 101,
                        name:
                            'Gestión integral de eficiencia energética y descarbonización',
                        displayOrder: 1,
                        indicatorCount: 2,
                        answeredCount: 2,
                        score: 8.5,
                        indicators: <ResultIndicator>[
                          ResultIndicator(
                            indicatorId: 1001,
                            title:
                                'Medición continua de consumo eléctrico de fuentes renovables',
                            score: 0.0,
                            answerText: 'En implementación inicial',
                          ),
                          ResultIndicator(
                            indicatorId: 1002,
                            title: 'Inventario de emisiones de alcance 1 y 2',
                            score: null,
                          ),
                        ],
                      ),
                    ],
                  ),
                  _ambit(
                    id: 2,
                    letter: 'S',
                    name: 'Social',
                    color: '#0288D1',
                    score: 7.9,
                  ),
                  _ambit(
                    id: 3,
                    letter: 'G',
                    name: 'Gobernanza',
                    color: '#6A1B9A',
                    score: null,
                  ),
                ],
              );

              final evidences = <EvaluationEvidence>[
                EvaluationEvidence(
                  id: 11,
                  evaluationId: 42,
                  indicatorId: 1001,
                  type: EvidenceType.url,
                  content:
                      'https://empresa.example.com/evidencia-larga-energia',
                  createdAt: DateTime.utc(2026, 2, 1),
                  updatedAt: DateTime.utc(2026, 2, 1),
                ),
              ];

              await tester.pumpWidget(
                buildHarness(
                  analysisRepo: anRepo,
                  evidenceRepo: evRepo,
                  latestResult: res,
                  evidences: evidences,
                  viewport: viewport,
                  textScale: scale,
                ),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);

              // Verify 48dp PDF button.
              await tester.scrollUntilVisible(
                find.text('Descargar reporte ASG'),
                120,
                scrollable: find.byType(Scrollable).last,
              );
              final pdfButtonSize = tester.getSize(
                find.ancestor(
                  of: find.text('Descargar reporte ASG'),
                  matching: find.byWidgetPredicate(
                    (w) => w is ButtonStyleButton,
                  ),
                ),
              );
              expect(pdfButtonSize.height, greaterThanOrEqualTo(48.0));

              // Tap first ambit card to open detail sheet and verify long component/indicator names & 0.0 vs N/D.
              final ambientalCardTitle = find.descendant(
                of: find.byType(AsgAmbitMetricCard),
                matching: find.text('Ambiental'),
              );
              await tester.scrollUntilVisible(
                ambientalCardTitle,
                120,
                scrollable: find.byType(Scrollable).last,
              );
              await tester.ensureVisible(ambientalCardTitle);
              await tester.pumpAndSettle();
              await tester.tap(ambientalCardTitle);
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
              expect(
                find.text(
                  'Gestión integral de eficiencia energética y descarbonización',
                ),
                findsOneWidget,
              );
              expect(find.text('0.0/10'), findsOneWidget);
              expect(find.text('N/D'), findsWidgets);

              // Close ambit detail sheet before continuing scroll on Resultados.
              Navigator.of(
                tester.element(
                  find.text(
                    'Gestión integral de eficiencia energética y descarbonización',
                  ),
                ),
              ).pop();
              await tester.pumpAndSettle();

              // Scroll to AI button and check >= 48dp.
              final aiBtn = find.text('Generar interpretación');
              await tester.scrollUntilVisible(
                aiBtn,
                160,
                scrollable: find.byType(Scrollable).last,
              );
              final aiButtonSize = tester.getSize(
                find.ancestor(
                  of: aiBtn,
                  matching: find.byWidgetPredicate(
                    (w) => w is ButtonStyleButton,
                  ),
                ),
              );
              expect(aiButtonSize.height, greaterThanOrEqualTo(48.0));

              // Scroll to Evidences and verify full title & >= 48dp open target.
              await tester.scrollUntilVisible(
                find.text(
                  'https://empresa.example.com/evidencia-larga-energia',
                ),
                160,
                scrollable: find.byType(Scrollable).last,
              );
              expect(
                find.text(
                  'https://empresa.example.com/evidencia-larga-energia',
                ),
                findsOneWidget,
              );
              final openEvSize = tester.getSize(find.byTooltip('Abrir'));
              expect(openEvSize.width, greaterThanOrEqualTo(48.0));
              expect(openEvSize.height, greaterThanOrEqualTo(48.0));
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    },
  );

  group('M12.11.7 AUD-M11-13/14: Cierre asíncrono y validación estricta de URL', () {
    testWidgets(
      'rejects http, relative, and empty-host evidence URLs without launching',
      (tester) async {
        for (final badUrl in const <String>[
          'http://empresa.example.com/doc.pdf',
          'https:///solo-ruta',
          '/ruta/relativa/doc.pdf',
          'https://',
        ]) {
          final (anRepo, evRepo) = createFakes();
          final launchedUris = <Uri>[];
          final res = _result(
            evaluationId: 42,
            globalScore: 8.0,
            ambits: const <ResultAmbit>[],
          );
          final evidences = <EvaluationEvidence>[
            EvaluationEvidence(
              id: 99,
              evaluationId: 42,
              indicatorId: 1001,
              type: EvidenceType.url,
              content: badUrl,
              createdAt: DateTime.utc(2026, 2, 1),
              updatedAt: DateTime.utc(2026, 2, 1),
            ),
          ];

          await tester.pumpWidget(
            buildHarness(
              analysisRepo: anRepo,
              evidenceRepo: evRepo,
              latestResult: res,
              evidences: evidences,
              launchUrlHandler: (uri) async {
                launchedUris.add(uri);
                return true;
              },
            ),
          );
          await tester.pumpAndSettle();

          await tester.scrollUntilVisible(
            find.byTooltip('Abrir'),
            160,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(find.byTooltip('Abrir'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Abrir'));
          await tester.pumpAndSettle();

          expect(launchedUris, isEmpty, reason: 'Failed for $badUrl');
          expect(
            find.text(
              'El enlace de evidencia no utiliza un esquema HTTPS válido.',
            ),
            findsOneWidget,
            reason: 'Missing validation message for $badUrl',
          );
        }
      },
    );

    testWidgets(
      'invalidates operation context when latestAnalysisResultProvider emits definitive AsyncData(null)',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        EvaluationResult? currentLatest = _result(
          evaluationId: 42,
          globalScore: 8.0,
          ambits: const <ResultAmbit>[],
        );
        final eval42 = currentLatest;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: defaultUser,
                  ),
                ),
              ),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: <UserCompanyMembership>[companyA],
                    selectedCompanyId: 10,
                  ),
                ),
              ),
              analysisRepositoryProvider.overrideWithValue(anRepo),
              evidenceRepositoryProvider.overrideWithValue(evRepo),
              latestAnalysisResultProvider.overrideWith(
                (ref) async => currentLatest,
              ),
              historicalDashboardProvider.overrideWith(
                (ref) async => const <HistoryEvaluationItem>[],
              ),
              evaluationEvidencesReadOnlyProvider.overrideWith(
                (ref, id) async => const <EvaluationEvidence>[],
              ),
            ],
            child: const MaterialApp(home: AnalysisScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Generar interpretación'),
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Generar interpretación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Generar interpretación'));
        await tester.pumpAndSettle();
        expect(
          find.text('Explicación oficial para evaluación 42'),
          findsOneWidget,
        );

        final container = ProviderScope.containerOf(
          tester.element(find.byType(AnalysisScreen)),
        );
        currentLatest = null;
        container.invalidate(latestAnalysisResultProvider);
        await tester.pumpAndSettle();

        expect(find.text('Sin evaluaciones completadas'), findsOneWidget);

        currentLatest = eval42;
        container.invalidate(latestAnalysisResultProvider);
        await tester.pumpAndSettle();

        expect(
          find.text('Explicación oficial para evaluación 42'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'never leaves PDF busy flag stuck after company switch invalidates stale snapshot',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        final pdfCompleter = Completer<File>();
        anRepo.nextPdfCompleter = pdfCompleter;
        _TestCompanyNotifier? companyNotifier;

        await tester.pumpWidget(
          buildHarness(
            analysisRepo: anRepo,
            evidenceRepo: evRepo,
            latestResult: _result(
              evaluationId: 42,
              globalScore: 8.0,
              ambits: const <ResultAmbit>[],
            ),
            onNotifiersReady: (_, company) => companyNotifier = company,
            openFileHandler: (_) async => OpenResult(type: ResultType.done),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Descargar reporte ASG'),
          120,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Descargar reporte ASG'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Descargar reporte ASG'));
        await tester.pump();
        expect(find.text('Descargando reporte...'), findsOneWidget);

        companyNotifier!.selectCompanyForTest(20);
        await tester.pump();

        pdfCompleter.complete(File('stale.pdf'));
        await tester.pumpAndSettle();

        expect(find.text('Descargando reporte...'), findsNothing);
        expect(find.text('Descargar reporte ASG'), findsOneWidget);
      },
    );
  });

  group('M12.11.7B Pruebas asíncronas deterministas A-F', () {
    testWidgets(
      'A: pending AI explanation during implicit evaluation change does not leak stale result or lock busy',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        final aiCompleter = Completer<AiExplanationResult>();
        anRepo.nextAiCompleter = aiCompleter;
        EvaluationResult? currentLatest = _result(
          evaluationId: 42,
          globalScore: 8.0,
          ambits: const <ResultAmbit>[],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: defaultUser,
                  ),
                ),
              ),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: <UserCompanyMembership>[companyA],
                    selectedCompanyId: 10,
                  ),
                ),
              ),
              analysisRepositoryProvider.overrideWithValue(anRepo),
              evidenceRepositoryProvider.overrideWithValue(evRepo),
              latestAnalysisResultProvider.overrideWith(
                (ref) async => currentLatest,
              ),
              historicalDashboardProvider.overrideWith(
                (ref) async => const <HistoryEvaluationItem>[],
              ),
              evaluationEvidencesReadOnlyProvider.overrideWith(
                (ref, id) async => const <EvaluationEvidence>[],
              ),
            ],
            child: const MaterialApp(home: AnalysisScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Generar interpretación'),
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Generar interpretación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Generar interpretación'));
        await tester.pump();
        expect(find.text('Generando interpretación...'), findsOneWidget);

        currentLatest = _result(
          evaluationId: 43,
          globalScore: 9.1,
          ambits: const <ResultAmbit>[],
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(AnalysisScreen)),
        );
        container.invalidate(latestAnalysisResultProvider);
        await tester.pumpAndSettle();

        aiCompleter.complete(
          const AiExplanationResult(
            evaluationId: 42,
            explanation: 'Explicación obsoleta 42',
            generatedByAi: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Explicación obsoleta 42'), findsNothing);
        expect(find.text('Generando interpretación...'), findsNothing);
        expect(find.text('Generar interpretación'), findsOneWidget);
      },
    );

    testWidgets(
      'B: pending AI explanation during definitive AsyncData(null) and recovery clears stale state cleanly',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        final aiCompleter = Completer<AiExplanationResult>();
        anRepo.nextAiCompleter = aiCompleter;
        final eval42 = _result(
          evaluationId: 42,
          globalScore: 8.0,
          ambits: const <ResultAmbit>[],
        );
        EvaluationResult? currentLatest = eval42;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  ref,
                  const AuthState(
                    status: AuthStatus.authenticated,
                    user: defaultUser,
                  ),
                ),
              ),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: <UserCompanyMembership>[companyA],
                    selectedCompanyId: 10,
                  ),
                ),
              ),
              analysisRepositoryProvider.overrideWithValue(anRepo),
              evidenceRepositoryProvider.overrideWithValue(evRepo),
              latestAnalysisResultProvider.overrideWith(
                (ref) async => currentLatest,
              ),
              historicalDashboardProvider.overrideWith(
                (ref) async => const <HistoryEvaluationItem>[],
              ),
              evaluationEvidencesReadOnlyProvider.overrideWith(
                (ref, id) async => const <EvaluationEvidence>[],
              ),
            ],
            child: const MaterialApp(home: AnalysisScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Generar interpretación'),
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Generar interpretación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Generar interpretación'));
        await tester.pump();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(AnalysisScreen)),
        );
        currentLatest = null;
        container.invalidate(latestAnalysisResultProvider);
        await tester.pumpAndSettle();
        expect(find.text('Sin evaluaciones completadas'), findsOneWidget);

        aiCompleter.complete(
          const AiExplanationResult(
            evaluationId: 42,
            explanation: 'Explicación tardía tras null',
            generatedByAi: true,
          ),
        );
        await tester.pumpAndSettle();

        currentLatest = eval42;
        container.invalidate(latestAnalysisResultProvider);
        await tester.pumpAndSettle();

        expect(find.text('Explicación tardía tras null'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Generar interpretación'),
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Generar interpretación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Generar interpretación'));
        await tester.pumpAndSettle();
        expect(
          find.text('Explicación oficial para evaluación 42'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'C: older successful operation completing while newer is pending does not release new busy or apply stale data',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        final oldCompleter = Completer<File>();
        final newCompleter = Completer<File>();
        anRepo.nextPdfCompleter = oldCompleter;
        final openedPaths = <String>[];
        _TestCompanyNotifier? companyNotifier;

        await tester.pumpWidget(
          buildHarness(
            analysisRepo: anRepo,
            evidenceRepo: evRepo,
            latestResult: _result(
              evaluationId: 42,
              globalScore: 8.0,
              ambits: const <ResultAmbit>[],
            ),
            onNotifiersReady: (_, company) => companyNotifier = company,
            openFileHandler: (path) async {
              openedPaths.add(path);
              return OpenResult(type: ResultType.done);
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Descargar reporte ASG'),
          120,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Descargar reporte ASG'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Descargar reporte ASG'));
        await tester.pump();
        expect(find.text('Descargando reporte...'), findsOneWidget);

        // Switch company and switch back to start a newer PDF request.
        companyNotifier!.selectCompanyForTest(20);
        await tester.pumpAndSettle();
        anRepo.nextPdfCompleter = newCompleter;
        companyNotifier!.selectCompanyForTest(10);
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Descargar reporte ASG'),
          120,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Descargar reporte ASG'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Descargar reporte ASG'));
        await tester.pump();
        expect(find.text('Descargando reporte...'), findsOneWidget);

        // Old operation finishes while new operation is still pending.
        oldCompleter.complete(File('old_stale.pdf'));
        await tester.pump();
        expect(openedPaths, isEmpty);
        expect(find.text('Descargando reporte...'), findsOneWidget);

        // New operation completes cleanly.
        newCompleter.complete(File('new_fresh.pdf'));
        await tester.pumpAndSettle();
        expect(openedPaths, <String>['new_fresh.pdf']);
        expect(find.text('Descargando reporte...'), findsNothing);
      },
    );

    testWidgets(
      'D: older failed operation while newer is pending does not show stale error or release new busy',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        final oldCompleter = Completer<AiExplanationResult>();
        final newCompleter = Completer<AiExplanationResult>();
        anRepo.nextAiCompleter = oldCompleter;
        _TestCompanyNotifier? companyNotifier;

        await tester.pumpWidget(
          buildHarness(
            analysisRepo: anRepo,
            evidenceRepo: evRepo,
            latestResult: _result(
              evaluationId: 42,
              globalScore: 8.0,
              ambits: const <ResultAmbit>[],
            ),
            onNotifiersReady: (_, company) => companyNotifier = company,
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Generar interpretación'),
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Generar interpretación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Generar interpretación'));
        await tester.pump();

        companyNotifier!.selectCompanyForTest(20);
        await tester.pumpAndSettle();
        anRepo.nextAiCompleter = newCompleter;
        companyNotifier!.selectCompanyForTest(10);
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Generar interpretación'),
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Generar interpretación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Generar interpretación'));
        await tester.pump();
        expect(find.text('Generando interpretación...'), findsOneWidget);

        oldCompleter.completeError(
          const ApiException(message: 'Error obsoleto IA', statusCode: 500),
        );
        await tester.pump();
        expect(find.text('Error obsoleto IA'), findsNothing);
        expect(find.text('Generando interpretación...'), findsOneWidget);

        newCompleter.complete(
          const AiExplanationResult(
            evaluationId: 42,
            explanation: 'Interpretación vigente',
            generatedByAi: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Interpretación vigente'), findsOneWidget);
        expect(find.text('Generando interpretación...'), findsNothing);
      },
    );

    testWidgets('E: PDF error followed by successful download and open', (
      tester,
    ) async {
      final (anRepo, evRepo) = createFakes();
      anRepo.nextPdfError = const ApiException(
        message: 'Error temporal generando PDF',
        statusCode: 503,
      );
      final openedPaths = <String>[];

      await tester.pumpWidget(
        buildHarness(
          analysisRepo: anRepo,
          evidenceRepo: evRepo,
          latestResult: _result(
            evaluationId: 42,
            globalScore: 8.0,
            ambits: const <ResultAmbit>[],
          ),
          openFileHandler: (path) async {
            openedPaths.add(path);
            return OpenResult(type: ResultType.done);
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Descargar reporte ASG'),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('Descargar reporte ASG'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descargar reporte ASG'));
      await tester.pumpAndSettle();
      expect(find.text('Error temporal generando PDF'), findsOneWidget);
      expect(openedPaths, isEmpty);

      await tester.tap(find.text('Descargar reporte ASG'));
      await tester.pumpAndSettle();
      expect(openedPaths, <String>['fake_report_42.pdf']);
    });

    testWidgets(
      'F: evidence file error followed by successful download and open',
      (tester) async {
        final (anRepo, evRepo) = createFakes();
        evRepo.nextDownloadError = const ApiException(
          message: 'No se pudo descargar el adjunto',
          statusCode: 502,
        );
        final openedPaths = <String>[];
        final evidences = <EvaluationEvidence>[
          EvaluationEvidence(
            id: 55,
            evaluationId: 42,
            indicatorId: 1001,
            type: EvidenceType.file,
            content: 'poliza.pdf',
            createdAt: DateTime.utc(2026, 2, 1),
            updatedAt: DateTime.utc(2026, 2, 1),
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            analysisRepo: anRepo,
            evidenceRepo: evRepo,
            latestResult: _result(
              evaluationId: 42,
              globalScore: 8.0,
              ambits: const <ResultAmbit>[],
            ),
            evidences: evidences,
            openFileHandler: (path) async {
              openedPaths.add(path);
              return OpenResult(type: ResultType.done);
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byTooltip('Abrir'),
          160,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.byTooltip('Abrir'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Abrir'));
        await tester.pumpAndSettle();
        expect(find.text('No se pudo descargar el adjunto'), findsOneWidget);
        expect(openedPaths, isEmpty);

        await tester.tap(find.byTooltip('Abrir'));
        await tester.pumpAndSettle();
        expect(openedPaths, <String>['fake_evidence_42.pdf']);
      },
    );
  });
}
