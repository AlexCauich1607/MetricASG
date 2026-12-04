import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/asg_app_bar.dart';
import '../../../core/widgets/asg_company_context_card.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../dashboard/presentation/dashboard_screen.dart';
import '../../evidence/models/evaluation_evidence.dart';
import '../data/analysis_repository.dart';
import '../models/analysis_models.dart';
import '../models/evaluation_result.dart';
import 'analysis_charts.dart';

String _formatScoreOutOfTen(double? score) {
  if (score == null || !isValidAsgScore(score)) return 'N/D';
  return '${score.toStringAsFixed(1)} / 10';
}

String _formatCompactScore(double? score) {
  if (score == null || !isValidAsgScore(score)) return 'N/D';
  return '${score.toStringAsFixed(1)}/10';
}

String _formatDeltaPoints(double? delta) {
  if (delta == null || !delta.isFinite) return 'N/D';
  return '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)} pts';
}

/// Resuelve la etiqueta de madurez estrictamente a partir del dato oficial del
/// servidor, sin inferir madurez local mediante un cero artificial (AUD-M11-06).
({String label, String? colorHex, bool isOfficial}) resolveOfficialMaturity(
  String rawLevel,
  String? rawColorHex,
) {
  final trimmed = rawLevel.trim();
  if (trimmed.isEmpty) {
    return (label: 'No disponible', colorHex: null, isOfficial: false);
  }
  final cleanColor = rawColorHex?.trim();
  return (
    label: trimmed,
    colorHex: (cleanColor != null && cleanColor.isNotEmpty) ? cleanColor : null,
    isOfficial: true,
  );
}

/// Resultado determinista de fortalezas y oportunidades sin `?? 0` (AUD-M11-04/15).
class AmbitHighlights {
  const AmbitHighlights({
    this.highest = const <ResultAmbit>[],
    this.lowest = const <ResultAmbit>[],
    this.singleValidAmbit,
    this.allTiedScore,
    this.isPartialProfile = false,
  });

  final List<ResultAmbit> highest;
  final List<ResultAmbit> lowest;
  final ResultAmbit? singleValidAmbit;
  final double? allTiedScore;
  final bool isPartialProfile;

  bool get isEmpty =>
      highest.isEmpty &&
      lowest.isEmpty &&
      singleValidAmbit == null &&
      allTiedScore == null;
}

/// Calcula fortalezas y oportunidades únicamente sobre puntuaciones válidas,
/// preservando `0.0` real y evitando declarar fortalezas/oportunidades cuando
/// existe un único ámbito válido o empate total (AUD-M11-15).
AmbitHighlights computeAmbitHighlights(List<ResultAmbit> ambits) {
  final scored = <({ResultAmbit ambit, double score})>[];
  for (final ambit in ambits) {
    final score = ambit.score;
    if (score != null && isValidAsgScore(score)) {
      scored.add((ambit: ambit, score: score));
    }
  }
  if (scored.isEmpty) {
    return const AmbitHighlights();
  }

  scored.sort((a, b) => b.score.compareTo(a.score));
  if (scored.length == 1) {
    return AmbitHighlights(
      singleValidAmbit: scored.first.ambit,
      isPartialProfile: scored.length < ambits.length,
    );
  }

  final topScore = scored.first.score;
  final bottomScore = scored.last.score;
  if ((topScore - bottomScore).abs() < 1e-9) {
    return AmbitHighlights(
      allTiedScore: topScore,
      isPartialProfile: scored.length < ambits.length,
    );
  }

  final highest = scored
      .where((entry) => (entry.score - topScore).abs() < 1e-9)
      .map((entry) => entry.ambit)
      .toList(growable: false);
  final lowest = scored
      .where((entry) => (entry.score - bottomScore).abs() < 1e-9)
      .map((entry) => entry.ambit)
      .toList(growable: false);

  return AmbitHighlights(
    highest: highest,
    lowest: lowest,
    isPartialProfile: scored.length < ambits.length,
  );
}

class _AsyncContextSnapshot {
  const _AsyncContextSnapshot({
    required this.generation,
    required this.companyId,
    required this.contextRevision,
    required this.userId,
    required this.authGeneration,
    required this.effectiveEvaluationId,
  });

  final int generation;
  final int? companyId;
  final int contextRevision;
  final int? userId;
  final int authGeneration;
  final int effectiveEvaluationId;
}

class AnalysisScreen extends ConsumerStatefulWidget {
  const AnalysisScreen({
    super.key,
    this.openFileHandler,
    this.launchUrlHandler,
  });

  /// Handler opcional para apertura de archivos locales (facilita verificación
  /// determinista en pruebas sin alterar el contrato por defecto de `OpenFilex`).
  final Future<OpenResult> Function(String path)? openFileHandler;

  /// Handler opcional para apertura de enlaces HTTPS (facilita verificación
  /// determinista en pruebas sin alterar el contrato por defecto de `url_launcher`).
  final Future<bool> Function(Uri uri)? launchUrlHandler;

