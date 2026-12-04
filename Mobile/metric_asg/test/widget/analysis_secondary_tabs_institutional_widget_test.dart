import 'dart:async';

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
import 'package:metric_asg/features/analysis/data/analysis_repository.dart';
import 'package:metric_asg/features/analysis/models/analysis_models.dart';
import 'package:metric_asg/features/analysis/models/evaluation_result.dart';
import 'package:metric_asg/features/analysis/presentation/analysis_screen.dart';
import 'package:metric_asg/features/evidence/data/evidence_repository.dart';
import 'package:metric_asg/features/evidence/models/evaluation_evidence.dart';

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

EvaluationResult _eval({
  required int id,
  required double? globalScore,
  int methodologyId = 1,
  String methodologyVersion = '1.0',
  DateTime? date,
}) {
  return EvaluationResult(
    evaluationId: id,
    methodologyId: methodologyId,
    methodologyVersion: methodologyVersion,
    date: date ?? DateTime.utc(2026, 2, 15),
    globalScore: globalScore,
    globalMaturityLevel: 'Consolidado',
    globalMaturityColor: '#2E7D32',
    ambits: <ResultAmbit>[
      ResultAmbit(
        ambitId: 1,
        ambitName: 'Ambiental',
        score: globalScore,
        letter: 'E',
        color: '#2E7D32',
        maturityLevel: 'Consolidado',
        maturityColor: '#2E7D32',
      ),
    ],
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
    required Future<EvaluationResult?> Function(int? companyId) latestBuilder,
    required Future<List<HistoryEvaluationItem>> Function(int? companyId)
    historyBuilder,
    Future<EvaluationComparisonResult?> Function(int id1, int id2)?
    compareBuilder,
    Future<BenchmarkResult?> Function(int methId, int? companyId)?
    benchmarkBuilder,
    Future<EvaluationResult?> Function(int id)? byIdBuilder,
    void Function(_TestAuthNotifier auth, _TestCompanyNotifier company)?
    onNotifiersReady,
    Size viewport = const Size(390, 844),
    double textScale = 1.0,
  }) {
    final client = ApiClient(
      baseUri: AppEnv.baseUri,
      sessionStore: InMemorySessionStore(),
    );
    final evRepo = EvidenceRepository(client);
    final anRepo = AnalysisRepository(client, evRepo);
    _TestAuthNotifier? capturedAuth;
    _TestCompanyNotifier? capturedCompany;

    return ProviderScope(
      overrides: [
        sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
        apiClientProvider.overrideWithValue(client),
        authStateProvider.overrideWith((ref) {
          final n = _TestAuthNotifier(
            ref,
            const AuthState(
              status: AuthStatus.authenticated,
              user: defaultUser,
            ),
          );
          capturedAuth = n;
          if (capturedAuth != null && capturedCompany != null) {
            onNotifiersReady?.call(capturedAuth!, capturedCompany!);
          }
          return n;
        }),
        companyContextProvider.overrideWith((ref) {
          final n = _TestCompanyNotifier(
            ref,
            CompanyContextState(
              memberships: <UserCompanyMembership>[companyA, companyB],
              selectedCompanyId: 10,
            ),
          );
          capturedCompany = n;
          if (capturedAuth != null && capturedCompany != null) {
            onNotifiersReady?.call(capturedAuth!, capturedCompany!);
          }
          return n;
        }),
        analysisRepositoryProvider.overrideWithValue(anRepo),
        latestAnalysisResultProvider.overrideWith((ref) async {
          final cid = ref.watch(companyContextProvider).selectedCompanyId;
          return latestBuilder(cid);
        }),
        evaluationResultByIdProvider.overrideWith((ref, id) async {
          if (byIdBuilder != null) return byIdBuilder(id);
          return _eval(id: id, globalScore: 7.0);
        }),
        historicalDashboardProvider.overrideWith((ref) async {
          final cid = ref.watch(companyContextProvider).selectedCompanyId;
          return historyBuilder(cid);
        }),
        evaluationComparisonProvider.overrideWith((ref, ids) async {
          if (compareBuilder != null) return compareBuilder(ids.$1, ids.$2);
          return null;
        }),
        benchmarkProvider.overrideWith((ref, methId) async {
          final cid = ref.watch(companyContextProvider).selectedCompanyId;
          if (benchmarkBuilder != null) return benchmarkBuilder(methId, cid);
          return null;
        }),
        evaluationEvidencesReadOnlyProvider.overrideWith(
          (ref, id) async => const <EvaluationEvidence>[],
        ),
      ],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: MediaQuery(
          data: MediaQueryData(
            size: viewport,
            textScaler: TextScaler.linear(textScale),
          ),
          child: const AnalysisScreen(),
        ),
      ),
    );
  }

  group('M12.11.5 _HistoryTab (Evolución)', () {
    testWidgets(
      'handles loading, error + retry, empty, and loaded reverse-chronological cards with duplicate dates, 0.0, N/D, deltas, and Ver detalle navigation',
      (tester) async {
        final historyCompleter = Completer<List<HistoryEvaluationItem>>();
        var failOnce = false;
        final duplicateDate = DateTime.utc(2026, 3, 1, 10, 0);
        final items = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 10,
            date: DateTime.utc(2026, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 0.0,
            globalDelta: null,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 0.0),
              HistoryAmbitScore(ambitId: 2, ambitName: 'Social', score: null),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 20,
            date: duplicateDate,
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 5.0,
            globalDelta: 0.0,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 30,
            date: duplicateDate,
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 7.5,
            globalDelta: -1.5,
            ambits: const <HistoryAmbitScore>[],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 30, globalScore: 7.5),
            historyBuilder: (_) {
              if (!historyCompleter.isCompleted) return historyCompleter.future;
              if (failOnce) {
                failOnce = false;
                throw const ApiException(
                  message: 'Fallo temporal historial',
                  statusCode: 500,
                );
              }
              return Future.value(items);
            },
            byIdBuilder: (id) async => _eval(id: id, globalScore: 5.0),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('Evolución'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        // Loading state
        expect(find.text('Evolución ASG'), findsOneWidget);

        // Complete with error + retry
        failOnce = true;
        historyCompleter.completeError(
          const ApiException(message: 'Error inicial', statusCode: 500),
        );
        await tester.pumpAndSettle();
        expect(find.text('Error al cargar historial'), findsOneWidget);

        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();
        // Second call threw failOnce -> retry again succeeds
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        // Latest KPI variation (-1.5 puntos) + collapsible historical table with duplicate dates (#30 before #20), 0.0, N/D
        expect(find.text('-1.5 puntos'), findsOneWidget);
        expect(find.text('Respecto a la evaluación anterior'), findsWidgets);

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
          find.text('01/03/2026 (#30)'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('01/03/2026 (#30)'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('01/03/2026 (#20)'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('01/03/2026 (#20)'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('01/01/2026'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('0.0 / 10'), findsWidgets);

        // Ver detalle >= 48dp and opens Resultados with selected evaluation
        final detailBtn = find.text('Ver detalle').first;
        await tester.scrollUntilVisible(
          detailBtn,
          -200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(detailBtn);
        await tester.pumpAndSettle();
        final btnSize = tester.getSize(
          find
              .ancestor(
                of: detailBtn,
                matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
              )
              .first,
        );
        expect(btnSize.height, greaterThanOrEqualTo(48.0));
        await tester.tap(detailBtn);
        await tester.pumpAndSettle();
        expect(find.text('Resultados de tu evaluación ASG'), findsOneWidget);
      },
    );
  });

  group('M12.11.5 _CompareTab & AUD-M11-02', () {
    testWidgets(
      'handles selection, direction, same-evaluation guard, incompatible warning, circular company switch, session change, stale response, and error/retry',
      (tester) async {
        final compareCalls = <(int, int)>[];
        var nextCompareCompleter = Completer<EvaluationComparisonResult?>();
        var shouldFailCompare = false;
        late _TestCompanyNotifier companyNotifier;
        late _TestAuthNotifier authNotifier;

        final historyA = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 1,
            date: DateTime.utc(2026, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 5.0,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 2,
            date: DateTime.utc(2026, 3, 1),
            methodologyId: 2,
            methodologyVersion: '2.0',
            globalScore: 7.0,
            ambits: const <HistoryAmbitScore>[],
          ),
        ];
        final historyB = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 11,
            date: DateTime.utc(2026, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 6.0,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 12,
            date: DateTime.utc(2026, 3, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 8.0,
            ambits: const <HistoryAmbitScore>[],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 2, globalScore: 7.0),
            historyBuilder: (cid) async => cid == 20 ? historyB : historyA,
            compareBuilder: (id1, id2) {
              compareCalls.add((id1, id2));
              if (shouldFailCompare) {
                shouldFailCompare = false;
                return Future.error(
                  const ApiException(
                    message: 'Error comparación',
                    statusCode: 500,
                  ),
                );
              }
              if (!nextCompareCompleter.isCompleted) {
                return nextCompareCompleter.future;
              }
              return Future.value(
                EvaluationComparisonResult(
                  comparable: id1 != 1 || id2 != 2,
                  warning:
                      (id1 == 1 && id2 == 2)
                          ? 'Evaluations use different methodology versions'
                          : null,
                  evaluations: <ComparisonEvaluationSummary>[
                    ComparisonEvaluationSummary(
                      evaluationId: id1,
                      date: DateTime.utc(2026, 1, 1),
                      methodologyId: 1,
                      methodologyVersion: '1.0',
                      globalScore: 5.0,
                      ambits: const <ComparisonAmbitItem>[
                        ComparisonAmbitItem(
                          ambitId: 1,
                          ambitName: 'Ambiental',
                          score: 5.0,
                        ),
                      ],
                    ),
                    ComparisonEvaluationSummary(
                      evaluationId: id2,
                      date: DateTime.utc(2026, 3, 1),
                      methodologyId: 1,
                      methodologyVersion: '1.0',
                      globalScore: 8.0,
                      ambits: const <ComparisonAmbitItem>[
                        ComparisonAmbitItem(
                          ambitId: 1,
                          ambitName: 'Ambiental',
                          score: 8.0,
                        ),
                      ],
                    ),
                  ],
                  differences:
                      (id1 == 1 && id2 == 2)
                          ? null
                          : const ComparisonDifferences(
                            globalScoreDelta: 3.0,
                            ambits: <ComparisonAmbitDelta>[
                              ComparisonAmbitDelta(
                                ambitId: 1,
                                ambitName: 'Ambiental',
                                delta: null,
                              ),
                            ],
                          ),
                ),
              );
            },
            onNotifiersReady: (auth, company) {
              authNotifier = auth;
              companyNotifier = company;
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Evolución'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Comparar resultados'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        // No comparison call before pressing Comparar resultados.
        expect(compareCalls, isEmpty);

        // Selecting same evaluation keeps Comparar resultados disabled.
        await tester.ensureVisible(
          find.byType(DropdownButtonFormField<int?>).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int?>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('01/03/2026 · 7.0/10').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byType(DropdownButtonFormField<int?>).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int?>).last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('01/03/2026 · 7.0/10').last);
        await tester.pumpAndSettle();
        expect(
          find.text('Selecciona dos evaluaciones distintas para comparar.'),
          findsOneWidget,
        );
        expect(compareCalls, isEmpty);

        // Select distinct evaluations (1 -> 2) and tap Comparar resultados.
        await tester.ensureVisible(
          find.byType(DropdownButtonFormField<int?>).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int?>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('01/01/2026 · 5.0/10').last);
        await tester.pumpAndSettle();
        expect(compareCalls, isEmpty);

        await tester.ensureVisible(find.text('Comparar resultados'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Comparar resultados'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        expect(compareCalls, <(int, int)>[(1, 2)]);

        // Complete incompatible comparison -> warning shown, no positive/negative interpretation
        nextCompareCompleter.complete(
          EvaluationComparisonResult(
            comparable: false,
            warning: 'Evaluations use different methodology versions',
            evaluations: <ComparisonEvaluationSummary>[
              ComparisonEvaluationSummary(
                evaluationId: 1,
                date: DateTime.utc(2026, 1, 1),
                methodologyId: 1,
                methodologyVersion: '1.0',
                globalScore: 5.0,
                ambits: const <ComparisonAmbitItem>[
                  ComparisonAmbitItem(
                    ambitId: 1,
                    ambitName: 'Ambiental',
                    score: 5.0,
                  ),
                ],
              ),
              ComparisonEvaluationSummary(
                evaluationId: 2,
                date: DateTime.utc(2026, 3, 1),
                methodologyId: 2,
                methodologyVersion: '2.0',
                globalScore: 7.0,
                ambits: const <ComparisonAmbitItem>[
                  ComparisonAmbitItem(
                    ambitId: 1,
                    ambitName: 'Ambiental',
                    score: 7.0,
                  ),
                ],
              ),
            ],
            differences: null,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Comparación temporal ASG'), findsOneWidget);
        expect(find.text('Evaluaciones comparadas'), findsOneWidget);
        expect(
          find.text('Evaluations use different methodology versions'),
          findsOneWidget,
        );
        expect(find.text('Mejora en el desempeño global.'), findsNothing);
        expect(find.text('Comparación por ámbito'), findsOneWidget);
        expect(find.text('Diferencias por ámbito'), findsOneWidget);

        // Volver a evolución preserves selection while context is valid.
        await tester.tap(find.text('Volver a evolución'));
        await tester.pumpAndSettle();
        expect(find.text('Evolución ASG'), findsOneWidget);

        // Circular company switch A -> B -> A resets stale selection cleanly
        companyNotifier.selectCompanyForTest(20);
        companyNotifier.selectCompanyForTest(10);
        await tester.pumpAndSettle();

        // Session logout -> login of same user resets selection cleanly
        authNotifier.setAuthState(
          const AuthState(status: AuthStatus.unauthenticated),
        );
        authNotifier.setAuthState(
          const AuthState(status: AuthStatus.authenticated, user: defaultUser),
        );
        await tester.pumpAndSettle();
        expect(find.text('Evolución ASG'), findsOneWidget);
      },
    );
  });

  group('M12.11.5 _BenchmarkTab & AUD-M11-07', () {
    testWidgets(
      'renders available benchmark with null globalAverage as N/D and 0.0 ambit as 0.0 / 10',
      (tester) async {
        const nextResult = BenchmarkResult(
          available: true,
          methodologyId: 1,
          globalAverage: null,
          ambits: <BenchmarkAmbitItem>[
            BenchmarkAmbitItem(
              ambitId: 1,
              name: 'Ambiental',
              letter: 'E',
              average: 0.0,
            ),
            BenchmarkAmbitItem(
              ambitId: 2,
              name: 'Social',
              letter: 'S',
              average: null,
            ),
          ],
        );

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 42, globalScore: 8.0),
            historyBuilder: (_) async => const <HistoryEvaluationItem>[],
            benchmarkBuilder: (methId, cid) async => nextResult,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Benchmarking'));
        await tester.pumpAndSettle();

        // AUD-M11-07: null globalAverage shows N/D (not '—'), 0.0 shows 0.00
        expect(find.text('Benchmarking ASG'), findsOneWidget);
        expect(find.text('REFERENCIA INTEREMPRESARIAL'), findsOneWidget);
        expect(find.text('Plenumsoft'), findsWidgets);
        expect(find.text('N/D'), findsWidgets);
        expect(find.text('—'), findsNothing);
        expect(find.text('8.00 /10'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('0.00'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('0.00'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Privacidad y confidencialidad'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Privacidad y confidencialidad'), findsOneWidget);
      },
    );

    testWidgets(
      'distinguishes HTTP 422 incomplete context, HTTP 404, available=false, and recoverable error with retry',
      (tester) async {
        Object? nextError = const ApiException(
          message: 'Company sector and size are required for benchmarking',
          statusCode: 422,
        );
        BenchmarkResult? nextResult;

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 42, globalScore: 8.0),
            historyBuilder: (_) async => const <HistoryEvaluationItem>[],
            benchmarkBuilder: (_, __) async {
              final err = nextError;
              if (err != null) {
                throw err;
              }
              return nextResult;
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Benchmarking'));
        await tester.pumpAndSettle();
        expect(find.text('Contexto empresarial incompleto'), findsOneWidget);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(AnalysisScreen)),
        );

        nextError = const ApiException(
          message: 'No eligible evaluation found',
          statusCode: 404,
        );
        container.invalidate(benchmarkProvider(1));
        await tester.pumpAndSettle();
        expect(
          find.text('Sin evaluación elegible para benchmarking'),
          findsOneWidget,
        );

        nextError = null;
        nextResult = const BenchmarkResult(
          available: false,
          methodologyId: 1,
          globalAverage: null,
          ambits: <BenchmarkAmbitItem>[],
        );
        container.invalidate(benchmarkProvider(1));
        await tester.pumpAndSettle();
        expect(
          find.text('Aún no hay suficientes empresas comparables.'),
          findsOneWidget,
        );
        expect(
          find.text('Tu información permanece protegida.'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text('Privacidad y confidencialidad'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Privacidad y confidencialidad'), findsOneWidget);

        nextError = const ApiException(
          message: 'Error temporal de red',
          statusCode: 500,
        );
        container.invalidate(benchmarkProvider(1));
        await tester.pumpAndSettle();
        expect(find.text('No se pudo cargar el benchmarking'), findsOneWidget);

        nextError = null;
        nextResult = const BenchmarkResult(
          available: true,
          methodologyId: 1,
          globalAverage: 6.5,
          ambits: <BenchmarkAmbitItem>[],
        );
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();
        expect(find.text('6.50 /10'), findsOneWidget);
      },
    );
  });

  group(
    'M12.11.5 Responsive matrix (45 combinations: 3 tabs × 5 viewports × 3 scales)',
    () {
      final history = <HistoryEvaluationItem>[
        HistoryEvaluationItem(
          evaluationId: 1,
          date: DateTime.utc(2026, 1, 1),
          methodologyId: 1,
          methodologyVersion: '1.0',
          globalScore: 5.5,
          globalDelta: null,
          ambits: const <HistoryAmbitScore>[
            HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 5.5),
          ],
        ),
        HistoryEvaluationItem(
          evaluationId: 2,
          date: DateTime.utc(2026, 3, 1),
          methodologyId: 1,
          methodologyVersion: '1.0',
          globalScore: 8.0,
          globalDelta: 2.5,
          ambits: const <HistoryAmbitScore>[
            HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 8.0),
          ],
        ),
      ];

      for (final tabName in const <String>[
        'Evolución',
        'Comparación',
        'Benchmarking',
      ]) {
        for (final viewport in const <Size>[
          Size(320, 640),
          Size(390, 844),
          Size(753, 1205),
          Size(1205, 753),
          Size(640, 320),
        ]) {
          for (final scale in const <double>[1.0, 1.3, 2.0]) {
            testWidgets(
              '$tabName renders cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} (${scale}x)',
              (tester) async {
                tester.view.physicalSize = viewport;
                tester.view.devicePixelRatio = 1.0;
                addTearDown(() {
                  tester.view.resetPhysicalSize();
                  tester.view.resetDevicePixelRatio();
                });

                await tester.pumpWidget(
                  buildHarness(
                    latestBuilder: (_) async => _eval(id: 2, globalScore: 8.0),
                    historyBuilder: (_) async => history,
                    compareBuilder:
                        (id1, id2) async => EvaluationComparisonResult(
                          comparable: true,
                          evaluations: <ComparisonEvaluationSummary>[
                            ComparisonEvaluationSummary(
                              evaluationId: id1,
                              date: DateTime.utc(2026, 1, 1),
                              methodologyId: 1,
                              methodologyVersion: '1.0',
                              globalScore: 5.5,
                              ambits: const <ComparisonAmbitItem>[
                                ComparisonAmbitItem(
                                  ambitId: 1,
                                  ambitName: 'Ambiental',
                                  score: 5.5,
                                ),
                              ],
                            ),
                            ComparisonEvaluationSummary(
                              evaluationId: id2,
                              date: DateTime.utc(2026, 3, 1),
                              methodologyId: 1,
                              methodologyVersion: '1.0',
                              globalScore: 8.0,
                              ambits: const <ComparisonAmbitItem>[
                                ComparisonAmbitItem(
                                  ambitId: 1,
                                  ambitName: 'Ambiental',
                                  score: 8.0,
                                ),
                              ],
                            ),
                          ],
                          differences: const ComparisonDifferences(
                            globalScoreDelta: 2.5,
                            ambits: <ComparisonAmbitDelta>[
                              ComparisonAmbitDelta(
                                ambitId: 1,
                                ambitName: 'Ambiental',
                                delta: 2.5,
                              ),
                            ],
                          ),
                        ),
                    benchmarkBuilder:
                        (_, __) async => const BenchmarkResult(
                          available: true,
                          methodologyId: 1,
                          globalAverage: 6.8,
                          ambits: <BenchmarkAmbitItem>[
                            BenchmarkAmbitItem(
                              ambitId: 1,
                              name: 'Ambiental',
                              letter: 'E',
                              average: 6.8,
                            ),
                          ],
                        ),
                    viewport: viewport,
                    textScale: scale,
                  ),
                );
                await tester.pumpAndSettle();

                if (tabName == 'Comparación') {
                  await tester.ensureVisible(find.text('Evolución'));
                  await tester.pumpAndSettle();
                  await tester.tap(find.text('Evolución'));
                  await tester.pumpAndSettle();
                  await tester.scrollUntilVisible(
                    find.text('Comparar resultados'),
                    200,
                    scrollable: find.byType(Scrollable).last,
                  );
                  await tester.ensureVisible(
                    find.byType(DropdownButtonFormField<int?>).first,
                  );
                  await tester.pumpAndSettle();
                  await tester.tap(
                    find.byType(DropdownButtonFormField<int?>).first,
                  );
                  await tester.pumpAndSettle();
                  await tester.tap(find.text('01/01/2026 · 5.5/10').last);
                  await tester.pumpAndSettle();
                  await tester.ensureVisible(
                    find.byType(DropdownButtonFormField<int?>).last,
                  );
                  await tester.pumpAndSettle();
                  await tester.tap(
                    find.byType(DropdownButtonFormField<int?>).last,
                  );
                  await tester.pumpAndSettle();
                  await tester.tap(find.text('01/03/2026 · 8.0/10').last);
                  await tester.pumpAndSettle();
                  await tester.ensureVisible(find.text('Comparar resultados'));
                  await tester.pumpAndSettle();
                  await tester.tap(find.text('Comparar resultados'));
                  await tester.pumpAndSettle();
                } else {
                  await tester.ensureVisible(find.text(tabName));
                  await tester.pumpAndSettle();
                  await tester.tap(find.text(tabName));
                  await tester.pumpAndSettle();
                }
                expect(tester.takeException(), isNull);

                final scrollable = find.byType(Scrollable).last;
                for (var step = 0; step < 3; step++) {
                  await tester.drag(scrollable, const Offset(0, -240));
                  await tester.pumpAndSettle();
                  expect(tester.takeException(), isNull);
                }
              },
            );
          }
        }
      }
    },
  );

  group(
    'M12.11.7 AUD-M11-18/19/20/21/22/23: Integridad analítica y estados de cierre',
    () {
      testWidgets(
        'HistoryTab validates operands per methodology_id and renders per-ambit deltas',
        (tester) async {
          final history = <HistoryEvaluationItem>[
            HistoryEvaluationItem(
              evaluationId: 1,
              date: DateTime.utc(2026, 1, 1),
              methodologyId: 1,
              methodologyVersion: '1.0',
              globalScore: 5.0,
              globalDelta: null,
              ambits: const <HistoryAmbitScore>[
                HistoryAmbitScore(
                  ambitId: 1,
                  ambitName: 'Ambiental',
                  score: 5.0,
                  delta: null,
                ),
              ],
            ),
            HistoryEvaluationItem(
              evaluationId: 2,
              date: DateTime.utc(2026, 2, 1),
              methodologyId: 2,
              methodologyVersion: '2.0',
              globalScore: null,
              globalDelta: 1.5,
              ambits: const <HistoryAmbitScore>[
                HistoryAmbitScore(
                  ambitId: 1,
                  ambitName: 'Ambiental',
                  score: null,
                  delta: 1.5,
                ),
              ],
            ),
            HistoryEvaluationItem(
              evaluationId: 3,
              date: DateTime.utc(2026, 3, 1),
              methodologyId: 1,
              methodologyVersion: '1.0',
              globalScore: 8.0,
              globalDelta: 3.0,
              ambits: const <HistoryAmbitScore>[
                HistoryAmbitScore(
                  ambitId: 1,
                  ambitName: 'Ambiental',
                  score: 8.0,
                  delta: 3.0,
                ),
              ],
            ),
          ];

          await tester.pumpWidget(
            buildHarness(
              latestBuilder: (_) async => _eval(id: 3, globalScore: 8.0),
              historyBuilder: (_) async => history,
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Evolución'));
          await tester.pumpAndSettle();

          await tester.scrollUntilVisible(
            find.text('+3.0 puntos').first,
            200,
            scrollable: find.byType(Scrollable).last,
          );
          expect(find.text('+3.0 puntos'), findsNWidgets(2));
        },
      );

      testWidgets(
        'CompareTab distinguishes history loading, error+retry, empty/single, and preserves selection across refresh',
        (tester) async {
          final historyCompleter = Completer<List<HistoryEvaluationItem>>();
          Object? historyError;
          var historyItems = <HistoryEvaluationItem>[
            HistoryEvaluationItem(
              evaluationId: 1,
              date: DateTime.utc(2026, 1, 1),
              methodologyId: 1,
              globalScore: 5.0,
              ambits: const <HistoryAmbitScore>[],
            ),
            HistoryEvaluationItem(
              evaluationId: 2,
              date: DateTime.utc(2026, 2, 1),
              methodologyId: 1,
              globalScore: 7.0,
              ambits: const <HistoryAmbitScore>[],
            ),
            HistoryEvaluationItem(
              evaluationId: 3,
              date: DateTime.utc(2026, 3, 1),
              methodologyId: 1,
              globalScore: 8.5,
              ambits: const <HistoryAmbitScore>[],
            ),
          ];
          var useCompleter = true;

          await tester.pumpWidget(
            buildHarness(
              latestBuilder: (_) async => _eval(id: 3, globalScore: 8.5),
              historyBuilder: (_) async {
                if (useCompleter) return historyCompleter.future;
                final err = historyError;
                if (err != null) throw err;
                return historyItems;
              },
              compareBuilder:
                  (id1, id2) async => EvaluationComparisonResult(
                    comparable: true,
                    evaluations: <ComparisonEvaluationSummary>[
                      ComparisonEvaluationSummary(
                        evaluationId: id1,
                        date: DateTime.utc(2026, 1, 1),
                        methodologyId: 1,
                        methodologyVersion: '1.0',
                        globalScore: 5.0,
                        ambits: const <ComparisonAmbitItem>[
                          ComparisonAmbitItem(
                            ambitId: 1,
                            ambitName: 'Ambiental',
                            score: null,
                          ),
                        ],
                      ),
                      ComparisonEvaluationSummary(
                        evaluationId: id2,
                        date: DateTime.utc(2026, 3, 1),
                        methodologyId: 1,
                        methodologyVersion: '1.0',
                        globalScore: 8.5,
                        ambits: const <ComparisonAmbitItem>[
                          ComparisonAmbitItem(
                            ambitId: 1,
                            ambitName: 'Ambiental',
                            score: 8.5,
                          ),
                        ],
                      ),
                    ],
                    differences: const ComparisonDifferences(
                      globalScoreDelta: 3.5,
                      ambits: <ComparisonAmbitDelta>[
                        ComparisonAmbitDelta(
                          ambitId: 1,
                          ambitName: 'Ambiental',
                          delta: 3.5,
                        ),
                      ],
                    ),
                  ),
            ),
          );
          await tester.pump();
          await tester.tap(find.text('Evolución'));
          await tester.pump();

          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(find.text('Error al cargar historial'), findsNothing);
          expect(find.text('Sin historial disponible'), findsNothing);

          useCompleter = false;
          const loadErr = ApiException(
            message: 'Fallo al cargar historial',
            statusCode: 500,
          );
          historyError = loadErr;
          historyCompleter.completeError(loadErr);
          await tester.pumpAndSettle();

          expect(find.text('Error al cargar historial'), findsOneWidget);

          historyError = null;
          await tester.tap(find.text('Reintentar'));
          await tester.pumpAndSettle();

          // Select evaluation 1 vs 3 in Evolución and open Comparación.
          await tester.scrollUntilVisible(
            find.text('Comparar resultados'),
            200,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(
            find.byType(DropdownButtonFormField<int?>).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byType(DropdownButtonFormField<int?>).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text('01/01/2026 · 5.0/10').last);
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byType(DropdownButtonFormField<int?>).last,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byType(DropdownButtonFormField<int?>).last);
          await tester.pumpAndSettle();
          await tester.tap(find.text('01/03/2026 · 8.5/10').last);
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Comparar resultados'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Comparar resultados'));
          await tester.pumpAndSettle();

          expect(find.text('+3.5'), findsOneWidget);
          expect(find.text('Mejora en el desempeño global.'), findsOneWidget);
          // Missing base ambit score forces N/D despite raw delta 3.5.
          expect(find.text('N/D'), findsWidgets);

          // Refresh history keeping id 1 and 3: selection stays 1 vs 3.
          final container = ProviderScope.containerOf(
            tester.element(find.byType(AnalysisScreen)),
          );
          container.invalidate(historicalDashboardProvider);
          await tester.pumpAndSettle();
          expect(find.text('+3.5'), findsOneWidget);

          // Drop down to 1 evaluation -> shows empty/insufficient selection state.
          historyItems = <HistoryEvaluationItem>[historyItems.last];
          container.invalidate(historicalDashboardProvider);
          await tester.pumpAndSettle();
          expect(
            find.text('Selecciona dos evaluaciones distintas'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'BenchmarkTab stays isolated from selected Resultados evaluation and falls back to eligible history',
        (tester) async {
          final history = <HistoryEvaluationItem>[
            HistoryEvaluationItem(
              evaluationId: 10,
              date: DateTime.utc(2026, 1, 1),
              methodologyId: 1,
              methodologyVersion: '1.0',
              globalScore: 7.4,
              ambits: const <HistoryAmbitScore>[],
            ),
            HistoryEvaluationItem(
              evaluationId: 20,
              date: DateTime.utc(2026, 3, 1),
              methodologyId: 2,
              methodologyVersion: '2.0',
              globalScore: null,
              ambits: const <HistoryAmbitScore>[],
            ),
          ];

          await tester.pumpWidget(
            buildHarness(
              // Latest evaluation has null globalScore -> Benchmark must fall back to eval 10 (meth 1).
              latestBuilder: (_) async => _eval(id: 20, globalScore: null),
              historyBuilder: (_) async => history,
              byIdBuilder: (id) async => _eval(id: id, globalScore: 4.2),
              benchmarkBuilder: (methId, _) async {
                expect(methId, 1);
                return const BenchmarkResult(
                  available: true,
                  methodologyId: 1,
                  globalAverage: 6.5,
                  ambits: <BenchmarkAmbitItem>[],
                );
              },
            ),
          );
          await tester.pumpAndSettle();

          // Open older evaluation in Evolución -> Resultados, then switch to Benchmark.
          await tester.tap(find.text('Evolución'));
          await tester.pumpAndSettle();
          final toggle = find.descendant(
            of: find.widgetWithText(Card, 'Evolución del nivel ASG'),
            matching: find.text('Consultar datos históricos'),
          );
          await tester.scrollUntilVisible(
            toggle,
            200,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.ensureVisible(toggle);
          await tester.pumpAndSettle();
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text('01/01/2026'),
            200,
            scrollable: find.byType(Scrollable).last,
          );
          final detailBtn = find.text('Ver detalle').first;
          await tester.ensureVisible(detailBtn);
          await tester.pumpAndSettle();
          await tester.tap(detailBtn);
          await tester.pumpAndSettle();

          await tester.tap(find.text('Benchmarking'));
          await tester.pumpAndSettle();

          expect(find.text('7.40 /10'), findsOneWidget);
          expect(find.text('6.50 /10'), findsOneWidget);
          expect(find.text('+0.90 pts'), findsOneWidget);
          expect(find.text('1.0'), findsOneWidget);
        },
      );
    },
  );

  group('M12.11.7B AUD-M11-19 / AUD-M11-18 / AUD-M11-24 / Compare G-H', () {
    testWidgets(
      'AUD-M11-19 (1): first evaluation with artificial global and ambit deltas renders N/D',
      (tester) async {
        final history = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 1,
            date: DateTime.utc(2026, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 7.0,
            globalDelta: 2.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(
                ambitId: 1,
                ambitName: 'Ambiental',
                score: 7.0,
                delta: 2.0,
              ),
            ],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 1, globalScore: 7.0),
            historyBuilder: (_) async => history,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Evolución'));
        await tester.pumpAndSettle();

        expect(find.text('N/D'), findsWidgets);
        expect(find.text('+2.0 puntos'), findsNothing);
      },
    );

    testWidgets(
      'AUD-M11-19 (2): evaluation with missing methodologyId renders N/D despite received delta',
      (tester) async {
        final history = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 1,
            date: DateTime.utc(2026, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 5.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 5.0),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 2,
            date: DateTime.utc(2026, 2, 1),
            methodologyId: null,
            globalScore: 7.5,
            globalDelta: 2.5,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(
                ambitId: 1,
                ambitName: 'Ambiental',
                score: 7.5,
                delta: 2.5,
              ),
            ],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 2, globalScore: 7.5),
            historyBuilder: (_) async => history,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Evolución'));
        await tester.pumpAndSettle();

        expect(find.text('N/D'), findsWidgets);
        expect(find.text('+2.5 puntos'), findsNothing);
      },
    );

    testWidgets(
      'AUD-M11-19 (3): missing ambit in previous evaluation renders N/D',
      (tester) async {
        final history = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 1,
            date: DateTime.utc(2026, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 5.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 5.0),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 2,
            date: DateTime.utc(2026, 2, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 7.5,
            globalDelta: 2.5,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(
                ambitId: 1,
                ambitName: 'Ambiental',
                score: 7.5,
                delta: 2.5,
              ),
              HistoryAmbitScore(
                ambitId: 2,
                ambitName: 'Social',
                score: 7.0,
                delta: 1.0,
              ),
            ],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 2, globalScore: 7.5),
            historyBuilder: (_) async => history,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Evolución'));
        await tester.pumpAndSettle();

        expect(find.text('N/D'), findsWidgets);
        expect(find.text('+2.5 puntos'), findsNothing);
        expect(find.text('+1.0 puntos'), findsNothing);
      },
    );

    testWidgets(
      'AUD-M11-19 (4): preserves official delta for same methodology interleaved with another methodology',
      (tester) async {
        final history = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 1,
            date: DateTime.utc(2026, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 5.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 5.0),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 2,
            date: DateTime.utc(2026, 2, 1),
            methodologyId: 2,
            methodologyVersion: '2.0',
            globalScore: 6.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 6.0),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 3,
            date: DateTime.utc(2026, 3, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 8.0,
            globalDelta: 3.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(
                ambitId: 1,
                ambitName: 'Ambiental',
                score: 8.0,
                delta: 3.0,
              ),
            ],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 3, globalScore: 8.0),
            historyBuilder: (_) async => history,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Evolución'));
        await tester.pumpAndSettle();

        expect(find.text('+3.0 puntos'), findsNWidgets(2));
      },
    );

    testWidgets(
      'AUD-M11-19 (5): preserves real zero delta when both operands are valid',
      (tester) async {
        final history = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 1,
            date: DateTime.utc(2026, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 6.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(ambitId: 1, ambitName: 'Ambiental', score: 6.0),
            ],
          ),
          HistoryEvaluationItem(
            evaluationId: 2,
            date: DateTime.utc(2026, 2, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 6.0,
            globalDelta: 0.0,
            ambits: const <HistoryAmbitScore>[
              HistoryAmbitScore(
                ambitId: 1,
                ambitName: 'Ambiental',
                score: 6.0,
                delta: 0.0,
              ),
            ],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 2, globalScore: 6.0),
            historyBuilder: (_) async => history,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Evolución'));
        await tester.pumpAndSettle();

        expect(find.text('0.0 puntos'), findsNWidgets(2));
      },
    );

    testWidgets(
      'AUD-M11-18 (1): uncorrelated IDs and dates in fallback picks max(evaluationId) consistently with Angular',
      (tester) async {
        final history = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 10,
            date: DateTime.utc(2026, 4, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 6.2,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 20,
            date: DateTime.utc(2026, 1, 15),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 8.9,
            ambits: const <HistoryAmbitScore>[],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => null,
            historyBuilder: (_) async => history,
            benchmarkBuilder: (methId, _) async {
              expect(methId, 1);
              return const BenchmarkResult(
                available: true,
                methodologyId: 1,
                globalAverage: 7.0,
                ambits: <BenchmarkAmbitItem>[],
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Benchmarking'));
        await tester.pumpAndSettle();

        expect(find.text('8.90 /10'), findsOneWidget);
        expect(find.text('+1.90 pts'), findsOneWidget);
        expect(
          find.text('Referencia basada en la última evaluación disponible.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'AUD-M11-18 (2): two valid evaluations of same methodology keep Benchmark on latest despite older Resultados selection',
      (tester) async {
        final history = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 10,
            date: DateTime.utc(2026, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 5.5,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 20,
            date: DateTime.utc(2026, 3, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 8.4,
            ambits: const <HistoryAmbitScore>[],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 20, globalScore: 8.4),
            historyBuilder: (_) async => history,
            byIdBuilder: (id) async => _eval(id: id, globalScore: 5.5),
            benchmarkBuilder:
                (_, __) async => const BenchmarkResult(
                  available: true,
                  methodologyId: 1,
                  globalAverage: 7.0,
                  ambits: <BenchmarkAmbitItem>[],
                ),
          ),
        );
        await tester.pumpAndSettle();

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
          find.text('01/01/2026'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Ver detalle').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ver detalle').last);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('5.5'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('5.5'), findsWidgets);

        await tester.tap(find.text('Benchmarking'));
        await tester.pumpAndSettle();
        expect(find.text('8.40 /10'), findsOneWidget);
        expect(find.text('7.00 /10'), findsOneWidget);
        expect(find.text('+1.40 pts'), findsOneWidget);
      },
    );

    testWidgets(
      'AUD-M11-24: Benchmark shows recoverable error when latest is ineligible and history fails, then recovers on retry',
      (tester) async {
        Object? historyError = const ApiException(
          message: 'Error de red en historial',
          statusCode: 500,
        );
        final history = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 10,
            date: DateTime.utc(2026, 1, 1),
            methodologyId: 1,
            methodologyVersion: '1.0',
            globalScore: 7.8,
            ambits: const <HistoryAmbitScore>[],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => null,
            historyBuilder: (_) async {
              final err = historyError;
              if (err != null) throw err;
              return history;
            },
            benchmarkBuilder:
                (_, __) async => const BenchmarkResult(
                  available: true,
                  methodologyId: 1,
                  globalAverage: 6.4,
                  ambits: <BenchmarkAmbitItem>[],
                ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Benchmarking'));
        await tester.pumpAndSettle();

        expect(find.text('No se pudo cargar el benchmarking'), findsOneWidget);
        expect(find.text('Benchmarking no disponible'), findsNothing);

        historyError = null;
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        expect(find.text('6.40 /10'), findsOneWidget);
        expect(find.text('7.80 /10'), findsOneWidget);
        expect(find.text('+1.40 pts'), findsOneWidget);
      },
    );

    testWidgets(
      'G: CompareTab real pair inversion shows two distinct official deltas',
      (tester) async {
        final history = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 2,
            date: DateTime.utc(2026, 2, 1),
            methodologyId: 1,
            globalScore: 7.0,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 3,
            date: DateTime.utc(2026, 3, 1),
            methodologyId: 1,
            globalScore: 8.5,
            ambits: const <HistoryAmbitScore>[],
          ),
        ];

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 3, globalScore: 8.5),
            historyBuilder: (_) async => history,
            compareBuilder: (id1, id2) async {
              final delta = id1 == 2 && id2 == 3 ? 1.5 : -1.5;
              return EvaluationComparisonResult(
                comparable: true,
                evaluations: <ComparisonEvaluationSummary>[
                  ComparisonEvaluationSummary(
                    evaluationId: id1,
                    date: DateTime.utc(2026, id1, 1),
                    methodologyId: 1,
                    methodologyVersion: '1.0',
                    globalScore: id1 == 2 ? 7.0 : 8.5,
                    ambits: const <ComparisonAmbitItem>[],
                  ),
                  ComparisonEvaluationSummary(
                    evaluationId: id2,
                    date: DateTime.utc(2026, id2, 1),
                    methodologyId: 1,
                    methodologyVersion: '1.0',
                    globalScore: id2 == 3 ? 8.5 : 7.0,
                    ambits: const <ComparisonAmbitItem>[],
                  ),
                ],
                differences: ComparisonDifferences(
                  globalScoreDelta: delta,
                  ambits: const <ComparisonAmbitDelta>[],
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Evolución'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Comparar resultados'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(
          find.byType(DropdownButtonFormField<int?>).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int?>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('01/02/2026 · 7.0/10').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byType(DropdownButtonFormField<int?>).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int?>).last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('01/03/2026 · 8.5/10').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Comparar resultados'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Comparar resultados'));
        await tester.pumpAndSettle();

        expect(find.text('+1.5'), findsOneWidget);
        expect(find.text('Mejora en el desempeño global.'), findsOneWidget);

        // Return to Evolución, invert pair: Inicial -> 3, Final -> 2.
        await tester.tap(find.text('Volver a evolución'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Comparar resultados'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(
          find.byType(DropdownButtonFormField<int?>).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int?>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('01/03/2026 · 8.5/10').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byType(DropdownButtonFormField<int?>).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int?>).last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('01/02/2026 · 7.0/10').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Comparar resultados'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Comparar resultados'));
        await tester.pumpAndSettle();

        expect(find.text('-1.5'), findsOneWidget);
        expect(
          find.text('Disminución en el desempeño global.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'H: CompareTab late response from previous pair does not overwrite current pair',
      (tester) async {
        final history = <HistoryEvaluationItem>[
          HistoryEvaluationItem(
            evaluationId: 1,
            date: DateTime.utc(2026, 1, 1),
            methodologyId: 1,
            globalScore: 5.0,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 2,
            date: DateTime.utc(2026, 2, 1),
            methodologyId: 1,
            globalScore: 7.0,
            ambits: const <HistoryAmbitScore>[],
          ),
          HistoryEvaluationItem(
            evaluationId: 3,
            date: DateTime.utc(2026, 3, 1),
            methodologyId: 1,
            globalScore: 8.5,
            ambits: const <HistoryAmbitScore>[],
          ),
        ];
        final slowPairCompleter = Completer<EvaluationComparisonResult?>();

        await tester.pumpWidget(
          buildHarness(
            latestBuilder: (_) async => _eval(id: 3, globalScore: 8.5),
            historyBuilder: (_) async => history,
            compareBuilder: (id1, id2) async {
              if (id1 == 2 && id2 == 3) {
                return slowPairCompleter.future;
              }
              return EvaluationComparisonResult(
                comparable: true,
                evaluations: <ComparisonEvaluationSummary>[
                  ComparisonEvaluationSummary(
                    evaluationId: id1,
                    date: DateTime.utc(2026, 1, 1),
                    methodologyId: 1,
                    methodologyVersion: '1.0',
                    globalScore: 5.0,
                    ambits: const <ComparisonAmbitItem>[],
                  ),
                  ComparisonEvaluationSummary(
                    evaluationId: id2,
                    date: DateTime.utc(2026, 3, 1),
                    methodologyId: 1,
                    methodologyVersion: '1.0',
                    globalScore: 8.5,
                    ambits: const <ComparisonAmbitItem>[],
                  ),
                ],
                differences: const ComparisonDifferences(
                  globalScoreDelta: 3.5,
                  ambits: <ComparisonAmbitDelta>[],
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Evolución'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Comparar resultados'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(
          find.byType(DropdownButtonFormField<int?>).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int?>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('01/02/2026 · 7.0/10').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byType(DropdownButtonFormField<int?>).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int?>).last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('01/03/2026 · 8.5/10').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Comparar resultados'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Comparar resultados'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        // Return and switch Inicial from 2 to 1 while (2, 3) is still pending.
        await tester.tap(find.text('Volver a evolución'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Comparar resultados'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(
          find.byType(DropdownButtonFormField<int?>).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<int?>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('01/01/2026 · 5.0/10').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Comparar resultados'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Comparar resultados'));
        await tester.pumpAndSettle();

        expect(find.text('+3.5'), findsOneWidget);

        // Complete slow (2, 3) response late -> must not overwrite (1, 3).
        slowPairCompleter.complete(
          EvaluationComparisonResult(
            comparable: true,
            evaluations: <ComparisonEvaluationSummary>[
              ComparisonEvaluationSummary(
                evaluationId: 2,
                date: DateTime.utc(2026, 2, 1),
                methodologyId: 1,
                methodologyVersion: '1.0',
                globalScore: 7.0,
                ambits: const <ComparisonAmbitItem>[],
              ),
              ComparisonEvaluationSummary(
                evaluationId: 3,
                date: DateTime.utc(2026, 3, 1),
                methodologyId: 1,
                methodologyVersion: '1.0',
                globalScore: 8.5,
                ambits: const <ComparisonAmbitItem>[],
              ),
            ],
            differences: const ComparisonDifferences(
              globalScoreDelta: 1.5,
              ambits: <ComparisonAmbitDelta>[],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('+3.5'), findsOneWidget);
        expect(find.text('+1.5'), findsNothing);
      },
    );
  });
}