  @override
  ConsumerState<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends ConsumerState<AnalysisScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  ProviderSubscription<CompanyContextState>? _companySub;
  ProviderSubscription<AuthState>? _authSub;
  ProviderSubscription<AsyncValue<EvaluationResult?>>? _latestResultSub;
  int? _selectedEvaluationId;
  int? _lastEffectiveEvaluationId;
  int _contextGeneration = 0;
  int _pdfRequestSeq = 0;
  int _evidenceRequestSeq = 0;
  int _aiRequestSeq = 0;
  bool _downloadingPdf = false;
  int? _downloadingEvidenceId;
  bool _loadingAiExplanation = false;
  AiExplanationResult? _aiExplanation;
  String? _aiExplanationError;
  bool _showComparisonView = false;
  int? _compareInitialId;
  int? _compareFinalId;
  int? _submittedCompareInitialId;
  int? _submittedCompareFinalId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });

    _companySub = ref.listenManual<CompanyContextState>(
      companyContextProvider,
      (prev, next) {
        if (prev?.selectedCompanyId != next.selectedCompanyId ||
            prev?.contextRevision != next.contextRevision) {
          if (!mounted) return;
          setState(() {
            _selectedEvaluationId = null;
            _lastEffectiveEvaluationId = null;
            _showComparisonView = false;
            _compareInitialId = null;
            _compareFinalId = null;
            _submittedCompareInitialId = null;
            _submittedCompareFinalId = null;
            _invalidateOperationContext();
          });
        }
      },
    );

    _authSub = ref.listenManual<AuthState>(authStateProvider, (prev, next) {
      if (prev?.status != next.status || prev?.user?.id != next.user?.id) {
        if (!mounted) return;
        setState(() {
          _selectedEvaluationId = null;
          _lastEffectiveEvaluationId = null;
          _showComparisonView = false;
          _compareInitialId = null;
          _compareFinalId = null;
          _submittedCompareInitialId = null;
          _submittedCompareFinalId = null;
          _invalidateOperationContext();
        });
      }
    });

    _latestResultSub = ref.listenManual<AsyncValue<EvaluationResult?>>(
      latestAnalysisResultProvider,
      (prev, next) {
        if (_selectedEvaluationId != null) return;
        final isDefinitiveNull =
            !next.isLoading &&
            !next.hasError &&
            next.hasValue &&
            next.value == null;
        if (isDefinitiveNull) {
          if (_lastEffectiveEvaluationId != null) {
            if (!mounted) return;
            setState(() {
              _lastEffectiveEvaluationId = null;
              _invalidateOperationContext();
            });
          }
          return;
        }
        final nextId = next.valueOrNull?.evaluationId;
        if (nextId != null &&
            _lastEffectiveEvaluationId != null &&
            nextId != _lastEffectiveEvaluationId) {
          if (!mounted) return;
          setState(() {
            _lastEffectiveEvaluationId = nextId;
            _invalidateOperationContext();
          });
        } else if (nextId != null) {
          _lastEffectiveEvaluationId = nextId;
        }
      },
    );
  }

  @override
  void dispose() {
    _companySub?.close();
    _authSub?.close();
    _latestResultSub?.close();
    _contextGeneration++;
    _tabController.dispose();
    super.dispose();
  }

  void _invalidateOperationContext() {
    _contextGeneration++;
    _downloadingPdf = false;
    _downloadingEvidenceId = null;
    _loadingAiExplanation = false;
    _aiExplanation = null;
    _aiExplanationError = null;
  }

  int? _resolveCurrentEffectiveEvaluationId() {
    if (_selectedEvaluationId != null) return _selectedEvaluationId;
    return ref.read(latestAnalysisResultProvider).valueOrNull?.evaluationId;
  }

  _AsyncContextSnapshot _captureSnapshot(int evaluationId) {
    final companyState = ref.read(companyContextProvider);
    final authState = ref.read(authStateProvider);
    final apiClient = ref.read(apiClientProvider);
    return _AsyncContextSnapshot(
      generation: _contextGeneration,
      companyId: companyState.selectedCompanyId,
      contextRevision: companyState.contextRevision,
      userId: authState.user?.id,
      authGeneration: apiClient.authGeneration,
      effectiveEvaluationId: evaluationId,
    );
  }

  bool _isSnapshotCurrent(_AsyncContextSnapshot snap) {
    if (!mounted || _contextGeneration != snap.generation) return false;
    final authState = ref.read(authStateProvider);
    if (!authState.isAuthenticated || authState.user?.id != snap.userId) {
      return false;
    }
    if (ref.read(apiClientProvider).authGeneration != snap.authGeneration) {
      return false;
    }
    final companyState = ref.read(companyContextProvider);
    if (companyState.selectedCompanyId != snap.companyId ||
        companyState.contextRevision != snap.contextRevision) {
      return false;
    }
    return _resolveCurrentEffectiveEvaluationId() == snap.effectiveEvaluationId;
  }

  Future<OpenResult> _openLocalFile(String path) async {
    final handler = widget.openFileHandler;
    if (handler != null) {
      return handler(path);
    }
    return OpenFilex.open(path);
  }

  Future<bool> _launchExternalHttps(Uri uri) async {
    final handler = widget.launchUrlHandler;
    if (handler != null) {
      return handler(uri);
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _downloadPdf(int evaluationId) async {
    if (_downloadingPdf) return;
    final snap = _captureSnapshot(evaluationId);
    final seq = ++_pdfRequestSeq;

    setState(() => _downloadingPdf = true);
    try {
      final file = await ref
          .read(analysisRepositoryProvider)
          .downloadCorporateReportPdf(evaluationId);
      if (!_isSnapshotCurrent(snap)) return;

      final openResult = await _openLocalFile(file.path);
      if (!_isSnapshotCurrent(snap)) return;
      if (openResult.type != ResultType.done) {
        final detail =
            openResult.message.trim().isNotEmpty
                ? openResult.message.trim()
                : 'No se pudo abrir el reporte PDF descargado.';
        _showSnack(detail);
      }
    } on ApiException catch (e) {
      if (!_isSnapshotCurrent(snap)) return;
      if (_pdfRequestSeq == seq) _showSnack(e.message);
    } catch (_) {
      if (!_isSnapshotCurrent(snap)) return;
      if (_pdfRequestSeq == seq) {
        _showSnack(
          'No se pudo descargar o abrir el reporte PDF en este momento.',
        );
      }
    } finally {
      if (mounted && _pdfRequestSeq == seq && _downloadingPdf) {
        setState(() => _downloadingPdf = false);
      }
    }
  }

  Future<void> _openEvidence(
    int evaluationId,
    EvaluationEvidence evidence,
  ) async {
    final snap = _captureSnapshot(evaluationId);

    if (evidence.type == EvidenceType.url && evidence.content != null) {
      final uri = Uri.tryParse(evidence.content!.trim());
      if (uri == null ||
          !uri.isAbsolute ||
          uri.scheme.toLowerCase() != 'https' ||
          uri.host.trim().isEmpty) {
        _showSnack(
          'El enlace de evidencia no utiliza un esquema HTTPS válido.',
        );
        return;
      }
      if (!_isSnapshotCurrent(snap)) return;
      try {
        final launched = await _launchExternalHttps(uri);
        if (!_isSnapshotCurrent(snap)) return;
        if (!launched) {
          _showSnack('No se pudo abrir el enlace externo de evidencia.');
        }
      } catch (_) {
        if (!_isSnapshotCurrent(snap)) return;
        _showSnack('No se pudo abrir el enlace externo de evidencia.');
      }
      return;
    }

    if (evidence.type == EvidenceType.file) {
      if (_downloadingEvidenceId != null) return;
      final seq = ++_evidenceRequestSeq;
      setState(() => _downloadingEvidenceId = evidence.id);
      try {
        final file = await ref
            .read(analysisRepositoryProvider)
            .evidenceRepository
            .downloadEvidenceToTemp(
              evaluationId: evaluationId,
              evidence: evidence,
            );
        if (!_isSnapshotCurrent(snap)) return;

        final openResult = await _openLocalFile(file.path);
        if (!_isSnapshotCurrent(snap)) return;
        if (openResult.type != ResultType.done) {
          final detail =
              openResult.message.trim().isNotEmpty
                  ? openResult.message.trim()
                  : 'No se pudo abrir el archivo de evidencia.';
          _showSnack(detail);
        }
      } on ApiException catch (e) {
        if (!_isSnapshotCurrent(snap)) return;
        if (_evidenceRequestSeq == seq) _showSnack(e.message);
      } catch (_) {
        if (!_isSnapshotCurrent(snap)) return;
        if (_evidenceRequestSeq == seq) {
          _showSnack('No se pudo abrir el archivo de evidencia.');
        }
      } finally {
        if (mounted &&
            _evidenceRequestSeq == seq &&
            _downloadingEvidenceId == evidence.id) {
          setState(() => _downloadingEvidenceId = null);
        }
      }
    }
  }

  Future<void> _generateAiExplanation(int evaluationId) async {
    if (_loadingAiExplanation) return;
    final snap = _captureSnapshot(evaluationId);
    final seq = ++_aiRequestSeq;

    setState(() {
      _loadingAiExplanation = true;
      _aiExplanationError = null;
    });
    try {
      final result = await ref
          .read(analysisRepositoryProvider)
          .generateAiExplanation(evaluationId);
      if (!_isSnapshotCurrent(snap)) return;
      if (_aiRequestSeq == seq) {
        setState(() {
          _loadingAiExplanation = false;
          _aiExplanation = result;
        });
      }
    } on ApiException catch (e) {
      if (!_isSnapshotCurrent(snap)) return;
      if (_aiRequestSeq == seq) {
        setState(() {
          _loadingAiExplanation = false;
          _aiExplanationError = e.message;
        });
      }
    } catch (_) {
      if (!_isSnapshotCurrent(snap)) return;
      if (_aiRequestSeq == seq) {
        setState(() {
          _loadingAiExplanation = false;
          _aiExplanationError =
              'El análisis ejecutivo por IA no está disponible en este momento.';
        });
      }
    } finally {
      if (mounted && _aiRequestSeq == seq && _loadingAiExplanation) {
        setState(() => _loadingAiExplanation = false);
      }
    }
  }

  void _selectEvaluation(int? evalId) {
    setState(() {
      _selectedEvaluationId = evalId;
      _lastEffectiveEvaluationId = evalId;
      _invalidateOperationContext();
    });
    _tabController.animateTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final companyState = ref.watch(companyContextProvider);
    final companyId = companyState.selectedCompanyId;

    final latestResultAsync =
        companyId != null
            ? ref.watch(latestAnalysisResultProvider)
            : const AsyncData<EvaluationResult?>(null);
    final resultAsync =
        _selectedEvaluationId != null
            ? ref.watch(evaluationResultByIdProvider(_selectedEvaluationId!))
            : latestResultAsync;
    final effectiveId = resultAsync.valueOrNull?.evaluationId;
    if (_selectedEvaluationId == null && effectiveId != null) {
      _lastEffectiveEvaluationId ??= effectiveId;
    }
    final historyAsync =
        companyId != null
            ? ref.watch(historicalDashboardProvider)
            : const AsyncData(<HistoryEvaluationItem>[]);

    final historyItems = historyAsync.valueOrNull;
    final validHistoryIds =
        historyItems?.map((e) => e.evaluationId).toSet() ?? const <int>{};
    final effectiveCompareInitialId =
        historyItems == null
            ? _compareInitialId
            : (validHistoryIds.contains(_compareInitialId)
                ? _compareInitialId
                : null);
    final effectiveCompareFinalId =
        historyItems == null
            ? _compareFinalId
            : (validHistoryIds.contains(_compareFinalId)
                ? _compareFinalId
                : null);

    return PopScope(
      canPop: !(_tabController.index == 1 && _showComparisonView),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tabController.index == 1 && _showComparisonView) {
          setState(() => _showComparisonView = false);
        }
      },
      child: Scaffold(
        appBar: const AsgAppBar(),
        body: AsgPageCanvas(
          child: SafeArea(
            child:
                companyId == null
                    ? const Padding(
                      padding: EdgeInsets.all(AsgSpacing.lg),
                      child: AsgUiState(
                        type: AsgUiStateType.empty,
                        title: 'Selecciona una empresa',
                        message:
                            'Elige una empresa para consultar su análisis ASG.',
                      ),
                    )
                    : Column(
                      children: [
                        Material(
                          color: AsgColors.surfaceDefault,
                          child: TabBar(
                            controller: _tabController,
                            isScrollable: true,
                            tabAlignment: TabAlignment.start,
                            labelColor: AsgColors.brandPrimary,
                            unselectedLabelColor: AsgColors.textMuted,
                            indicatorColor: AsgColors.brandPrimary,
                            tabs: const [
                              Tab(text: 'Resultados'),
                              Tab(text: 'Evolución'),
                              Tab(text: 'Benchmarking'),
                            ],
                          ),
                        ),
                        Expanded(
                          child: TabBarView(
                            controller: _tabController,
                            children: [
                              _ResultsTab(
                                companyName:
                                    companyState
                                        .selectedMembership
                                        ?.companyName,
                                resultAsync: resultAsync,
                                historyItems:
                                    historyAsync.valueOrNull ?? const [],
                                selectedEvaluationId: _selectedEvaluationId,
                                onSelectEvaluation: _selectEvaluation,
                                downloadingPdf: _downloadingPdf,
                                downloadingEvidenceId: _downloadingEvidenceId,
                                loadingAiExplanation: _loadingAiExplanation,
                                aiExplanation: _aiExplanation,
                                aiExplanationError: _aiExplanationError,
                                onRetry: () {
                                  if (_selectedEvaluationId != null) {
                                    ref.invalidate(
                                      evaluationResultByIdProvider(
                                        _selectedEvaluationId!,
                                      ),
                                    );
                                  } else {
                                    ref.invalidate(
                                      latestAnalysisResultProvider,
                                    );
                                  }
                                },
                                onDownloadPdf: _downloadPdf,
                                onOpenEvidence: _openEvidence,
                                onGenerateAiExplanation: _generateAiExplanation,
                              ),
                              _showComparisonView
                                  ? _CompareTab(
                                    companyName:
                                        companyState
                                            .selectedMembership
                                            ?.companyName,
                                    historyAsync: historyAsync,
                                    initialEvalId: _submittedCompareInitialId,
                                    finalEvalId: _submittedCompareFinalId,
                                    latestAmbits:
                                        latestResultAsync.valueOrNull?.ambits ??
                                        const <ResultAmbit>[],
                                    onBackToHistory:
                                        () => setState(
                                          () => _showComparisonView = false,
                                        ),
                                  )
                                  : _HistoryTab(
                                    companyName:
                                        companyState
                                            .selectedMembership
                                            ?.companyName,
                                    latestAmbits:
                                        latestResultAsync.valueOrNull?.ambits ??
                                        const <ResultAmbit>[],
                                    selectedInitialId:
                                        effectiveCompareInitialId,
                                    selectedFinalId: effectiveCompareFinalId,
                                    onSelectInitial:
                                        (id) => setState(
                                          () => _compareInitialId = id,
                                        ),
                                    onSelectFinal:
                                        (id) => setState(
                                          () => _compareFinalId = id,
                                        ),
                                    onOpenComparison: () {
                                      if (effectiveCompareInitialId == null ||
                                          effectiveCompareFinalId == null ||
                                          effectiveCompareInitialId ==
                                              effectiveCompareFinalId) {
                                        return;
                                      }
                                      setState(() {
                                        _submittedCompareInitialId =
                                            effectiveCompareInitialId;
                                        _submittedCompareFinalId =
                                            effectiveCompareFinalId;
                                        _showComparisonView = true;
                                      });
                                    },
                                    onOpenEvaluation:
                                        (evalId) => _selectEvaluation(evalId),
                                  ),
                              _BenchmarkTab(
                                companyName:
                                    companyState
                                        .selectedMembership
                                        ?.companyName,
                                latestResultAsync: latestResultAsync,
                                historyAsync: historyAsync,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
          ),
        ),
      ),
    );
  }
}

class _ResultsTab extends ConsumerWidget {
  const _ResultsTab({
    required this.companyName,
    required this.resultAsync,
    required this.historyItems,
    required this.selectedEvaluationId,
    required this.onSelectEvaluation,
    required this.downloadingPdf,
    required this.downloadingEvidenceId,
    required this.loadingAiExplanation,
    required this.aiExplanation,
    required this.aiExplanationError,
    required this.onRetry,
    required this.onDownloadPdf,
    required this.onOpenEvidence,
    required this.onGenerateAiExplanation,
  });

  final String? companyName;
  final AsyncValue<EvaluationResult?> resultAsync;
  final List<HistoryEvaluationItem> historyItems;
  final int? selectedEvaluationId;
  final ValueChanged<int?> onSelectEvaluation;
  final bool downloadingPdf;
  final int? downloadingEvidenceId;
  final bool loadingAiExplanation;
  final AiExplanationResult? aiExplanation;
  final String? aiExplanationError;
  final VoidCallback onRetry;
  final ValueChanged<int> onDownloadPdf;
  final void Function(int evaluationId, EvaluationEvidence evidence)
  onOpenEvidence;
  final ValueChanged<int> onGenerateAiExplanation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trimmedCompany = companyName?.trim();
    final historyNewestFirst = historyItems.reversed.toList();
    final latestEvaluationId =
        historyNewestFirst.isNotEmpty
            ? historyNewestFirst.first.evaluationId
            : null;
    final loadedResult = resultAsync.valueOrNull;
    final isHistoricalEvaluation =
        loadedResult != null &&
        ((selectedEvaluationId != null &&
                latestEvaluationId != null &&
                selectedEvaluationId != latestEvaluationId) ||
            (latestEvaluationId != null &&
                loadedResult.evaluationId != latestEvaluationId));

    final eyebrowText =
        loadedResult == null
            ? 'RESULTADOS ASG'
            : isHistoricalEvaluation
            ? 'EVALUACIÓN HISTÓRICA ASG'
            : 'ÚLTIMA EVALUACIÓN ASG';

    final header = AsgPageHeader(
      eyebrow: eyebrowText,
      eyebrowIcon: Icons.analytics_outlined,
      title: 'Resultados de tu evaluación ASG',
      subtitle:
          'Conoce el desempeño de tu empresa y descubre oportunidades para seguir mejorando.',
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth =
            constraints.hasBoundedWidth
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final ambitCount = resultAsync.maybeWhen(
          data: (data) => data?.ambits.length ?? 3,
          orElse: () => 3,
        );
        final layout = resolveDashboardLayoutConfig(
          availableWidth: availableWidth,
          textScale: textScale,
          ambitCount: ambitCount,
        );
        final listPadding = EdgeInsets.symmetric(
          horizontal: layout.horizontalPadding,
          vertical: AsgSpacing.xl,
        );

        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(latestAnalysisResultProvider);
            if (selectedEvaluationId != null) {
              ref.invalidate(
                evaluationResultByIdProvider(selectedEvaluationId!),
              );
            }
          },
          child: resultAsync.when(
            loading:
                () => ListView(
                  padding: listPadding,
                  children: [
                    header,
                    SizedBox(height: layout.gap),
                    const AsgSkeletonList(itemCount: 4),
                  ],
                ),
            error:
                (err, _) => ListView(
                  padding: listPadding,
                  children: [
                    header,
                    SizedBox(height: layout.gap),
                    AsgUiState(
                      type: AsgUiStateType.error,
                      title: 'No se pudieron cargar los resultados',
                      message: err.toString(),
                      actionLabel: 'Reintentar',
                      onAction: onRetry,
                    ),
                  ],
                ),
            data: (result) {
              if (result == null) {
                return ListView(
                  padding: listPadding,
                  children: [
                    header,
                    SizedBox(height: layout.gap),
                    const AsgUiState(
                      type: AsgUiStateType.empty,
                      title: 'Sin evaluaciones completadas',
                      message:
                          'Completa un autodiagnóstico ASG para consultar resultados, gráficas, explicación IA y reporte PDF.',
                    ),
                  ],
                );
              }

              final evidencesAsync = ref.watch(
                evaluationEvidencesReadOnlyProvider(result.evaluationId),
              );
              final highlights = computeAmbitHighlights(result.ambits);
              final officialMaturity = resolveOfficialMaturity(
                result.globalMaturityLevel,
                result.globalMaturityColor,
              );
              final heroResult = EvaluationResult(
                evaluationId: result.evaluationId,
                methodologyId: result.methodologyId,
                methodologyVersion: result.methodologyVersion,
                date: result.date,
                globalScore: result.globalScore,
                globalMaturityLevel: officialMaturity.label,
                globalMaturityColor: officialMaturity.colorHex,
                ambits: result.ambits,
              );

              final resolvedCompanyName =
                  (trimmedCompany != null && trimmedCompany.isNotEmpty)
                      ? trimmedCompany
                      : 'Empresa activa';

              return ListView(
                padding: listPadding,
                children: [
                  header,
                  SizedBox(height: layout.gap),
                  if (selectedEvaluationId != null) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AsgColors.brandPrimary,
                          side: const BorderSide(
                            color: AsgColors.borderBlueSubtle,
                          ),
                          backgroundColor: AsgColors.surfaceTintBlue,
                          minimumSize: const Size(
                            0,
                            AsgInteraction.minTouchTarget,
                          ),
                        ),
                        onPressed: () => onSelectEvaluation(null),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Volver a la última evaluación'),
                      ),
                    ),
                    SizedBox(height: layout.gap),
                  ],
                  AsgCompanyContextCard(
                    companyName: resolvedCompanyName,
                    companyLabel: 'Empresa evaluada',
                    evaluatedPeriod: formatEvaluationPeriod(result.date),
                    periodCaption:
                        isHistoricalEvaluation
                            ? 'Evaluación histórica seleccionada'
                            : 'Última evaluación empresarial',
                    trailingAction: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AsgColors.brandPrimary,
                        foregroundColor: AsgColors.textInverse,
                        iconColor: AsgColors.textInverse,
                        minimumSize: const Size(
                          0,
                          AsgInteraction.minTouchTarget,
                        ),
                      ),
                      onPressed:
                          downloadingPdf
                              ? null
                              : () => onDownloadPdf(result.evaluationId),
                      icon:
                          downloadingPdf
                              ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AsgColors.textInverse,
                                ),
                              )
                              : const Icon(
                                Icons.picture_as_pdf_outlined,
                                size: 18,
                              ),
                      label: Text(
                        downloadingPdf
                            ? 'Descargando reporte...'
                            : 'Descargar reporte ASG',
                      ),
                    ),
                  ),
                  SizedBox(height: layout.gap),
                  const AsgSectionHeader(
                    title: 'Desempeño ASG',
                    subtitle:
                        'Puntuaciones y niveles de madurez de tu organización.',
                  ),
                  const SizedBox(height: AsgSpacing.md),
                  _ResultsKpiSection(
                    result: heroResult,
                    ambits: result.ambits,
                    mode: layout.kpiMode,
                    gap: layout.gap,
                    onTapAmbit:
                        (ambit) => _showAmbitDetailSheet(context, ambit),
                  ),
                  if (!officialMaturity.isOfficial) ...[
                    const SizedBox(height: AsgSpacing.xs),
                    const Text(
                      'Madurez oficial del servidor no disponible para esta evaluación.',
                      style: TextStyle(
                        color: AsgColors.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  SizedBox(height: layout.gap),
                  const AsgSectionHeader(
                    title: 'Análisis de desempeño',
                    subtitle:
                        'Compara las puntuaciones y el equilibrio entre los ámbitos ASG.',
                  ),
                  const SizedBox(height: AsgSpacing.md),
                  AnalysisAmbitCharts(ambits: result.ambits),
                  if (!highlights.isEmpty) ...[
                    SizedBox(height: layout.gap),
                    _PerformanceSummaryCard(highlights: highlights),
                  ],
                  SizedBox(height: layout.gap),
                  _AiExplanationCard(
                    loading: loadingAiExplanation,
                    result: aiExplanation,
                    errorMessage: aiExplanationError,
                    onGenerate:
                        () => onGenerateAiExplanation(result.evaluationId),
                  ),
                  SizedBox(height: layout.gap),
                  _EvidencesReadOnlyCard(
                    ambits: result.ambits,
                    evidencesAsync: evidencesAsync,
                    evaluationId: result.evaluationId,
                    downloadingEvidenceId: downloadingEvidenceId,
                    onOpenEvidence: onOpenEvidence,
                  ),
                  SizedBox(height: layout.gap),
                  _NextStepsCard(
                    onOpenRecommendations:
                        () => GoRouter.maybeOf(
                          context,
                        )?.go('/improvement?tab=recommendations'),
                    onOpenPlan:
                        () => GoRouter.maybeOf(context)?.go(
                          '/improvement?tab=plan&evaluationId=${result.evaluationId}',
                        ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

Map<int, String> _buildIndicatorContextMap(List<ResultAmbit> ambits) {
  final map = <int, String>{};
  for (final ambit in ambits) {
    for (final comp in ambit.components) {
      for (final ind in comp.indicators) {
        final label =
            (ind.title?.trim().isNotEmpty ?? false)
                ? ind.title!.trim()
                : (ind.question?.trim().isNotEmpty ?? false)
                ? ind.question!.trim()
                : 'Indicador #${ind.indicatorId}';
        map[ind.indicatorId] = '${ambit.letter} · $label';
      }
    }
    for (final ind in ambit.unassignedIndicators) {
      final label =
          (ind.title?.trim().isNotEmpty ?? false)
              ? ind.title!.trim()
              : (ind.question?.trim().isNotEmpty ?? false)
              ? ind.question!.trim()
              : 'Indicador #${ind.indicatorId}';
      map[ind.indicatorId] = '${ambit.letter} · $label';
    }
  }
  return map;
}

class _EvidencesReadOnlyCard extends StatelessWidget {
  const _EvidencesReadOnlyCard({
    required this.ambits,
    required this.evidencesAsync,
    required this.evaluationId,
    required this.downloadingEvidenceId,
    required this.onOpenEvidence,
  });

  final List<ResultAmbit> ambits;
  final AsyncValue<List<EvaluationEvidence>> evidencesAsync;
  final int evaluationId;
  final int? downloadingEvidenceId;
  final void Function(int evaluationId, EvaluationEvidence evidence)
  onOpenEvidence;

  @override
  Widget build(BuildContext context) {
    final indicatorContextById = _buildIndicatorContextMap(ambits);
    final evidenceCount = evidencesAsync.valueOrNull?.length;
    final evidenceSubtitle =
        evidenceCount == null
            ? 'Documentos, enlaces y comentarios asociados a la evaluación.'
            : evidenceCount == 1
            ? '1 evidencia asociada a la evaluación.'
            : '$evidenceCount evidencias asociadas a la evaluación.';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AsgSectionHeader(
              title: 'Evidencias registradas',
              subtitle: evidenceSubtitle,
            ),
            const SizedBox(height: AsgSpacing.sm),
            evidencesAsync.when(
              loading: () => const LinearProgressIndicator(),
              error:
                  (err, _) => Text(
                    err.toString(),
                    style: const TextStyle(color: AsgColors.error),
                  ),
              data: (evidences) {
                if (evidences.isEmpty) {
                  return const Text(
                    'No se adjuntaron evidencias en esta evaluación.',
                    style: TextStyle(color: AsgColors.textMuted),
                  );
                }

                final groupedByIndicator = <int, List<EvaluationEvidence>>{};
                final unassociated = <EvaluationEvidence>[];
                for (final ev in evidences) {
                  if (indicatorContextById.containsKey(ev.indicatorId)) {
                    groupedByIndicator
                        .putIfAbsent(
                          ev.indicatorId,
                          () => <EvaluationEvidence>[],
                        )
                        .add(ev);
                  } else {
                    unassociated.add(ev);
                  }
                }

                Widget buildEvidenceRow(EvaluationEvidence ev) {
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(switch (ev.type) {
                      EvidenceType.comment => Icons.comment_outlined,
                      EvidenceType.url => Icons.link_rounded,
                      EvidenceType.file => Icons.description_outlined,
                    }, color: AsgColors.brandPrimary),
                    title: Text(
                      ev.displayTitle,
                      softWrap: true,
                      style: const TextStyle(fontSize: 14),
                    ),
                    subtitle: Text(ev.type.label),
                    trailing:
                        ev.type == EvidenceType.comment
                            ? null
                            : IconButton(
                              tooltip: 'Abrir',
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              onPressed:
                                  downloadingEvidenceId == ev.id
                                      ? null
                                      : () => onOpenEvidence(evaluationId, ev),
                              icon:
                                  downloadingEvidenceId == ev.id
                                      ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                      : const Icon(Icons.open_in_new_rounded),
                            ),
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final entry in groupedByIndicator.entries) ...[
                      Padding(
                        padding: const EdgeInsets.only(
                          top: AsgSpacing.xs,
                          bottom: 2,
                        ),
                        child: Text(
                          indicatorContextById[entry.key]!,
                          style: const TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      ...entry.value.map(buildEvidenceRow),
                    ],
                    if (unassociated.isNotEmpty) ...[
                      const Padding(
                        padding: EdgeInsets.only(top: AsgSpacing.xs, bottom: 2),
                        child: Text(
                          'Evidencias sin indicador identificable',
                          style: TextStyle(
                            color: AsgColors.textSecondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      ...unassociated.map(buildEvidenceRow),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultsKpiSection extends StatelessWidget {
  const _ResultsKpiSection({
    required this.result,
    required this.ambits,
    required this.mode,
    required this.gap,
    required this.onTapAmbit,
  });

  final EvaluationResult result;
  final List<ResultAmbit> ambits;
  final DashboardKpiLayoutMode mode;
  final double gap;
  final ValueChanged<ResultAmbit> onTapAmbit;

  @override
  Widget build(BuildContext context) {
    if (mode == DashboardKpiLayoutMode.fourCardRow && ambits.length == 3) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final availableCardsWidth = math.max(
            0.0,
            constraints.maxWidth - (gap * 3),
          );
          final heroOuterWidth =
              availableCardsWidth *
              (kDashboardHeroFlex / kDashboardFourCardTotalFlex);
          final heroInnerWidth = math.max(
            0.0,
            heroOuterWidth - (AsgSpacing.lg * 2),
          );
          final sizedHero = AsgGlobalHeroCard(
            result: result,
            title: 'Nivel ASG global',
            variant: AsgGlobalHeroVariant.dashboard,
            maxWidthHint: heroInnerWidth,
          );
          return IntrinsicHeight(
            key: const ValueKey('results_kpi_four_row'),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: kDashboardHeroFlex, child: sizedHero),
                for (final ambit in ambits) ...[
                  SizedBox(width: gap),
                  Expanded(
                    flex: kDashboardAmbitFlex,
                    child: AsgAmbitMetricCard(
                      ambit: ambit,
                      expandVerticalDistribution: true,
                      onTap: () => onTapAmbit(ambit),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      );
    }

    final heroCard = AsgGlobalHeroCard(
      result: result,
      title: 'Nivel ASG global',
      variant: AsgGlobalHeroVariant.dashboard,
    );

    if (mode == DashboardKpiLayoutMode.heroAboveThreeAmbitsRow &&
        ambits.length == 3) {
      return Column(
        key: const ValueKey('results_kpi_hero_above_three'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heroCard,
          SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < ambits.length; i++) ...[
                  if (i > 0) SizedBox(width: gap),
                  Expanded(
                    child: AsgAmbitMetricCard(
                      ambit: ambits[i],
                      onTap: () => onTapAmbit(ambits[i]),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      key: const ValueKey('results_kpi_stacked'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heroCard,
        for (final ambit in ambits) ...[
          SizedBox(height: gap),
          AsgAmbitMetricCard(ambit: ambit, onTap: () => onTapAmbit(ambit)),
        ],
      ],
    );
  }
}

class _PerformanceSummaryCard extends StatelessWidget {
  const _PerformanceSummaryCard({required this.highlights});

  final AmbitHighlights highlights;

  @override
  Widget build(BuildContext context) {
    Widget buildMetricTile({
      required String label,
      required String value,
      required IconData icon,
      required Color color,
      required Color backgroundColor,
    }) {
      return Container(
        padding: const EdgeInsets.all(AsgSpacing.md),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(AsgRadii.sm),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AsgIconTile(
              icon: icon,
              color: color,
              backgroundColor: AsgColors.surfaceDefault,
              surfaceColor: backgroundColor,
              containerSize: 40,
              iconSize: 20,
            ),
            const SizedBox(width: AsgSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: color,
                      fontSize: AsgTypography.metadataSize,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    softWrap: true,
                    style: const TextStyle(
                      color: AsgColors.textPrimary,
                      fontSize: AsgTypography.bodyPrimarySize,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const AsgSectionHeader(title: 'Resumen de desempeño'),
            const SizedBox(height: AsgSpacing.md),
            if (highlights.singleValidAmbit != null)
              buildMetricTile(
                label: 'Único ámbito con puntuación',
                value:
                    '${highlights.singleValidAmbit!.ambitName} (${_formatCompactScore(highlights.singleValidAmbit!.score)})',
                icon: Icons.info_outline_rounded,
                color: AsgColors.brandPrimary,
                backgroundColor: AsgColors.surfaceBlue,
              )
            else if (highlights.allTiedScore != null)
              buildMetricTile(
                label:
                    highlights.isPartialProfile
                        ? 'Empate entre ámbitos evaluados'
                        : 'Desempeño equilibrado',
                value:
                    highlights.isPartialProfile
                        ? 'Ámbitos con puntuación (${_formatCompactScore(highlights.allTiedScore)})'
                        : 'Todos los ámbitos evaluados (${_formatCompactScore(highlights.allTiedScore)})',
                icon: Icons.balance_rounded,
                color: AsgColors.brandPrimary,
                backgroundColor: AsgColors.surfaceBlue,
              )
            else if (highlights.highest.isNotEmpty &&
                highlights.lowest.isNotEmpty)
              LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                  final sideBySide =
                      constraints.maxWidth >= 540 && textScale <= 1.5;
                  final highestTile = buildMetricTile(
                    label: 'Mayor puntuación',
                    value:
                        '${highlights.highest.map((a) => a.ambitName).join(', ')} (${_formatCompactScore(highlights.highest.first.score)})',
                    icon: Icons.trending_up_rounded,
                    color: AsgColors.actionSuccess,
                    backgroundColor: AsgColors.successSurface,
                  );
                  final lowestTile = buildMetricTile(
                    label: 'Menor puntuación',
                    value:
                        '${highlights.lowest.map((a) => a.ambitName).join(', ')} (${_formatCompactScore(highlights.lowest.first.score)})',
                    icon: Icons.flag_outlined,
                    color: AsgColors.warning,
                    backgroundColor: AsgColors.warningSurface,
                  );
                  if (sideBySide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: highestTile),
                        const SizedBox(width: AsgSpacing.md),
                        Expanded(child: lowestTile),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      highestTile,
                      const SizedBox(height: AsgSpacing.md),
                      lowestTile,
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _AiExplanationCard extends StatelessWidget {
  const _AiExplanationCard({
    required this.loading,
    required this.result,
    required this.errorMessage,
    required this.onGenerate,
  });

  final bool loading;
  final AiExplanationResult? result;
  final String? errorMessage;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AsgColors.surfaceDefault, AsgColors.surfaceTintBlue],
        ),
        borderRadius: BorderRadius.circular(AsgRadii.card),
        border: Border.all(color: AsgColors.borderBlueSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AsgIconTile(
                  icon: Icons.auto_awesome_rounded,
                  color: AsgColors.brandPrimary,
                  backgroundColor: AsgColors.surfaceBlue,
                  surfaceColor: AsgColors.surfaceTintBlue,
                  containerSize: 44,
                  iconSize: 22,
                ),
                const SizedBox(width: AsgSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AsgSpacing.sm,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AsgColors.surfaceBlue,
                          borderRadius: BorderRadius.circular(AsgRadii.sm),
                          border: Border.all(color: AsgColors.borderBlueSubtle),
                        ),
                        child: const Text(
                          'INTELIGENCIA ARTIFICIAL',
                          style: TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: AsgTypography.metadataSize,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: AsgSpacing.sm),
                      const Text(
                        'Comprende lo que hay detrás de tus resultados',
                        style: AsgTypography.section,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AsgSpacing.sm),
            if (result != null) ...[
              Text(
                result!.explanation,
                style: const TextStyle(
                  color: AsgColors.textPrimary,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: AsgSpacing.sm),
              const Text(
                'El contenido generado por inteligencia artificial puede contener imprecisiones y no modifica las puntuaciones oficiales de MetricASG.',
                style: TextStyle(color: AsgColors.textMuted, fontSize: 11.5),
              ),
            ] else ...[
              const Text(
                'Un análisis personalizado para entender el desempeño ASG de tu empresa y orientar tus próximos pasos.',
                style: AsgTypography.bodySecondary,
              ),
              if (errorMessage != null) ...[
                const SizedBox(height: AsgSpacing.sm),
                Text(
                  errorMessage!,
                  style: const TextStyle(
                    color: AsgColors.error,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: AsgSpacing.md),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AsgColors.brandPrimary,
                    foregroundColor: AsgColors.textInverse,
                    iconColor: AsgColors.textInverse,
                    minimumSize: const Size(0, AsgInteraction.minTouchTarget),
                  ),
                  onPressed: loading ? null : onGenerate,
                  icon:
                      loading
                          ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AsgColors.textInverse,
                            ),
                          )
                          : const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: Text(
                    loading
                        ? 'Generando interpretación...'
                        : 'Generar interpretación',
                  ),
                ),
              ),
              const SizedBox(height: AsgSpacing.sm),
              const Text(
                'El contenido generado por inteligencia artificial puede contener imprecisiones y no modifica las puntuaciones oficiales de MetricASG.',
                style: TextStyle(color: AsgColors.textMuted, fontSize: 11.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NextStepsCard extends StatelessWidget {
  const _NextStepsCard({
    required this.onOpenRecommendations,
    required this.onOpenPlan,
  });

  final VoidCallback onOpenRecommendations;
  final VoidCallback onOpenPlan;

  @override
  Widget build(BuildContext context) {
    Widget buildActionCard({
      required IconData icon,
      required Color iconColor,
      required Color iconBg,
      required String title,
      required String description,
      required String buttonLabel,
      required bool primaryStyle,
      required VoidCallback onPressed,
    }) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(AsgSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            mainAxisSize: MainAxisSize.min,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AsgIconTile(
                    icon: icon,
                    color: iconColor,
                    backgroundColor: iconBg,
                    containerSize: 44,
                    iconSize: 22,
                  ),
                  const SizedBox(height: AsgSpacing.md),
                  Text(title, style: AsgTypography.section),
                  const SizedBox(height: AsgSpacing.xs),
                  Text(description, style: AsgTypography.bodySecondary),
                ],
              ),
              const SizedBox(height: AsgSpacing.md),
              if (primaryStyle)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AsgColors.brandPrimary,
                    foregroundColor: AsgColors.textInverse,
                    iconColor: AsgColors.textInverse,
                    minimumSize: const Size(0, AsgInteraction.minTouchTarget),
                  ),
                  onPressed: onPressed,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: Text(buttonLabel),
                )
              else
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AsgColors.brandPrimary,
                    side: const BorderSide(color: AsgColors.brandPrimary),
                    minimumSize: const Size(0, AsgInteraction.minTouchTarget),
                  ),
                  onPressed: onPressed,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: Text(buttonLabel),
                ),
            ],
          ),
        ),
      );
    }

    final recommendationsCard = buildActionCard(
      icon: Icons.lightbulb_outline_rounded,
      iconColor: AsgColors.brandPrimary,
      iconBg: AsgColors.surfaceBlue,
      title: 'Recomendaciones ASG',
      description:
          'Consulta las oportunidades de mejora identificadas en tu evaluación y descubre cómo fortalecer el desempeño de tu empresa.',
      buttonLabel: 'Ver recomendaciones',
      primaryStyle: false,
      onPressed: onOpenRecommendations,
    );

    final improvementCard = buildActionCard(
      icon: Icons.track_changes_rounded,
      iconColor: AsgColors.actionSuccess,
      iconBg: AsgColors.successSurface,
      title: 'Plan de mejora',
      description:
          'Registra acciones para atender las áreas de oportunidad identificadas en esta evaluación y consulta su avance.',
      buttonLabel: 'Ver plan de mejora',
      primaryStyle: true,
      onPressed: onOpenPlan,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AsgSectionHeader(
          title: '¿Qué sigue?',
          subtitle:
              'Transforma los resultados de tu evaluación en acciones concretas de mejora.',
        ),
        const SizedBox(height: AsgSpacing.md),
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(1.0);
            final sideBySide = constraints.maxWidth >= 580 && textScale <= 1.5;
            if (sideBySide) {
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: recommendationsCard),
                    const SizedBox(width: AsgSpacing.md),
                    Expanded(child: improvementCard),
                  ],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                recommendationsCard,
                const SizedBox(height: AsgSpacing.md),
                improvementCard,
              ],
            );
          },
        ),
      ],
    );
  }
}

Future<void> _showAmbitDetailSheet(BuildContext context, ResultAmbit ambit) {
  final ambitColor = parseAsgColor(ambit.color);
  final ambitIcon = resolveAsgAmbitIcon(
    letter: ambit.letter,
    name: ambit.ambitName,
  );
  final maturity = resolveOfficialMaturity(
    ambit.maturityLevel,
    ambit.maturityColor,
  );

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AsgColors.surfaceDefault,
    builder:
        (sheetContext) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          builder:
              (context, scrollController) => ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(
                  AsgSpacing.lg,
                  0,
                  AsgSpacing.lg,
                  AsgSpacing.xl,
                ),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      AsgIconTile(
                        icon: ambitIcon,
                        color: ambitColor,
                        containerSize: 44,
                        iconSize: 22,
                      ),
                      const SizedBox(width: AsgSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(ambit.ambitName, style: AsgTypography.section),
                            const SizedBox(height: 2),
                            Text(
                              _formatCompactScore(ambit.score),
                              style: const TextStyle(
                                color: AsgColors.brandPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AsgSpacing.sm),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AsgMaturityBadge(
                      label:
                          maturity.isOfficial
                              ? maturity.label
                              : 'Madurez no disponible',
                      colorHex: maturity.colorHex,
                    ),
                  ),
                  if (ambit.feedback != null &&
                      ambit.feedback!.trim().isNotEmpty) ...[
                    const SizedBox(height: AsgSpacing.md),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AsgSpacing.md),
                      decoration: BoxDecoration(
                        color: AsgColors.surfaceBlue,
                        borderRadius: BorderRadius.circular(AsgRadii.sm),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Recomendación del ámbito',
                            style: TextStyle(
                              color: AsgColors.brandPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            ambit.feedback!,
                            style: const TextStyle(
                              color: AsgColors.textPrimary,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AsgSpacing.md),
                  ...ambit.components.map(
                    (comp) => Padding(
                      padding: const EdgeInsets.only(bottom: AsgSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  comp.name,
                                  style: const TextStyle(
                                    color: AsgColors.textPrimary,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AsgSpacing.sm),
                              Text(
                                _formatCompactScore(comp.score),
                                style: const TextStyle(
                                  color: AsgColors.brandPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          if (comp.indicators.isNotEmpty) ...[
                            const SizedBox(height: AsgSpacing.xs),
                            ...comp.indicators.map(
                              (ind) => _IndicatorDetailRow(indicator: ind),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (ambit.unassignedIndicators.isNotEmpty) ...[
                    const Text(
                      'Indicadores adicionales',
                      style: TextStyle(
                        color: AsgColors.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AsgSpacing.xs),
                    ...ambit.unassignedIndicators.map(
                      (ind) => _IndicatorDetailRow(indicator: ind),
                    ),
                  ],
                ],
              ),
        ),
  );
}

class _IndicatorDetailRow extends StatelessWidget {
  const _IndicatorDetailRow({required this.indicator});

  final ResultIndicator indicator;

  @override
  Widget build(BuildContext context) {
    final label =
        (indicator.title?.trim().isNotEmpty ?? false)
            ? indicator.title!.trim()
            : (indicator.question?.trim().isNotEmpty ?? false)
            ? indicator.question!.trim()
            : 'Indicador #${indicator.indicatorId}';
    return Padding(
      padding: const EdgeInsets.only(left: AsgSpacing.sm, bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AsgColors.textSecondary,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
                if (indicator.answerText != null &&
                    indicator.answerText!.trim().isNotEmpty)
                  Text(
                    indicator.answerText!.trim(),
                    style: const TextStyle(
                      color: AsgColors.textMuted,
                      fontSize: 11.5,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AsgSpacing.sm),
          Text(
            _formatCompactScore(indicator.score),
            style: const TextStyle(
              color: AsgColors.textPrimary,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

List<HistoryEvaluationItem> _sortHistoryNewestFirst(
  List<HistoryEvaluationItem> items,
) {
  final copy = List<HistoryEvaluationItem>.of(items);
  copy.sort((a, b) {
    final dateCmp = b.date.toUtc().millisecondsSinceEpoch.compareTo(
      a.date.toUtc().millisecondsSinceEpoch,
    );
    if (dateCmp != 0) return dateCmp;
    return b.evaluationId.compareTo(a.evaluationId);
  });
  return copy;
}

Set<int> _duplicateUtcDateTimestamps(List<HistoryEvaluationItem> items) {
  final counts = <int, int>{};
  for (final item in items) {
    final ms = item.date.toUtc().millisecondsSinceEpoch;
    counts[ms] = (counts[ms] ?? 0) + 1;
  }
  return counts.entries
      .where((entry) => entry.value > 1)
      .map((entry) => entry.key)
      .toSet();
}

({String letter, String colorHex}) _resolveHistoryAmbitMeta(
  HistoryAmbitScore ambit,
  List<ResultAmbit> latestAmbits,
) {
  for (final latest in latestAmbits) {
    if (latest.ambitId == ambit.ambitId) {
      return (letter: latest.letter, colorHex: latest.color);
    }
  }
  final lower = (ambit.ambitName ?? '').trim().toLowerCase();
  if (lower.contains('ambient')) {
    return (letter: 'E', colorHex: '#2E7D32');
  }
  if (lower.contains('social')) {
    return (letter: 'S', colorHex: '#0288D1');
  }
  if (lower.contains('gobern')) {
    return (letter: 'G', colorHex: '#6A1B9A');
  }
  return (letter: 'A', colorHex: '#00245D');
}

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab({
    required this.companyName,
    required this.latestAmbits,
    required this.selectedInitialId,
    required this.selectedFinalId,
    required this.onSelectInitial,
    required this.onSelectFinal,
    required this.onOpenComparison,
    required this.onOpenEvaluation,
  });

  final String? companyName;
  final List<ResultAmbit> latestAmbits;
  final int? selectedInitialId;
  final int? selectedFinalId;
  final ValueChanged<int?> onSelectInitial;
  final ValueChanged<int?> onSelectFinal;
  final VoidCallback onOpenComparison;
  final ValueChanged<int> onOpenEvaluation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(historicalDashboardProvider);
    const header = AsgPageHeader(
      eyebrow: 'Seguimiento histórico',
      eyebrowIcon: Icons.timeline_rounded,
      title: 'Evolución ASG',
      subtitle:
          'Consulta el desempeño de tu empresa a través del tiempo e identifica sus avances.',
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth =
            constraints.hasBoundedWidth
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final ambitCount = historyAsync.maybeWhen(
          data: (items) {
            if (items.isEmpty) return 3;
            final newest = _sortHistoryNewestFirst(items).first;
            return newest.ambits.isNotEmpty ? newest.ambits.length : 3;
          },
          orElse: () => 3,
        );
        final layout = resolveDashboardLayoutConfig(
          availableWidth: availableWidth,
          textScale: textScale,
          ambitCount: ambitCount,
        );
        final listPadding = EdgeInsets.symmetric(
          horizontal: layout.horizontalPadding,
          vertical: AsgSpacing.xl,
        );

        return historyAsync.when(
          loading:
              () => ListView(
                padding: listPadding,
                children: [
                  header,
                  SizedBox(height: layout.gap),
                  const AsgSkeletonList(itemCount: 3),
                ],
              ),
          error:
              (err, _) => ListView(
                padding: listPadding,
                children: [
                  header,
                  SizedBox(height: layout.gap),
                  AsgUiState(
                    type: AsgUiStateType.error,
                    title: 'Error al cargar historial',
                    message: err.toString(),
                    actionLabel: 'Reintentar',
                    onAction: () => ref.invalidate(historicalDashboardProvider),
                  ),
                ],
              ),
          data: (items) {
            if (items.isEmpty) {
              return ListView(
                padding: listPadding,
                children: [
                  header,
                  SizedBox(height: layout.gap),
                  const AsgUiState(
                    type: AsgUiStateType.empty,
                    title: 'Sin historial disponible',
                    message:
                        'Necesitas al menos una evaluación completada para consultar la evolución.',
                  ),
                ],
              );
            }

            final newestFirst = _sortHistoryNewestFirst(items);
            final chronological = newestFirst.reversed.toList(growable: false);
            final previousByEvalId = <int, HistoryEvaluationItem?>{};
            final lastByMethodology = <int, HistoryEvaluationItem>{};
            for (final entry in chronological) {
              final methId = entry.methodologyId;
              if (methId == null) {
                previousByEvalId[entry.evaluationId] = null;
                continue;
              }
              previousByEvalId[entry.evaluationId] = lastByMethodology[methId];
              lastByMethodology[methId] = entry;
            }

            final latestItem = newestFirst.first;
            final prevItem = previousByEvalId[latestItem.evaluationId];
            final itemVer = (latestItem.methodologyVersion ?? '').trim();
            final prevVer = (prevItem?.methodologyVersion ?? '').trim();
            final hasCompatibleMethodology =
                prevItem != null &&
                latestItem.methodologyId != null &&
                prevItem.methodologyId == latestItem.methodologyId &&
                (itemVer.isEmpty || prevVer.isEmpty || itemVer == prevVer);
            final itemAmbitIds =
                latestItem.ambits.map((a) => a.ambitId).toSet();
            final prevAmbitIds =
                prevItem?.ambits.map((a) => a.ambitId).toSet() ?? const <int>{};
            final hasMatchingAmbitSet =
                prevItem != null &&
                itemAmbitIds.length == prevAmbitIds.length &&
                itemAmbitIds.containsAll(prevAmbitIds);

            final hasValidOwnGlobal =
                latestItem.globalScore != null &&
                isValidAsgScore(latestItem.globalScore!);
            final hasValidPrevGlobal =
                prevItem != null &&
                prevItem.globalScore != null &&
                isValidAsgScore(prevItem.globalScore!);
            final globalDelta = latestItem.globalDelta;
            final hasValidGlobalDelta =
                hasCompatibleMethodology &&
                hasMatchingAmbitSet &&
                globalDelta != null &&
                globalDelta.isFinite &&
                hasValidOwnGlobal &&
                hasValidPrevGlobal;

            final mappedAmbits = <ResultAmbit>[];
            final ambitVariations = <Widget>[];
            for (final a in latestItem.ambits) {
              final meta = _resolveHistoryAmbitMeta(a, latestAmbits);
              final ambitName =
                  (a.ambitName != null && a.ambitName!.trim().isNotEmpty)
                      ? a.ambitName!.trim()
                      : 'Ámbito ${a.ambitId}';
              mappedAmbits.add(
                ResultAmbit(
                  ambitId: a.ambitId,
                  ambitName: ambitName,
                  score: a.score,
                  letter: meta.letter,
                  color: meta.colorHex,
                  maturityLevel: '',
                  maturityColor: '',
                ),
              );

              final prevAmbit =
                  prevItem?.ambits
                      .where((pa) => pa.ambitId == a.ambitId)
                      .firstOrNull;
              final ambitDelta = a.delta;
              final hasValidOwnAmbit =
                  a.score != null && isValidAsgScore(a.score!);
              final hasValidPrevAmbit =
                  hasCompatibleMethodology &&
                  hasMatchingAmbitSet &&
                  prevAmbit != null &&
                  prevAmbit.score != null &&
                  isValidAsgScore(prevAmbit.score!);
              final hasValidAmbitDelta =
                  ambitDelta != null &&
                  ambitDelta.isFinite &&
                  hasValidOwnAmbit &&
                  hasValidPrevAmbit;

              ambitVariations.add(
                _HistoryVariationBlock(
                  delta: ambitDelta,
                  hasValidDelta: hasValidAmbitDelta,
                  onDarkBackground: false,
                ),
              );
            }

            final heroResult = EvaluationResult(
              evaluationId: latestItem.evaluationId,
              methodologyId: latestItem.methodologyId ?? 0,
              methodologyVersion: latestItem.methodologyVersion,
              date: latestItem.date,
              globalScore: latestItem.globalScore,
              globalMaturityLevel: '',
              ambits: mappedAmbits,
            );

            final ambitChartCards = mappedAmbits
                .map((ambit) {
                  final ambitColor = parseAsgColor(ambit.color);
                  final ambitIcon = resolveAsgAmbitIcon(
                    letter: ambit.letter,
                    name: ambit.ambitName,
                  );
                  return HistoryEvolutionChartCard(
                    chronologicalItems: chronological,
                    scope: HistoryChartScope.singleAmbit,
                    targetAmbitId: ambit.ambitId,
                    title: ambit.ambitName,
                    subtitle: 'Evolución de puntuaciones.',
                    trailing: AsgIconTile(
                      icon: ambitIcon,
                      color: ambitColor,
                      containerSize: 44,
                      iconSize: 22,
                    ),
                    lineColor: ambitColor,
                    showDataTableToggle: true,
                  );
                })
                .toList(growable: false);

            final showThreeAmbitChartsRow =
                ambitChartCards.length == 3 &&
                layout.contentWidth >= 900 &&
                textScale <= 1.35;

            return ListView(
              padding: listPadding,
              children: [
                header,
                SizedBox(height: layout.gap),
                const AsgSectionHeader(
                  title: 'Desempeño ASG',
                  subtitle:
                      'Última evaluación y variación respecto a la anterior.',
                ),
                const SizedBox(height: AsgSpacing.md),
                _HistoryKpiSection(
                  result: heroResult,
                  ambits: mappedAmbits,
                  globalFooter: _HistoryVariationBlock(
                    delta: globalDelta,
                    hasValidDelta: hasValidGlobalDelta,
                    onDarkBackground: true,
                  ),
                  ambitFooters: ambitVariations,
                  mode: layout.kpiMode,
                  gap: layout.gap,
                ),
                SizedBox(height: layout.gap),
                const AsgSectionHeader(
                  title: 'Evolución histórica',
                  subtitle:
                      'Comportamiento de las puntuaciones en tus evaluaciones.',
                ),
                const SizedBox(height: AsgSpacing.md),
                HistoryEvolutionChartCard(
                  chronologicalItems: chronological,
                  scope: HistoryChartScope.globalOnly,
                  title: 'Evolución del nivel ASG',
                  subtitle: 'Histórico de puntuaciones globales.',
                  trailing: const AsgIconTile(
                    icon: Icons.show_chart_rounded,
                    color: AsgColors.brandPrimary,
                    backgroundColor: AsgColors.surfaceBlue,
                    containerSize: 44,
                    iconSize: 22,
                  ),
                  showDataTableToggle: true,
                  onOpenEvaluation: onOpenEvaluation,
                ),
                if (ambitChartCards.isNotEmpty) ...[
                  SizedBox(height: layout.gap),
                  const AsgSectionHeader(
                    title: 'Evolución por ámbito',
                    subtitle: 'Consulta el comportamiento de cada ámbito ASG.',
                  ),
                  const SizedBox(height: AsgSpacing.md),
                  if (showThreeAmbitChartsRow)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < ambitChartCards.length; i++) ...[
                          if (i > 0) SizedBox(width: layout.gap),
                          Expanded(child: ambitChartCards[i]),
                        ],
                      ],
                    )
                  else
                    for (var i = 0; i < ambitChartCards.length; i++) ...[
                      if (i > 0) SizedBox(height: layout.gap),
                      ambitChartCards[i],
                    ],
                ],
                SizedBox(height: layout.gap),
                const AsgSectionHeader(
                  title: 'Análisis comparativo',
                  subtitle:
                      'Explora los cambios entre dos evaluaciones específicas.',
                ),
                const SizedBox(height: AsgSpacing.md),
                _HistoryCompareLauncherCard(
                  orderedNewestFirst: newestFirst,
                  selectedInitialId: selectedInitialId,
                  selectedFinalId: selectedFinalId,
                  onSelectInitial: onSelectInitial,
                  onSelectFinal: onSelectFinal,
                  onOpenComparison: onOpenComparison,
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _HistoryCompareLauncherCard extends StatelessWidget {
  const _HistoryCompareLauncherCard({
    required this.orderedNewestFirst,
    required this.selectedInitialId,
    required this.selectedFinalId,
    required this.onSelectInitial,
    required this.onSelectFinal,
    required this.onOpenComparison,
  });

  final List<HistoryEvaluationItem> orderedNewestFirst;
  final int? selectedInitialId;
  final int? selectedFinalId;
  final ValueChanged<int?> onSelectInitial;
  final ValueChanged<int?> onSelectFinal;
  final VoidCallback onOpenComparison;

  @override
  Widget build(BuildContext context) {
    final duplicateDates = _duplicateUtcDateTimestamps(orderedNewestFirst);
    final hasEnoughEvaluations = orderedNewestFirst.length >= 2;
    final hasSameSelection =
        selectedInitialId != null &&
        selectedFinalId != null &&
        selectedInitialId == selectedFinalId;
    final canCompare =
        hasEnoughEvaluations &&
        selectedInitialId != null &&
        selectedFinalId != null &&
        !hasSameSelection;

    String formatOption(HistoryEvaluationItem item) {
      final dateStr = DateFormat('dd/MM/yyyy').format(item.date);
      final idSuffix =
          duplicateDates.contains(item.date.toUtc().millisecondsSinceEpoch)
              ? ' (#${item.evaluationId})'
              : '';
      return '$dateStr$idSuffix · ${_formatCompactScore(item.globalScore)}';
    }

    final dropdownItems = orderedNewestFirst
        .map(
          (item) => DropdownMenuItem<int?>(
            value: item.evaluationId,
            child: Text(formatOption(item), overflow: TextOverflow.ellipsis),
          ),
        )
        .toList(growable: false);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AsgIconTile(
                  icon: Icons.compare_arrows_rounded,
                  color: AsgColors.brandPrimary,
                  backgroundColor: AsgColors.surfaceBlue,
                  containerSize: 44,
                  iconSize: 22,
                ),
                const SizedBox(width: AsgSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text(
                        'Compara tus evaluaciones ASG',
                        style: AsgTypography.section,
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Selecciona dos momentos de tu historial para conocer sus diferencias.',
                        style: AsgTypography.bodySecondary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AsgSpacing.md),
            Container(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              decoration: BoxDecoration(
                color: AsgColors.surfaceTintBlue,
                borderRadius: BorderRadius.circular(AsgRadii.sm),
                border: Border.all(color: AsgColors.borderBlueSubtle),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(
                    context,
                  ).scale(1.0).clamp(1.0, 2.0);
                  final isWide = constraints.maxWidth >= (560.0 * scale);
                  final initialField = AsgSelectField<int?>(
                    label: 'Evaluación inicial',
                    labelIcon: Icons.event_outlined,
                    hintText: 'Selecciona una evaluación',
                    value: selectedInitialId,
                    enabled: hasEnoughEvaluations,
                    items: dropdownItems,
                    onChanged: onSelectInitial,
                  );
                  final finalField = AsgSelectField<int?>(
                    label: 'Evaluación final',
                    labelIcon: Icons.event_available_outlined,
                    hintText: 'Selecciona una evaluación',
                    value: selectedFinalId,
                    enabled: hasEnoughEvaluations,
                    items: dropdownItems,
                    onChanged: onSelectFinal,
                  );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: initialField),
                            const SizedBox(width: AsgSpacing.md),
                            Expanded(child: finalField),
                          ],
                        )
                      else ...[
                        initialField,
                        const SizedBox(height: AsgSpacing.md),
                        finalField,
                      ],
                      if (!hasEnoughEvaluations) ...[
                        const SizedBox(height: AsgSpacing.sm),
                        const Text(
                          'Necesitas al menos 2 evaluaciones completadas para comparar ciclos entre sí.',
                          style: AsgTypography.bodySecondary,
                        ),
                      ] else if (hasSameSelection) ...[
                        const SizedBox(height: AsgSpacing.sm),
                        const Text(
                          'Selecciona dos evaluaciones distintas para comparar.',
                          style: TextStyle(
                            color: AsgColors.warning,
                            fontSize: AsgTypography.bodySecondarySize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: AsgSpacing.md),
                      Align(
                        alignment:
                            isWide
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AsgColors.brandPrimary,
                            foregroundColor: AsgColors.textInverse,
                            iconColor: AsgColors.textInverse,
                            minimumSize: const Size(
                              0,
                              AsgInteraction.minTouchTarget,
                            ),
                          ),
                          onPressed: canCompare ? onOpenComparison : null,
                          icon: const Icon(
                            Icons.compare_arrows_rounded,
                            size: 18,
                          ),
                          label: const Text('Comparar resultados'),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryKpiSection extends StatelessWidget {
  const _HistoryKpiSection({
    required this.result,
    required this.ambits,
    required this.globalFooter,
    required this.ambitFooters,
    required this.mode,
    required this.gap,
  });

  final EvaluationResult result;
  final List<ResultAmbit> ambits;
  final Widget globalFooter;
  final List<Widget> ambitFooters;
  final DashboardKpiLayoutMode mode;
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (mode == DashboardKpiLayoutMode.fourCardRow && ambits.length == 3) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final availableCardsWidth = math.max(
            0.0,
            constraints.maxWidth - (gap * 3),
          );
          final heroOuterWidth =
              availableCardsWidth *
              (kDashboardHeroFlex / kDashboardFourCardTotalFlex);
          final heroInnerWidth = math.max(
            0.0,
            heroOuterWidth - (AsgSpacing.lg * 2),
          );
          final sizedHero = AsgGlobalHeroCard(
            result: result,
            title: 'Nivel ASG global',
            variant: AsgGlobalHeroVariant.dashboard,
            maxWidthHint: heroInnerWidth,
            footerContent: globalFooter,
          );
          return IntrinsicHeight(
            key: const ValueKey('history_kpi_four_row'),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: kDashboardHeroFlex, child: sizedHero),
                for (var i = 0; i < ambits.length; i++) ...[
                  SizedBox(width: gap),
                  Expanded(
                    flex: kDashboardAmbitFlex,
                    child: AsgAmbitMetricCard(
                      ambit: ambits[i],
                      expandVerticalDistribution: true,
                      footerContent: ambitFooters[i],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      );
    }

    final heroCard = AsgGlobalHeroCard(
      result: result,
      title: 'Nivel ASG global',
      variant: AsgGlobalHeroVariant.dashboard,
      footerContent: globalFooter,
    );

    if (mode == DashboardKpiLayoutMode.heroAboveThreeAmbitsRow &&
        ambits.length == 3) {
      return Column(
        key: const ValueKey('history_kpi_hero_above_three'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heroCard,
          SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < ambits.length; i++) ...[
                  if (i > 0) SizedBox(width: gap),
                  Expanded(
                    child: AsgAmbitMetricCard(
                      ambit: ambits[i],
                      footerContent: ambitFooters[i],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      key: const ValueKey('history_kpi_stacked'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heroCard,
        for (var i = 0; i < ambits.length; i++) ...[
          SizedBox(height: gap),
          AsgAmbitMetricCard(ambit: ambits[i], footerContent: ambitFooters[i]),
        ],
      ],
    );
  }
}

class _HistoryVariationBlock extends StatelessWidget {
  const _HistoryVariationBlock({
    required this.delta,
    required this.hasValidDelta,
    required this.onDarkBackground,
  });

  final double? delta;
  final bool hasValidDelta;
  final bool onDarkBackground;

  @override
  Widget build(BuildContext context) {
    final isZero = hasValidDelta && delta != null && delta!.abs() < 1e-9;
    final isPositive = hasValidDelta && delta != null && delta! > 0 && !isZero;

    final String deltaText;
    if (!hasValidDelta || delta == null) {
      deltaText = 'N/D';
    } else if (isZero) {
      deltaText = '0.0 puntos';
    } else {
      final sign = delta! > 0 ? '+' : '';
      deltaText = '$sign${delta!.toStringAsFixed(1)} puntos';
    }

    final IconData icon;
    final Color accentColor;
    if (!hasValidDelta) {
      icon = Icons.help_outline_rounded;
      accentColor =
          onDarkBackground
              ? AsgColors.surfaceBlueSoft.withValues(alpha: 0.78)
              : AsgColors.textMuted;
    } else if (isZero) {
      icon = Icons.remove_rounded;
      accentColor =
          onDarkBackground ? AsgColors.surfaceBlueSoft : AsgColors.brandPrimary;
    } else if (isPositive) {
      icon = Icons.trending_up_rounded;
      accentColor =
          onDarkBackground ? const Color(0xFF9BE7A8) : AsgColors.actionSuccess;
    } else {
      icon = Icons.trending_down_rounded;
      accentColor =
          onDarkBackground ? const Color(0xFFFFB4AB) : AsgColors.error;
    }

    final labelColor =
        onDarkBackground ? AsgColors.surfaceBlueSoft : AsgColors.textMuted;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Variación histórica',
          style: TextStyle(
            color: labelColor,
            fontSize: AsgTypography.metadataSize,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: accentColor),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                deltaText,
                style: TextStyle(
                  color: accentColor,
                  fontSize: AsgTypography.bodySecondarySize,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Respecto a la evaluación anterior',
          softWrap: true,
          style: TextStyle(
            color:
                onDarkBackground
                    ? AsgColors.surfaceBlueSoft.withValues(alpha: 0.85)
                    : AsgColors.textSecondary,
            fontSize: AsgTypography.metadataSize,
            height: 1.3,
          ),
        ),
      ],
    );
  }
}

class _DeltaBadge extends StatelessWidget {
  const _DeltaBadge({
    required this.label,
    required this.hasValidDelta,
    required this.isZero,
    required this.isPositive,
  });

  final String label;
  final bool hasValidDelta;
  final bool isZero;
  final bool isPositive;

  @override
  Widget build(BuildContext context) {
    final Color bgColor;
    final Color fgColor;
    final IconData icon;
    if (!hasValidDelta) {
      bgColor = AsgColors.trackBackground;
      fgColor = AsgColors.textMuted;
      icon = Icons.help_outline_rounded;
    } else if (isZero) {
      bgColor = AsgColors.surfaceBlue;
      fgColor = AsgColors.brandPrimary;
      icon = Icons.remove_rounded;
    } else if (isPositive) {
      bgColor = AsgColors.successSurface;
      fgColor = AsgColors.success;
      icon = Icons.trending_up_rounded;
    } else {
      bgColor = AsgColors.errorSurface;
      fgColor = AsgColors.error;
      icon = Icons.trending_down_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AsgRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fgColor),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: fgColor,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompareTab extends ConsumerWidget {
  const _CompareTab({
    required this.companyName,
    required this.historyAsync,
    required this.initialEvalId,
    required this.finalEvalId,
    required this.latestAmbits,
    required this.onBackToHistory,
  });

  final String? companyName;
  final AsyncValue<List<HistoryEvaluationItem>> historyAsync;
  final int? initialEvalId;
  final int? finalEvalId;
  final List<ResultAmbit> latestAmbits;
  final VoidCallback onBackToHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const header = AsgPageHeader(
      eyebrow: 'Análisis comparativo',
      eyebrowIcon: Icons.compare_arrows_rounded,
      title: 'Comparación temporal ASG',
      subtitle:
          'Identifica los cambios en el desempeño de tu empresa entre dos evaluaciones.',
    );

    final backAction = Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: AsgColors.brandPrimary,
          backgroundColor: AsgColors.surfaceTintBlue,
          side: const BorderSide(color: AsgColors.borderBlueSubtle),
          minimumSize: const Size(0, AsgInteraction.minTouchTarget),
        ),
        onPressed: onBackToHistory,
        icon: const Icon(Icons.arrow_back_rounded, size: 18),
        label: const Text('Volver a evolución'),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth =
            constraints.hasBoundedWidth
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final layout = resolveDashboardLayoutConfig(
          availableWidth: availableWidth,
          textScale: textScale,
          ambitCount: 3,
        );
        final listPadding = EdgeInsets.symmetric(
          horizontal: layout.horizontalPadding,
          vertical: AsgSpacing.xl,
        );

        return historyAsync.when(
          loading:
              () => ListView(
                padding: listPadding,
                children: [
                  backAction,
                  SizedBox(height: layout.gap),
                  header,
                  SizedBox(height: layout.gap),
                  const AsgSkeletonList(itemCount: 3),
                ],
              ),
          error:
              (err, _) => ListView(
                padding: listPadding,
                children: [
                  backAction,
                  SizedBox(height: layout.gap),
                  header,
                  SizedBox(height: layout.gap),
                  AsgUiState(
                    type: AsgUiStateType.error,
                    title: 'Error al cargar historial para comparar',
                    message: err is ApiException ? err.message : err.toString(),
                    actionLabel: 'Reintentar',
                    onAction: () => ref.invalidate(historicalDashboardProvider),
                  ),
                ],
              ),
          data: (items) {
            final ordered = _sortHistoryNewestFirst(items);
            final firstId = initialEvalId;
            final secondId = finalEvalId;
            if (ordered.length < 2 ||
                firstId == null ||
                secondId == null ||
                firstId == secondId ||
                !ordered.any((e) => e.evaluationId == firstId) ||
                !ordered.any((e) => e.evaluationId == secondId)) {
              return ListView(
                padding: listPadding,
                children: [
                  backAction,
                  SizedBox(height: layout.gap),
                  header,
                  SizedBox(height: layout.gap),
                  const AsgUiState(
                    type: AsgUiStateType.info,
                    icon: Icons.compare_arrows_rounded,
                    title: 'Selecciona dos evaluaciones distintas',
                    message:
                        'Regresa a Evolución y elige una evaluación inicial y una final para comparar.',
                  ),
                ],
              );
            }

            final compareAsync = ref.watch(
              evaluationComparisonProvider((firstId, secondId)),
            );

            return ListView(
              padding: listPadding,
              children: [
                backAction,
                SizedBox(height: layout.gap),
                header,
                SizedBox(height: layout.gap),
                compareAsync.when(
                  loading: () => const AsgSkeletonList(itemCount: 3),
                  error:
                      (err, _) => AsgUiState(
                        type: AsgUiStateType.error,
                        title: 'No se pudo realizar la comparación',
                        message: err.toString(),
                        actionLabel: 'Reintentar',
                        onAction:
                            () => ref.invalidate(
                              evaluationComparisonProvider((firstId, secondId)),
                            ),
                      ),
                  data: (data) {
                    if (compareAsync.isLoading ||
                        data == null ||
                        data.evaluations.length < 2) {
                      return compareAsync.isLoading
                          ? const AsgSkeletonList(itemCount: 3)
                          : const SizedBox.shrink();
                    }
                    final baseEval = data.evaluations[0];
                    final comparedEval = data.evaluations[1];
                    if (baseEval.evaluationId != firstId ||
                        comparedEval.evaluationId != secondId) {
                      return const SizedBox.shrink();
                    }

                    final diffs = data.comparable ? data.differences : null;
                    final globalDelta = diffs?.globalScoreDelta;
                    final hasValidGlobalOperands =
                        baseEval.globalScore != null &&
                        isValidAsgScore(baseEval.globalScore!) &&
                        comparedEval.globalScore != null &&
                        isValidAsgScore(comparedEval.globalScore!);
                    final hasValidGlobalDelta =
                        data.comparable &&
                        hasValidGlobalOperands &&
                        globalDelta != null &&
                        globalDelta.isFinite;
                    final isZeroGlobal =
                        hasValidGlobalDelta && globalDelta.abs() < 1e-9;
                    final isPositiveGlobal =
                        hasValidGlobalDelta && globalDelta > 0 && !isZeroGlobal;

                    final baseAmbitsById = <int, ComparisonAmbitItem>{
                      for (final a in baseEval.ambits) a.ambitId: a,
                    };
                    final comparedAmbitsById = <int, ComparisonAmbitItem>{
                      for (final a in comparedEval.ambits) a.ambitId: a,
                    };
                    final diffAmbitsById = <int, ComparisonAmbitDelta>{
                      for (final d
                          in diffs?.ambits ?? const <ComparisonAmbitDelta>[])
                        d.ambitId: d,
                    };

                    final orderedAmbitIds = <int>[];
                    final seenAmbitIds = <int>{};
                    void addAmbitId(int id) {
                      if (seenAmbitIds.add(id)) orderedAmbitIds.add(id);
                    }

                    for (final d
                        in diffs?.ambits ?? const <ComparisonAmbitDelta>[]) {
                      addAmbitId(d.ambitId);
                    }
                    for (final a in baseEval.ambits) {
                      addAmbitId(a.ambitId);
                    }
                    for (final a in comparedEval.ambits) {
                      addAmbitId(a.ambitId);
                    }

                    final rows = orderedAmbitIds
                        .map((ambitId) {
                          final baseAmbit = baseAmbitsById[ambitId];
                          final compAmbit = comparedAmbitsById[ambitId];
                          final diffAmbit = diffAmbitsById[ambitId];
                          final ambitName =
                              diffAmbit?.ambitName ??
                              compAmbit?.ambitName ??
                              baseAmbit?.ambitName ??
                              'Ámbito $ambitId';
                          final baseScore = baseAmbit?.score;
                          final compScore = compAmbit?.score;
                          final hasValidOperands =
                              baseScore != null &&
                              isValidAsgScore(baseScore) &&
                              compScore != null &&
                              isValidAsgScore(compScore);
                          final delta = diffAmbit?.delta;
                          final hasDelta =
                              data.comparable &&
                              hasValidOperands &&
                              delta != null &&
                              delta.isFinite;
                          final meta = _resolveHistoryAmbitMeta(
                            HistoryAmbitScore(
                              ambitId: ambitId,
                              ambitName: ambitName,
                              score: compScore ?? baseScore,
                            ),
                            latestAmbits,
                          );
                          return _CompareAmbitRowData(
                            ambitId: ambitId,
                            ambitName: ambitName,
                            letter: meta.letter,
                            color: parseAsgColor(meta.colorHex),
                            initialScore: baseScore,
                            finalScore: compScore,
                            delta: delta,
                            hasValidDelta: hasDelta,
                          );
                        })
                        .toList(growable: false);

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _ComparedEvaluationsCard(
                          baseEval: baseEval,
                          comparedEval: comparedEval,
                          comparable: data.comparable,
                          warning: data.warning,
                          globalDelta: globalDelta,
                          hasValidGlobalDelta: hasValidGlobalDelta,
                          isZeroGlobal: isZeroGlobal,
                          isPositiveGlobal: isPositiveGlobal,
                        ),
                        SizedBox(height: layout.gap),
                        if (rows.isNotEmpty) ...[
                          _CompareAmbitBarsCard(rows: rows),
                          SizedBox(height: layout.gap),
                          _CompareDifferencesTableCard(rows: rows),
                        ],
                      ],
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _CompareAmbitRowData {
  const _CompareAmbitRowData({
    required this.ambitId,
    required this.ambitName,
    required this.letter,
    required this.color,
    required this.initialScore,
    required this.finalScore,
    required this.delta,
    required this.hasValidDelta,
  });

  final int ambitId;
  final String ambitName;
  final String letter;
  final Color color;
  final double? initialScore;
  final double? finalScore;
  final double? delta;
  final bool hasValidDelta;
}

class _ComparedEvaluationsCard extends StatelessWidget {
  const _ComparedEvaluationsCard({
    required this.baseEval,
    required this.comparedEval,
    required this.comparable,
    required this.warning,
    required this.globalDelta,
    required this.hasValidGlobalDelta,
    required this.isZeroGlobal,
    required this.isPositiveGlobal,
  });

  final ComparisonEvaluationSummary baseEval;
  final ComparisonEvaluationSummary comparedEval;
  final bool comparable;
  final String? warning;
  final double? globalDelta;
  final bool hasValidGlobalDelta;
  final bool isZeroGlobal;
  final bool isPositiveGlobal;

  @override
  Widget build(BuildContext context) {
    final hasWarning =
        !comparable || (warning != null && warning!.trim().isNotEmpty);

    final IconData deltaIcon;
    final Color deltaColor;
    final String deltaNumberText;
    if (!hasValidGlobalDelta || globalDelta == null) {
      deltaIcon = Icons.help_outline_rounded;
      deltaColor = AsgColors.textMuted;
      deltaNumberText = 'N/D';
    } else if (isZeroGlobal) {
      deltaIcon = Icons.remove_rounded;
      deltaColor = AsgColors.brandPrimary;
      deltaNumberText = '0.0';
    } else if (isPositiveGlobal) {
      deltaIcon = Icons.trending_up_rounded;
      deltaColor = AsgColors.actionSuccess;
      deltaNumberText = '+${globalDelta!.toStringAsFixed(1)}';
    } else {
      deltaIcon = Icons.trending_down_rounded;
      deltaColor = AsgColors.error;
      deltaNumberText = globalDelta!.toStringAsFixed(1);
    }

    final centralBlock = Container(
      padding: const EdgeInsets.all(AsgSpacing.md),
      decoration: BoxDecoration(
        color: AsgColors.surfaceDefault,
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        border: Border.all(color: AsgColors.borderBlueSubtle),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(deltaIcon, size: 24, color: deltaColor),
          const SizedBox(height: 4),
          const Text(
            'Diferencia global',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AsgColors.textMuted,
              fontSize: AsgTypography.metadataSize,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            deltaNumberText,
            style: TextStyle(
              color: deltaColor,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (hasValidGlobalDelta)
            Text(
              'puntos',
              style: TextStyle(
                color: deltaColor,
                fontSize: AsgTypography.metadataSize,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );

    final Widget semanticNotice;
    if (hasWarning) {
      semanticNotice = Container(
        padding: const EdgeInsets.all(AsgSpacing.md),
        decoration: BoxDecoration(
          color: AsgColors.warningSurface,
          borderRadius: BorderRadius.circular(AsgRadii.sm),
          border: Border.all(color: AsgColors.warningBorder),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.warning_amber_rounded, color: AsgColors.warning),
            const SizedBox(width: AsgSpacing.sm),
            Expanded(
              child: Text(
                (warning != null && warning!.trim().isNotEmpty)
                    ? warning!
                    : 'Las evaluaciones seleccionadas no son comparables metodológicamente.',
                style: const TextStyle(
                  color: AsgColors.warning,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      );
    } else if (!hasValidGlobalDelta) {
      semanticNotice = Container(
        padding: const EdgeInsets.all(AsgSpacing.md),
        decoration: BoxDecoration(
          color: AsgColors.surfaceTintBlue,
          borderRadius: BorderRadius.circular(AsgRadii.sm),
          border: Border.all(color: AsgColors.borderBlueSubtle),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, color: AsgColors.textMuted),
            SizedBox(width: AsgSpacing.sm),
            Expanded(
              child: Text(
                'Variación global no disponible para esta comparación.',
                style: AsgTypography.bodySecondary,
              ),
            ),
          ],
        ),
      );
    } else if (isZeroGlobal) {
      semanticNotice = Container(
        padding: const EdgeInsets.all(AsgSpacing.md),
        decoration: BoxDecoration(
          color: AsgColors.surfaceBlue,
          borderRadius: BorderRadius.circular(AsgRadii.sm),
          border: Border.all(color: AsgColors.borderBlueSubtle),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.remove_rounded, color: AsgColors.brandPrimary),
            SizedBox(width: AsgSpacing.sm),
            Expanded(
              child: Text(
                'Sin variación en el desempeño global.',
                style: TextStyle(
                  color: AsgColors.brandPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      );
    } else if (isPositiveGlobal) {
      semanticNotice = Container(
        padding: const EdgeInsets.all(AsgSpacing.md),
        decoration: BoxDecoration(
          color: AsgColors.successSurface,
          borderRadius: BorderRadius.circular(AsgRadii.sm),
          border: Border.all(
            color: AsgColors.actionSuccess.withValues(alpha: 0.3),
          ),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.trending_up_rounded, color: AsgColors.actionSuccess),
            SizedBox(width: AsgSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Mejora en el desempeño global.',
                    style: TextStyle(
                      color: AsgColors.actionSuccess,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'La puntuación ASG aumentó respecto a la evaluación inicial.',
                    style: TextStyle(
                      color: AsgColors.textPrimary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } else {
      semanticNotice = Container(
        padding: const EdgeInsets.all(AsgSpacing.md),
        decoration: BoxDecoration(
          color: AsgColors.errorSurface,
          borderRadius: BorderRadius.circular(AsgRadii.sm),
          border: Border.all(color: AsgColors.error.withValues(alpha: 0.3)),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.trending_down_rounded, color: AsgColors.error),
            SizedBox(width: AsgSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Disminución en el desempeño global.',
                    style: TextStyle(
                      color: AsgColors.error,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'La puntuación ASG disminuyó respecto a la evaluación inicial.',
                    style: TextStyle(
                      color: AsgColors.textPrimary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AsgIconTile(
                  icon: Icons.compare_arrows_rounded,
                  color: AsgColors.brandPrimary,
                  backgroundColor: AsgColors.surfaceBlue,
                  containerSize: 44,
                  iconSize: 22,
                ),
                const SizedBox(width: AsgSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text(
                        'Evaluaciones comparadas',
                        style: AsgTypography.section,
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Conoce la variación global entre los periodos seleccionados.',
                        style: AsgTypography.bodySecondary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AsgSpacing.md),
            Container(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              decoration: BoxDecoration(
                color: AsgColors.surfaceTintBlue,
                borderRadius: BorderRadius.circular(AsgRadii.sm),
                border: Border.all(color: AsgColors.borderBlueSubtle),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(
                    context,
                  ).scale(1.0).clamp(1.0, 2.0);
                  final isWide = constraints.maxWidth >= (620.0 * scale);
                  final initialCard = _ComparisonSummaryCard(
                    roleLabel: 'Evaluación inicial',
                    summary: baseEval,
                  );
                  final finalCard = _ComparisonSummaryCard(
                    roleLabel: 'Evaluación final',
                    summary: comparedEval,
                  );
                  if (isWide) {
                    return IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 4, child: initialCard),
                          const SizedBox(width: AsgSpacing.md),
                          Expanded(flex: 3, child: centralBlock),
                          const SizedBox(width: AsgSpacing.md),
                          Expanded(flex: 4, child: finalCard),
                        ],
                      ),
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      initialCard,
                      const SizedBox(height: AsgSpacing.sm),
                      centralBlock,
                      const SizedBox(height: AsgSpacing.sm),
                      finalCard,
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: AsgSpacing.md),
            semanticNotice,
          ],
        ),
      ),
    );
  }
}

class _ComparisonSummaryCard extends StatelessWidget {
  const _ComparisonSummaryCard({
    required this.roleLabel,
    required this.summary,
  });

  final String roleLabel;
  final ComparisonEvaluationSummary summary;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              roleLabel,
              style: const TextStyle(
                color: AsgColors.textMuted,
                fontSize: AsgTypography.metadataSize,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _formatScoreOutOfTen(summary.globalScore),
              style: const TextStyle(
                color: AsgColors.brandPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              DateFormat('dd/MM/yyyy').format(summary.date),
              style: const TextStyle(
                color: AsgColors.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (summary.methodologyVersion.trim().isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                'Metodología ${summary.methodologyVersion}',
                style: const TextStyle(
                  color: AsgColors.textMuted,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CompareAmbitBarsCard extends StatelessWidget {
  const _CompareAmbitBarsCard({required this.rows});

  static const Color _initialBarColor = Color(0xFF94A3B8);
  final List<_CompareAmbitRowData> rows;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackBarLabels = textScale > 1.45;

    Widget buildBarRow({
      required String label,
      required double? score,
      required Color barColor,
    }) {
      final hasValid = score != null && isValidAsgScore(score);
      final ratio = hasValid ? (score / 10.0) : 0.0;
      final scoreText = hasValid ? score.toStringAsFixed(1) : 'N/D';
      final barWidget =
          hasValid
              ? SizedBox(
                height: 18,
                child: Container(
                  decoration: BoxDecoration(
                    color: AsgColors.trackBackground.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  alignment: Alignment.centerLeft,
                  child:
                      ratio > 0
                          ? FractionallySizedBox(
                            widthFactor: ratio,
                            heightFactor: 1.0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: barColor,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                          )
                          : const SizedBox.shrink(),
                ),
              )
              : Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AsgSpacing.sm,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AsgColors.trackBackground,
                    borderRadius: BorderRadius.circular(AsgRadii.pill),
                  ),
                  child: const Text(
                    'N/D',
                    style: TextStyle(
                      color: AsgColors.textMuted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );

      if (stackBarLabels) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AsgSpacing.sm,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AsgColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  scoreText,
                  style: const TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            barWidget,
          ],
        );
      }

      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              label,
              style: const TextStyle(
                color: AsgColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: AsgSpacing.sm),
          Expanded(child: barWidget),
          const SizedBox(width: AsgSpacing.sm),
          SizedBox(
            width: 44,
            child: Text(
              scoreText,
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: AsgColors.brandPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      );
    }

    return AsgChartCard(
      title: 'Comparación por ámbito',
      subtitle: 'Identifica los avances y las áreas de oportunidad.',
      trailing: const AsgIconTile(
        icon: Icons.bar_chart_rounded,
        color: AsgColors.brandPrimary,
        backgroundColor: AsgColors.surfaceBlue,
        containerSize: 44,
        iconSize: 22,
      ),
      legend: Wrap(
        spacing: AsgSpacing.md,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: const [
          _CompareLegendItem(
            color: _initialBarColor,
            label: 'Evaluación inicial',
          ),
          _CompareLegendItem(
            color: AsgColors.brandPrimary,
            label: 'Evaluación final: color del ámbito',
          ),
          Text(
            'Escala de 0 a 10',
            style: TextStyle(
              color: AsgColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      chart: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) ...[
              const SizedBox(height: AsgSpacing.md),
              const Divider(height: 1, color: AsgColors.divider),
              const SizedBox(height: AsgSpacing.md),
            ],
            Builder(
              builder: (context) {
                final row = rows[i];
                final isZero = row.hasValidDelta && row.delta!.abs() < 1e-9;
                final isPos = row.hasValidDelta && row.delta! > 0 && !isZero;
                final deltaLabel =
                    !row.hasValidDelta
                        ? 'N/D'
                        : isZero
                        ? '0.0 pts'
                        : _formatDeltaPoints(row.delta);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (stackBarLabels)
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AsgSpacing.sm,
                        runSpacing: AsgSpacing.xs,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AsgIconTile(
                                icon: resolveAsgAmbitIcon(
                                  letter: row.letter,
                                  name: row.ambitName,
                                ),
                                color: row.color,
                                containerSize: 36,
                                iconSize: 18,
                              ),
                              const SizedBox(width: AsgSpacing.sm),
                              Flexible(
                                child: Text(
                                  row.ambitName,
                                  softWrap: true,
                                  style: const TextStyle(
                                    color: AsgColors.textPrimary,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          _DeltaBadge(
                            label: deltaLabel,
                            hasValidDelta: row.hasValidDelta,
                            isZero: isZero,
                            isPositive: isPos,
                          ),
                        ],
                      )
                    else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          AsgIconTile(
                            icon: resolveAsgAmbitIcon(
                              letter: row.letter,
                              name: row.ambitName,
                            ),
                            color: row.color,
                            containerSize: 36,
                            iconSize: 18,
                          ),
                          const SizedBox(width: AsgSpacing.sm),
                          Expanded(
                            child: Text(
                              row.ambitName,
                              style: const TextStyle(
                                color: AsgColors.textPrimary,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: AsgSpacing.sm),
                          _DeltaBadge(
                            label: deltaLabel,
                            hasValidDelta: row.hasValidDelta,
                            isZero: isZero,
                            isPositive: isPos,
                          ),
                        ],
                      ),
                    const SizedBox(height: AsgSpacing.sm),
                    buildBarRow(
                      label: 'Inicial',
                      score: row.initialScore,
                      barColor: _initialBarColor,
                    ),
                    const SizedBox(height: 6),
                    buildBarRow(
                      label: 'Final',
                      score: row.finalScore,
                      barColor: row.color,
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _CompareLegendItem extends StatelessWidget {
  const _CompareLegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            softWrap: true,
            style: const TextStyle(
              color: AsgColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _CompareDifferencesTableCard extends StatelessWidget {
  const _CompareDifferencesTableCard({required this.rows});

  final List<_CompareAmbitRowData> rows;

  @override
  Widget build(BuildContext context) {
    final semanticSummary = rows
        .map((r) {
          final initTxt =
              r.initialScore != null && isValidAsgScore(r.initialScore!)
                  ? r.initialScore!.toStringAsFixed(1)
                  : 'N/D';
          final finalTxt =
              r.finalScore != null && isValidAsgScore(r.finalScore!)
                  ? r.finalScore!.toStringAsFixed(1)
                  : 'N/D';
          final diffTxt =
              !r.hasValidDelta
                  ? 'N/D'
                  : r.delta!.abs() < 1e-9
                  ? '0.0 pts'
                  : _formatDeltaPoints(r.delta);
          return '${r.ambitName}: Inicial $initTxt, Final $finalTxt, Diferencia $diffTxt';
        })
        .join('. ');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AsgIconTile(
                  icon: Icons.table_chart_outlined,
                  color: AsgColors.brandPrimary,
                  backgroundColor: AsgColors.surfaceBlue,
                  containerSize: 44,
                  iconSize: 22,
                ),
                const SizedBox(width: AsgSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text(
                        'Diferencias por ámbito',
                        style: AsgTypography.section,
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Consulta el detalle de las puntuaciones y sus variaciones.',
                        style: AsgTypography.bodySecondary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AsgSpacing.md),
            Semantics(
              label: 'Tabla de diferencias por ámbito: $semanticSummary',
              excludeSemantics: true,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                  final useCompactRows =
                      constraints.maxWidth < 380 || textScale > 1.35;

                  return Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AsgRadii.sm),
                      border: Border.all(color: AsgColors.divider),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!useCompactRows)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AsgSpacing.md,
                              vertical: 10,
                            ),
                            decoration: const BoxDecoration(
                              color: AsgColors.surfaceTintBlue,
                              borderRadius: BorderRadius.vertical(
                                top: Radius.circular(AsgRadii.sm - 1),
                              ),
                            ),
                            child: const Row(
                              children: [
                                Expanded(
                                  flex: 4,
                                  child: Text(
                                    'Ámbito',
                                    style: TextStyle(
                                      color: AsgColors.textMuted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    'Inicial',
                                    textAlign: TextAlign.end,
                                    style: TextStyle(
                                      color: AsgColors.textMuted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    'Final',
                                    textAlign: TextAlign.end,
                                    style: TextStyle(
                                      color: AsgColors.textMuted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    'Diferencia',
                                    textAlign: TextAlign.end,
                                    style: TextStyle(
                                      color: AsgColors.textMuted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        for (var i = 0; i < rows.length; i++)
                          Builder(
                            builder: (context) {
                              final row = rows[i];
                              final initText =
                                  row.initialScore != null &&
                                          isValidAsgScore(row.initialScore!)
                                      ? row.initialScore!.toStringAsFixed(1)
                                      : 'N/D';
                              final finalText =
                                  row.finalScore != null &&
                                          isValidAsgScore(row.finalScore!)
                                      ? row.finalScore!.toStringAsFixed(1)
                                      : 'N/D';
                              final isZero =
                                  row.hasValidDelta && row.delta!.abs() < 1e-9;
                              final isPos =
                                  row.hasValidDelta &&
                                  row.delta! > 0 &&
                                  !isZero;
                              final diffText =
                                  !row.hasValidDelta
                                      ? 'N/D'
                                      : isZero
                                      ? '0.0 pts'
                                      : _formatDeltaPoints(row.delta);
                              final Color diffColor;
                              if (!row.hasValidDelta) {
                                diffColor = AsgColors.textMuted;
                              } else if (isZero) {
                                diffColor = AsgColors.brandPrimary;
                              } else if (isPos) {
                                diffColor = AsgColors.actionSuccess;
                              } else {
                                diffColor = AsgColors.error;
                              }

                              final rowBorder =
                                  i == rows.length - 1
                                      ? null
                                      : const Border(
                                        bottom: BorderSide(
                                          color: AsgColors.divider,
                                        ),
                                      );

                              if (useCompactRows) {
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AsgSpacing.md,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(border: rowBorder),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Wrap(
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        spacing: AsgSpacing.sm,
                                        runSpacing: 4,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                resolveAsgAmbitIcon(
                                                  letter: row.letter,
                                                  name: row.ambitName,
                                                ),
                                                size: 16,
                                                color: row.color,
                                              ),
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  row.ambitName,
                                                  softWrap: true,
                                                  style: const TextStyle(
                                                    color:
                                                        AsgColors.textPrimary,
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          Text(
                                            diffText,
                                            style: TextStyle(
                                              color: diffColor,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: AsgSpacing.md,
                                        runSpacing: 2,
                                        children: [
                                          Text(
                                            'Inicial: $initText',
                                            style: const TextStyle(
                                              color: AsgColors.textSecondary,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                          Text(
                                            'Final: $finalText',
                                            style: const TextStyle(
                                              color: AsgColors.brandPrimary,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              }

                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AsgSpacing.md,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(border: rowBorder),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(
                                      flex: 4,
                                      child: Row(
                                        children: [
                                          Icon(
                                            resolveAsgAmbitIcon(
                                              letter: row.letter,
                                              name: row.ambitName,
                                            ),
                                            size: 16,
                                            color: row.color,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              row.ambitName,
                                              softWrap: true,
                                              style: const TextStyle(
                                                color: AsgColors.textPrimary,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: Text(
                                        initText,
                                        textAlign: TextAlign.end,
                                        style: const TextStyle(
                                          color: AsgColors.textSecondary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: Text(
                                        finalText,
                                        textAlign: TextAlign.end,
                                        style: const TextStyle(
                                          color: AsgColors.brandPrimary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 3,
                                      child: Text(
                                        diffText,
                                        textAlign: TextAlign.end,
                                        style: TextStyle(
                                          color: diffColor,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BenchmarkTab extends ConsumerWidget {
  const _BenchmarkTab({
    required this.companyName,
    required this.latestResultAsync,
    required this.historyAsync,
  });

  final String? companyName;
  final AsyncValue<EvaluationResult?> latestResultAsync;
  final AsyncValue<List<HistoryEvaluationItem>> historyAsync;

  EvaluationResult? _resolveOwnEvaluation() {
    final latest = latestResultAsync.valueOrNull;
    if (latest != null &&
        latest.methodologyId != null &&
        latest.globalScore != null &&
        isValidAsgScore(latest.globalScore!)) {
      return latest;
    }
    final historyItems = historyAsync.valueOrNull ?? const [];
    HistoryEvaluationItem? eligible;
    for (final item in historyItems) {
      final score = item.globalScore;
      if (item.methodologyId != null &&
          score != null &&
          isValidAsgScore(score)) {
        if (eligible == null || item.evaluationId > eligible.evaluationId) {
          eligible = item;
        }
      }
    }
    if (eligible == null) return null;
    return EvaluationResult(
      evaluationId: eligible.evaluationId,
      methodologyId: eligible.methodologyId,
      methodologyVersion: eligible.methodologyVersion,
      date: eligible.date,
      globalScore: eligible.globalScore,
      globalMaturityLevel: '',
      ambits:
          eligible.ambits
              .map(
                (a) => ResultAmbit(
                  ambitId: a.ambitId,
                  ambitName: a.ambitName ?? 'Ámbito ${a.ambitId}',
                  score: a.score,
                  letter: '',
                  color: '',
                  maturityLevel: '',
                  maturityColor: '',
                ),
              )
              .toList(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const header = AsgPageHeader(
      eyebrow: 'Referencia interempresarial',
      eyebrowIcon: Icons.leaderboard_outlined,
      title: 'Benchmarking ASG',
      subtitle:
          'Conoce el desempeño de tu empresa frente a otras organizaciones comparables.',
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth =
            constraints.hasBoundedWidth
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final layout = resolveDashboardLayoutConfig(
          availableWidth: availableWidth,
          textScale: textScale,
          ambitCount: 3,
        );
        final listPadding = EdgeInsets.symmetric(
          horizontal: layout.horizontalPadding,
          vertical: AsgSpacing.xl,
        );

        final ownResult = _resolveOwnEvaluation();
        if (ownResult == null) {
          if ((latestResultAsync.isLoading && !latestResultAsync.hasValue) ||
              (historyAsync.isLoading && !historyAsync.hasValue)) {
            return ListView(
              padding: listPadding,
              children: [
                header,
                SizedBox(height: layout.gap),
                const AsgSkeletonList(itemCount: 2),
              ],
            );
          }
          if ((latestResultAsync.hasError && !latestResultAsync.hasValue) ||
              (historyAsync.hasError && !historyAsync.isLoading)) {
            final err =
                (latestResultAsync.hasError && !latestResultAsync.hasValue)
                    ? latestResultAsync.error
                    : historyAsync.error;
            return ListView(
              padding: listPadding,
              children: [
                header,
                SizedBox(height: layout.gap),
                AsgUiState(
                  type: AsgUiStateType.error,
                  title: 'No se pudo cargar el benchmarking',
                  message: err is ApiException ? err.message : err.toString(),
                  actionLabel: 'Reintentar',
                  onAction: () {
                    ref.invalidate(latestAnalysisResultProvider);
                    ref.invalidate(historicalDashboardProvider);
                  },
                ),
              ],
            );
          }
          final hasAnyEvaluation =
              latestResultAsync.valueOrNull != null ||
              (historyAsync.valueOrNull?.isNotEmpty ?? false);
          return ListView(
            padding: listPadding,
            children: [
              header,
              SizedBox(height: layout.gap),
              if (hasAnyEvaluation)
                const AsgUiState(
                  type: AsgUiStateType.empty,
                  title: 'Sin evaluación elegible para benchmarking',
                  message:
                      'No hay una evaluación finalizada con puntuación válida para comparar con tu sector y tamaño.',
                )
              else
                const AsgUiState(
                  type: AsgUiStateType.empty,
                  title: 'Benchmarking no disponible',
                  message:
                      'Completa una evaluación para comparar tu desempeño con el promedio agregado de tu sector y tamaño.',
                ),
            ],
          );
        }

        final methodologyId = ownResult.methodologyId!;
        final benchmarkAsync = ref.watch(benchmarkProvider(methodologyId));

        return benchmarkAsync.when(
          loading:
              () => ListView(
                padding: listPadding,
                children: [
                  header,
                  SizedBox(height: layout.gap),
                  const AsgSkeletonList(itemCount: 2),
                ],
              ),
          error: (err, _) {
            final AsgUiState stateWidget;
            if (err is ApiException && err.statusCode == 422) {
              stateWidget = const AsgUiState(
                type: AsgUiStateType.info,
                title: 'Contexto empresarial incompleto',
                message:
                    'Completa el sector y tamaño de tu empresa para habilitar el benchmarking.',
              );
            } else if (err is ApiException && err.statusCode == 404) {
              stateWidget = AsgUiState(
                type: AsgUiStateType.empty,
                title: 'Sin evaluación elegible para benchmarking',
                message: err.message,
              );
            } else {
              stateWidget = AsgUiState(
                type: AsgUiStateType.error,
                title: 'No se pudo cargar el benchmarking',
                message: err is ApiException ? err.message : err.toString(),
                actionLabel: 'Reintentar',
                onAction:
                    () => ref.invalidate(benchmarkProvider(methodologyId)),
              );
            }
            return ListView(
              padding: listPadding,
              children: [header, SizedBox(height: layout.gap), stateWidget],
            );
          },
          data: (benchmark) {
            if (benchmark == null || !benchmark.available) {
              final methVersion = ownResult.methodologyVersion?.trim();
              return ListView(
                padding: listPadding,
                children: [
                  header,
                  SizedBox(height: layout.gap),
                  _BenchmarkInsufficientSampleCard(
                    methodologyVersion:
                        (methVersion != null && methVersion.isNotEmpty)
                            ? methVersion
                            : null,
                  ),
                  SizedBox(height: layout.gap),
                  const _BenchmarkPrivacyCard(),
                ],
              );
            }

            final isMatchingMethodology =
                ownResult.methodologyId == benchmark.methodologyId;
            final comparableCompanyResult =
                isMatchingMethodology ? ownResult : null;
            final ownAmbitsById = <int, ResultAmbit>{
              for (final a
                  in comparableCompanyResult?.ambits ?? const <ResultAmbit>[])
                a.ambitId: a,
            };
            final resolvedMethVersion =
                comparableCompanyResult?.methodologyVersion
                            ?.trim()
                            .isNotEmpty ==
                        true
                    ? comparableCompanyResult!.methodologyVersion!.trim()
                    : ownResult.methodologyVersion?.trim().isNotEmpty == true
                    ? ownResult.methodologyVersion!.trim()
                    : 'N/D';
            final resolvedCompanyName =
                (companyName != null && companyName!.trim().isNotEmpty)
                    ? companyName!.trim()
                    : 'Empresa seleccionada';

            final ownGlobalScore = comparableCompanyResult?.globalScore;
            final groupGlobalAvg = benchmark.globalAverage;
            final hasValidOwnGlobal =
                ownGlobalScore != null && isValidAsgScore(ownGlobalScore);
            final hasValidGroupGlobal =
                groupGlobalAvg != null && isValidAsgScore(groupGlobalAvg);
            final double? globalDiff =
                (hasValidOwnGlobal && hasValidGroupGlobal)
                    ? (ownGlobalScore - groupGlobalAvg)
                    : null;

            return ListView(
              padding: listPadding,
              children: [
                header,
                SizedBox(height: layout.gap),
                _BenchmarkCompanyContextCard(
                  companyName: resolvedCompanyName,
                  methodologyVersion: resolvedMethVersion,
                ),
                SizedBox(height: layout.gap),
                const AsgSectionHeader(
                  title: 'Desempeño comparativo',
                  subtitle:
                      'Puntuación de tu empresa respecto al grupo comparable.',
                ),
                const SizedBox(height: AsgSpacing.md),
                _BenchmarkKpiRow(
                  ownGlobalScore: hasValidOwnGlobal ? ownGlobalScore : null,
                  groupGlobalAverage:
                      hasValidGroupGlobal ? groupGlobalAvg : null,
                  globalDifference: globalDiff,
                ),
                SizedBox(height: layout.gap),
                _BenchmarkAmbitBarsCard(
                  benchmark: benchmark,
                  ownAmbitsById: ownAmbitsById,
                ),
                SizedBox(height: layout.gap),
                const _BenchmarkPrivacyCard(),
              ],
            );
          },
        );
      },
    );
  }
}

class _BenchmarkInsufficientSampleCard extends StatelessWidget {
  const _BenchmarkInsufficientSampleCard({this.methodologyVersion});

  final String? methodologyVersion;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AsgColors.surfaceDefault, AsgColors.successSurface],
        ),
        borderRadius: BorderRadius.circular(AsgRadii.card),
        border: Border.all(
          color: AsgColors.actionSuccess.withValues(alpha: 0.25),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showGraphic = constraints.maxWidth >= 480;
            final mainColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AsgSpacing.sm,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AsgColors.eyebrowSurface,
                    borderRadius: BorderRadius.circular(AsgRadii.sm),
                    border: Border.all(color: AsgColors.eyebrowBorder),
                  ),
                  child: const Text(
                    'Referencia comparativa',
                    style: TextStyle(
                      color: AsgColors.actionSuccess,
                      fontSize: AsgTypography.metadataSize,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                const SizedBox(height: AsgSpacing.sm),
                const Text(
                  'Aún no hay suficientes empresas comparables.',
                  style: AsgTypography.section,
                ),
                const SizedBox(height: AsgSpacing.xs),
                const Text(
                  'Por el momento, no contamos con suficientes organizaciones comparables para mostrar resultados agregados de forma segura.',
                  style: AsgTypography.bodySecondary,
                ),
                const SizedBox(height: AsgSpacing.sm),
                const Text(
                  'Podrás consultar el desempeño de tu empresa frente al grupo comparable cuando exista información suficiente.',
                  style: AsgTypography.bodySecondary,
                ),
                const SizedBox(height: AsgSpacing.md),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Icon(
                      Icons.shield_outlined,
                      size: 18,
                      color: AsgColors.actionSuccess,
                    ),
                    SizedBox(width: AsgSpacing.xs),
                    Flexible(
                      child: Text(
                        'Tu información permanece protegida.',
                        style: TextStyle(
                          color: AsgColors.actionSuccess,
                          fontSize: AsgTypography.bodySecondarySize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                if (methodologyVersion != null) ...[
                  const SizedBox(height: AsgSpacing.xs),
                  Text(
                    'Metodología: $methodologyVersion',
                    style: const TextStyle(
                      color: AsgColors.textMuted,
                      fontSize: AsgTypography.metadataSize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            );

            if (!showGraphic) return mainColumn;

            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: mainColumn),
                const SizedBox(width: AsgSpacing.lg),
                ExcludeSemantics(
                  child: SizedBox(
                    width: 112,
                    height: 112,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 112,
                          height: 112,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AsgColors.actionSuccess.withValues(
                              alpha: 0.08,
                            ),
                          ),
                        ),
                        Container(
                          width: 82,
                          height: 82,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AsgColors.actionSuccess.withValues(
                              alpha: 0.12,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.bar_chart_rounded,
                          size: 42,
                          color: AsgColors.actionSuccess.withValues(
                            alpha: 0.55,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BenchmarkCompanyContextCard extends StatelessWidget {
  const _BenchmarkCompanyContextCard({
    required this.companyName,
    required this.methodologyVersion,
  });

  final String companyName;
  final String methodologyVersion;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final leftRegion = Padding(
      padding: const EdgeInsets.all(AsgSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AsgIconTile(
            icon: Icons.apartment_rounded,
            color: AsgColors.brandPrimary,
            backgroundColor: AsgColors.surfaceBlue,
            containerSize: 44,
            iconSize: 22,
          ),
          const SizedBox(width: AsgSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Contexto empresarial',
                  style: TextStyle(
                    color: AsgColors.textMuted,
                    fontSize: AsgTypography.metadataSize,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  companyName,
                  softWrap: true,
                  style: const TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: AsgTypography.sectionSize,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Referencia basada en la última evaluación disponible.',
                  softWrap: true,
                  style: AsgTypography.bodySecondary,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final rightRegion = Container(
      padding: const EdgeInsets.all(AsgSpacing.lg),
      decoration: BoxDecoration(
        color: AsgColors.surfaceTintBlue,
        borderRadius: BorderRadius.circular(AsgRadii.sm),
        border: Border.all(color: AsgColors.borderBlueSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AsgIconTile(
            icon: Icons.rule_folder_outlined,
            color: AsgColors.brandPrimary,
            backgroundColor: AsgColors.surfaceBlue,
            surfaceColor: AsgColors.surfaceTintBlue,
            containerSize: 44,
            iconSize: 22,
          ),
          const SizedBox(width: AsgSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Metodología',
                  style: TextStyle(
                    color: AsgColors.textMuted,
                    fontSize: AsgTypography.metadataSize,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  methodologyVersion,
                  softWrap: true,
                  style: const TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: AsgTypography.sectionSize,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final sideBySide = constraints.maxWidth >= 540 && textScale <= 1.5;
            if (sideBySide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: leftRegion),
                  const SizedBox(width: AsgSpacing.lg),
                  Expanded(child: rightRegion),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                leftRegion,
                const SizedBox(height: AsgSpacing.md),
                rightRegion,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BenchmarkKpiRow extends StatelessWidget {
  const _BenchmarkKpiRow({
    required this.ownGlobalScore,
    required this.groupGlobalAverage,
    required this.globalDifference,
  });

  final double? ownGlobalScore;
  final double? groupGlobalAverage;
  final double? globalDifference;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final ownCard = Container(
      padding: const EdgeInsets.all(AsgSpacing.lg),
      decoration: BoxDecoration(
        gradient: AsgGradients.heroCard,
        borderRadius: BorderRadius.circular(AsgRadii.card),
        boxShadow: [
          BoxShadow(
            color: AsgColors.brandPrimary.withValues(alpha: 0.14),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AsgRadii.sm),
                ),
                child: const Icon(
                  Icons.apartment_rounded,
                  color: AsgColors.textInverse,
                  size: 20,
                ),
              ),
              const SizedBox(width: AsgSpacing.sm),
              const Expanded(
                child: Text(
                  'Mi empresa',
                  style: TextStyle(
                    color: AsgColors.surfaceBlueSoft,
                    fontSize: AsgTypography.bodySecondarySize,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AsgSpacing.md),
          Text(
            ownGlobalScore != null
                ? '${ownGlobalScore!.toStringAsFixed(2)} /10'
                : 'N/D',
            style: const TextStyle(
              color: AsgColors.textInverse,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Puntuación global ASG',
            style: TextStyle(
              color: AsgColors.surfaceBlueSoft,
              fontSize: AsgTypography.metadataSize,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );

    final groupCard = Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Row(
              children: [
                AsgIconTile(
                  icon: Icons.groups_outlined,
                  color: AsgColors.brandPrimary,
                  backgroundColor: AsgColors.surfaceBlue,
                  containerSize: 40,
                  iconSize: 20,
                ),
                SizedBox(width: AsgSpacing.sm),
                Expanded(
                  child: Text(
                    'Grupo comparable',
                    style: TextStyle(
                      color: AsgColors.textSecondary,
                      fontSize: AsgTypography.bodySecondarySize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AsgSpacing.md),
            Text(
              groupGlobalAverage != null
                  ? '${groupGlobalAverage!.toStringAsFixed(2)} /10'
                  : 'N/D',
              style: const TextStyle(
                color: AsgColors.brandPrimary,
                fontSize: 28,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Promedio global agregado',
              style: TextStyle(
                color: AsgColors.textMuted,
                fontSize: AsgTypography.metadataSize,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );

    final isZeroDiff =
        globalDifference != null && globalDifference!.abs() < 1e-9;
    final isPosDiff =
        globalDifference != null && globalDifference! > 0 && !isZeroDiff;
    final IconData diffIcon;
    final Color diffColor;
    final Color diffBg;
    final String diffText;
    if (globalDifference == null) {
      diffIcon = Icons.help_outline_rounded;
      diffColor = AsgColors.textMuted;
      diffBg = AsgColors.trackBackground;
      diffText = 'N/D';
    } else if (isZeroDiff) {
      diffIcon = Icons.remove_rounded;
      diffColor = AsgColors.brandPrimary;
      diffBg = AsgColors.surfaceBlue;
      diffText = '0.00 pts';
    } else if (isPosDiff) {
      diffIcon = Icons.trending_up_rounded;
      diffColor = AsgColors.actionSuccess;
      diffBg = AsgColors.successSurface;
      diffText = '+${globalDifference!.toStringAsFixed(2)} pts';
    } else {
      diffIcon = Icons.trending_down_rounded;
      diffColor = AsgColors.error;
      diffBg = AsgColors.errorSurface;
      diffText = '${globalDifference!.toStringAsFixed(2)} pts';
    }

    final diffCard = Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                AsgIconTile(
                  icon: diffIcon,
                  color: diffColor,
                  backgroundColor: diffBg,
                  containerSize: 40,
                  iconSize: 20,
                ),
                const SizedBox(width: AsgSpacing.sm),
                const Expanded(
                  child: Text(
                    'Diferencia global',
                    style: TextStyle(
                      color: AsgColors.textSecondary,
                      fontSize: AsgTypography.bodySecondarySize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AsgSpacing.md),
            Text(
              diffText,
              style: TextStyle(
                color: diffColor,
                fontSize: 26,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Respecto al promedio del grupo',
              style: TextStyle(
                color: AsgColors.textMuted,
                fontSize: AsgTypography.metadataSize,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final threeInRow = constraints.maxWidth >= 680 && textScale <= 1.35;
        if (threeInRow) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: ownCard),
                const SizedBox(width: AsgSpacing.md),
                Expanded(child: groupCard),
                const SizedBox(width: AsgSpacing.md),
                Expanded(child: diffCard),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ownCard,
            const SizedBox(height: AsgSpacing.md),
            groupCard,
            const SizedBox(height: AsgSpacing.md),
            diffCard,
          ],
        );
      },
    );
  }
}

class _BenchmarkAmbitBarsCard extends StatelessWidget {
  const _BenchmarkAmbitBarsCard({
    required this.benchmark,
    required this.ownAmbitsById,
  });

  static const Color _groupBarColor = Color(0xFF94A3B8);
  final BenchmarkResult benchmark;
  final Map<int, ResultAmbit> ownAmbitsById;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackBarLabels = textScale > 1.45;

    final accessibleEntries =
        benchmark.ambits.map((item) {
          final own = ownAmbitsById[item.ambitId]?.score;
          final avg = item.average;
          final ownValid = own != null && isValidAsgScore(own);
          final avgValid = avg != null && isValidAsgScore(avg);
          final ownLabel = ownValid ? '${own.toStringAsFixed(2)} / 10' : 'N/D';
          final avgLabel = avgValid ? '${avg.toStringAsFixed(2)} / 10' : 'N/D';
          return '${item.name} — Mi empresa: $ownLabel | Grupo comparable: $avgLabel';
        }).toList();

    Widget buildBarRow({
      required String label,
      required double? score,
      required Color barColor,
    }) {
      final hasValid = score != null && isValidAsgScore(score);
      final ratio = hasValid ? (score / 10.0) : 0.0;
      final scoreText = hasValid ? score.toStringAsFixed(2) : 'N/D';
      final barWidget =
          hasValid
              ? SizedBox(
                height: 18,
                child: Container(
                  decoration: BoxDecoration(
                    color: AsgColors.trackBackground.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  alignment: Alignment.centerLeft,
                  child:
                      ratio > 0
                          ? FractionallySizedBox(
                            widthFactor: ratio,
                            heightFactor: 1.0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: barColor,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                          )
                          : const SizedBox.shrink(),
                ),
              )
              : Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AsgSpacing.sm,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AsgColors.trackBackground,
                    borderRadius: BorderRadius.circular(AsgRadii.pill),
                  ),
                  child: const Text(
                    'N/D',
                    style: TextStyle(
                      color: AsgColors.textMuted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );

      if (stackBarLabels) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AsgSpacing.sm,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AsgColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  scoreText,
                  style: const TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            barWidget,
          ],
        );
      }

      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: const TextStyle(
                color: AsgColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: AsgSpacing.sm),
          Expanded(child: barWidget),
          const SizedBox(width: AsgSpacing.sm),
          SizedBox(
            width: 48,
            child: Text(
              scoreText,
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: AsgColors.brandPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      );
    }

    return AsgChartCard(
      title: 'Comparación por ámbito',
      subtitle:
          'Las barras representan las puntuaciones de tu empresa y los promedios agregados disponibles.',
      trailing: const AsgIconTile(
        icon: Icons.bar_chart_rounded,
        color: AsgColors.brandPrimary,
        backgroundColor: AsgColors.surfaceBlue,
        containerSize: 44,
        iconSize: 22,
      ),
      legend: Wrap(
        spacing: AsgSpacing.md,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: const [
          _CompareLegendItem(color: _groupBarColor, label: 'Grupo comparable'),
          _CompareLegendItem(
            color: AsgColors.brandPrimary,
            label: 'Mi empresa: color del ámbito',
          ),
          Text(
            'Escala de 0 a 10',
            style: TextStyle(
              color: AsgColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      chart: Semantics(
        label:
            benchmark.ambits.isEmpty
                ? 'No hay datos comparables por ámbito.'
                : 'Comparación por ámbito: ${accessibleEntries.join('; ')}',
        excludeSemantics: true,
        child:
            benchmark.ambits.isEmpty
                ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: AsgSpacing.sm),
                  child: Text(
                    'No hay datos comparables por ámbito.',
                    style: AsgTypography.bodySecondary,
                  ),
                )
                : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < benchmark.ambits.length; i++) ...[
                      if (i > 0) ...[
                        const SizedBox(height: AsgSpacing.md),
                        const Divider(height: 1, color: AsgColors.divider),
                        const SizedBox(height: AsgSpacing.md),
                      ],
                      Builder(
                        builder: (context) {
                          final item = benchmark.ambits[i];
                          final ownAmbit = ownAmbitsById[item.ambitId];
                          final ownScore = ownAmbit?.score;
                          final groupAvg = item.average;
                          final ownValid =
                              ownScore != null && isValidAsgScore(ownScore);
                          final avgValid =
                              groupAvg != null && isValidAsgScore(groupAvg);
                          final hasDiff = ownValid && avgValid;
                          final double? diff =
                              hasDiff ? (ownScore - groupAvg) : null;
                          final isZero = hasDiff && diff!.abs() < 1e-9;
                          final isPos = hasDiff && diff! > 0 && !isZero;
                          final diffLabel =
                              !hasDiff
                                  ? 'N/D'
                                  : isZero
                                  ? '0.00 pts'
                                  : '${diff! > 0 ? '+' : ''}${diff.toStringAsFixed(2)} pts';

                          final meta = _resolveHistoryAmbitMeta(
                            HistoryAmbitScore(
                              ambitId: item.ambitId,
                              ambitName: item.name,
                              score: ownScore ?? groupAvg,
                            ),
                            ownAmbitsById.values.toList(growable: false),
                          );
                          final ambitColor = parseAsgColor(
                            ownAmbit?.color.trim().isNotEmpty == true
                                ? ownAmbit!.color
                                : meta.colorHex,
                          );
                          final ambitLetter =
                              item.letter.trim().isNotEmpty
                                  ? item.letter
                                  : meta.letter;

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (stackBarLabels)
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: AsgSpacing.sm,
                                  runSpacing: AsgSpacing.xs,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        AsgIconTile(
                                          icon: resolveAsgAmbitIcon(
                                            letter: ambitLetter,
                                            name: item.name,
                                          ),
                                          color: ambitColor,
                                          containerSize: 36,
                                          iconSize: 18,
                                        ),
                                        const SizedBox(width: AsgSpacing.sm),
                                        Flexible(
                                          child: Text(
                                            item.name,
                                            softWrap: true,
                                            style: const TextStyle(
                                              color: AsgColors.textPrimary,
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    _DeltaBadge(
                                      label: diffLabel,
                                      hasValidDelta: hasDiff,
                                      isZero: isZero,
                                      isPositive: isPos,
                                    ),
                                  ],
                                )
                              else
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    AsgIconTile(
                                      icon: resolveAsgAmbitIcon(
                                        letter: ambitLetter,
                                        name: item.name,
                                      ),
                                      color: ambitColor,
                                      containerSize: 36,
                                      iconSize: 18,
                                    ),
                                    const SizedBox(width: AsgSpacing.sm),
                                    Expanded(
                                      child: Text(
                                        item.name,
                                        style: const TextStyle(
                                          color: AsgColors.textPrimary,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: AsgSpacing.sm),
                                    _DeltaBadge(
                                      label: diffLabel,
                                      hasValidDelta: hasDiff,
                                      isZero: isZero,
                                      isPositive: isPos,
                                    ),
                                  ],
                                ),
                              const SizedBox(height: AsgSpacing.sm),
                              buildBarRow(
                                label: 'Mi empresa',
                                score: ownValid ? ownScore : null,
                                barColor: ambitColor,
                              ),
                              const SizedBox(height: 6),
                              buildBarRow(
                                label: 'Promedio',
                                score: avgValid ? groupAvg : null,
                                barColor: _groupBarColor,
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ],
                ),
      ),
    );
  }
}

class _BenchmarkPrivacyCard extends StatelessWidget {
  const _BenchmarkPrivacyCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AsgIconTile(
              icon: Icons.shield_outlined,
              color: AsgColors.actionSuccess,
              backgroundColor: AsgColors.successSurface,
              containerSize: 44,
              iconSize: 22,
            ),
            const SizedBox(width: AsgSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    'Privacidad y confidencialidad',
                    style: AsgTypography.section,
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Los promedios se muestran únicamente cuando existe un grupo suficientemente amplio. No se presentan resultados individuales de otras empresas.',
                    style: AsgTypography.bodySecondary,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
