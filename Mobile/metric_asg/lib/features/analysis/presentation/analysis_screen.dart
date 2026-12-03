import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/asg_app_bar.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../../dashboard/data/dashboard_repository.dart';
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

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);

    _companySub = ref.listenManual<CompanyContextState>(
      companyContextProvider,
      (prev, next) {
        if (prev?.selectedCompanyId != next.selectedCompanyId ||
            prev?.contextRevision != next.contextRevision) {
          if (!mounted) return;
          setState(() {
            _selectedEvaluationId = null;
            _lastEffectiveEvaluationId = null;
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

    return Scaffold(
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
                            Tab(text: 'Comparación'),
                            Tab(text: 'Benchmark'),
                          ],
                        ),
                      ),
                      Expanded(
                        child: TabBarView(
                          controller: _tabController,
                          children: [
                            _ResultsTab(
                              companyName:
                                  companyState.selectedMembership?.companyName,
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
                                  ref.invalidate(latestAnalysisResultProvider);
                                }
                              },
                              onDownloadPdf: _downloadPdf,
                              onOpenEvidence: _openEvidence,
                              onGenerateAiExplanation: _generateAiExplanation,
                            ),
                            _HistoryTab(
                              companyName:
                                  companyState.selectedMembership?.companyName,
                              onOpenEvaluation:
                                  (evalId) => _selectEvaluation(evalId),
                            ),
                            _CompareTab(
                              companyName:
                                  companyState.selectedMembership?.companyName,
                              historyAsync: historyAsync,
                            ),
                            _BenchmarkTab(
                              companyName:
                                  companyState.selectedMembership?.companyName,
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
    final header = AsgPageHeader(
      eyebrow: 'ÚLTIMA EVALUACIÓN ASG',
      eyebrowIcon: Icons.analytics_outlined,
      title:
          trimmedCompany != null && trimmedCompany.isNotEmpty
              ? 'Resultados de tu evaluación ASG · $trimmedCompany'
              : 'Resultados de tu evaluación ASG',
      subtitle:
          'Conoce el desempeño de tu empresa y descubre oportunidades para seguir mejorando.',
    );

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(latestAnalysisResultProvider);
        if (selectedEvaluationId != null) {
          ref.invalidate(evaluationResultByIdProvider(selectedEvaluationId!));
        }
      },
      child: resultAsync.when(
        loading:
            () => ListView(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              children: [
                header,
                const SizedBox(height: AsgSpacing.md),
                const AsgSkeletonList(itemCount: 4),
              ],
            ),
        error:
            (err, _) => ListView(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              children: [
                header,
                const SizedBox(height: AsgSpacing.md),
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
              padding: const EdgeInsets.all(AsgSpacing.lg),
              children: [
                header,
                const SizedBox(height: AsgSpacing.md),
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

          final historyNewestFirst = historyItems.reversed.toList();
          final selectedValue =
              historyNewestFirst.any(
                    (e) => e.evaluationId == result.evaluationId,
                  )
                  ? result.evaluationId
                  : null;

          final heroTitle =
              trimmedCompany != null && trimmedCompany.isNotEmpty
                  ? 'Resultados · $trimmedCompany'
                  : 'Desempeño global ASG';

          return ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              if (historyNewestFirst.length > 1) ...[
                AsgSelectField<int?>(
                  label: 'Evaluación consultada',
                  labelIcon: Icons.history_rounded,
                  value: selectedValue,
                  items:
                      historyNewestFirst
                          .map(
                            (item) => DropdownMenuItem<int?>(
                              value: item.evaluationId,
                              child: Text(
                                '${DateFormat('dd/MM/yyyy').format(item.date)} · ${_formatCompactScore(item.globalScore)}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                  onChanged: (value) => onSelectEvaluation(value),
                ),
                const SizedBox(height: AsgSpacing.md),
              ],
              LayoutBuilder(
                builder:
                    (context, constraints) => AsgGlobalHeroCard(
                      result: heroResult,
                      title: heroTitle,
                      maxWidthHint: constraints.maxWidth,
                      periodLabel:
                          'Periodo: ${formatEvaluationPeriod(result.date)}',
                      trailingAction: Wrap(
                        spacing: AsgSpacing.sm,
                        runSpacing: AsgSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(
                                AsgRadii.pill,
                              ),
                            ),
                            child: Text(
                              _formatScoreOutOfTen(result.globalScore),
                              style: const TextStyle(
                                color: AsgColors.textInverse,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AsgColors.textInverse,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.45),
                              ),
                              minimumSize: const Size(0, 48),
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
                                  : 'Descargar reporte PDF',
                            ),
                          ),
                        ],
                      ),
                    ),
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
              const SizedBox(height: AsgSpacing.md),
              const AsgSectionHeader(
                title: 'Detalle y recomendaciones por ámbito',
              ),
              const SizedBox(height: AsgSpacing.sm),
              ...result.ambits.map(
                (ambit) => Padding(
                  padding: const EdgeInsets.only(bottom: AsgSpacing.md),
                  child: _AmbitAnalysisCard(ambit: ambit),
                ),
              ),
              if (!highlights.isEmpty) ...[
                Wrap(
                  spacing: AsgSpacing.md,
                  runSpacing: AsgSpacing.sm,
                  children: [
                    if (highlights.singleValidAmbit != null)
                      _HighlightPill(
                        label: 'Único ámbito con puntuación',
                        value:
                            '${highlights.singleValidAmbit!.ambitName} (${_formatCompactScore(highlights.singleValidAmbit!.score)})',
                        color: AsgColors.brandPrimary,
                        bgColor: AsgColors.surfaceBlue,
                        icon: Icons.info_outline_rounded,
                      ),
                    if (highlights.allTiedScore != null)
                      _HighlightPill(
                        label:
                            highlights.isPartialProfile
                                ? 'Empate entre ámbitos evaluados'
                                : 'Desempeño equilibrado',
                        value:
                            highlights.isPartialProfile
                                ? 'Ámbitos con puntuación (${_formatCompactScore(highlights.allTiedScore)})'
                                : 'Todos los ámbitos evaluados (${_formatCompactScore(highlights.allTiedScore)})',
                        color: AsgColors.brandPrimary,
                        bgColor: AsgColors.surfaceBlue,
                        icon: Icons.balance_rounded,
                      ),
                    if (highlights.highest.isNotEmpty)
                      _HighlightPill(
                        label: 'Mayor fortaleza',
                        value:
                            '${highlights.highest.map((a) => a.ambitName).join(', ')} (${_formatCompactScore(highlights.highest.first.score)})',
                        color: AsgColors.success,
                        bgColor: AsgColors.successSurface,
                        icon: Icons.trending_up_rounded,
                      ),
                    if (highlights.lowest.isNotEmpty)
                      _HighlightPill(
                        label: 'Oportunidad prioritaria',
                        value:
                            '${highlights.lowest.map((a) => a.ambitName).join(', ')} (${_formatCompactScore(highlights.lowest.first.score)})',
                        color: AsgColors.warning,
                        bgColor: AsgColors.warningSurface,
                        icon: Icons.flag_outlined,
                      ),
                  ],
                ),
                const SizedBox(height: AsgSpacing.lg),
              ],
              AnalysisAmbitCharts(ambits: result.ambits),
              const SizedBox(height: AsgSpacing.lg),
              _AiExplanationCard(
                loading: loadingAiExplanation,
                result: aiExplanation,
                errorMessage: aiExplanationError,
                onGenerate: () => onGenerateAiExplanation(result.evaluationId),
              ),
              const SizedBox(height: AsgSpacing.md),
              _EvidencesReadOnlyCard(
                ambits: result.ambits,
                evidencesAsync: evidencesAsync,
                evaluationId: result.evaluationId,
                downloadingEvidenceId: downloadingEvidenceId,
                onOpenEvidence: onOpenEvidence,
              ),
            ],
          );
        },
      ),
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AsgSectionHeader(title: 'Evidencias adjuntas'),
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

class _HighlightPill extends StatelessWidget {
  const _HighlightPill({
    required this.label,
    required this.value,
    required this.color,
    required this.bgColor,
    required this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final Color bgColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AsgSpacing.md,
        vertical: AsgSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AsgRadii.card),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: AsgSpacing.sm),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    color: AsgColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AsgColors.surfaceBlue,
                    borderRadius: BorderRadius.circular(AsgRadii.sm),
                  ),
                  child: const Icon(
                    Icons.auto_awesome_outlined,
                    color: AsgColors.brandPrimary,
                    size: 18,
                  ),
                ),
                const SizedBox(width: AsgSpacing.sm),
                const Expanded(
                  child: Text(
                    'Interpretación ejecutiva (IA)',
                    style: TextStyle(
                      color: AsgColors.brandPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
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
                'Nota: resumen generado por IA a partir de tus puntuaciones oficiales.',
                style: TextStyle(color: AsgColors.textMuted, fontSize: 11.5),
              ),
            ] else ...[
              const Text(
                'Genera una explicación ejecutiva basada únicamente en los resultados oficiales calculados en el servidor.',
                style: TextStyle(
                  color: AsgColors.textMuted,
                  fontSize: 13,
                  height: 1.4,
                ),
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
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: loading ? null : onGenerate,
                icon:
                    loading
                        ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : const Icon(Icons.auto_awesome_rounded, size: 18),
                label: Text(
                  loading
                      ? 'Generando interpretación...'
                      : 'Generar resumen IA',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AmbitAnalysisCard extends StatelessWidget {
  const _AmbitAnalysisCard({required this.ambit});

  final ResultAmbit ambit;

  @override
  Widget build(BuildContext context) {
    final ambitColor = parseAsgColor(ambit.color);
    final ambitInk = darkenAsgColor(ambitColor, 0.35);
    final maturity = resolveOfficialMaturity(
      ambit.maturityLevel,
      ambit.maturityColor,
    );

    return Card(
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(
          horizontal: AsgSpacing.lg,
          vertical: AsgSpacing.xs,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          AsgSpacing.lg,
          0,
          AsgSpacing.lg,
          AsgSpacing.lg,
        ),
        leading: CircleAvatar(
          backgroundColor: ambitColor.withValues(alpha: 0.14),
          child: Text(
            ambit.letter,
            style: TextStyle(color: ambitInk, fontWeight: FontWeight.w800),
          ),
        ),
        title: Wrap(
          spacing: AsgSpacing.sm,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              ambit.ambitName,
              style: const TextStyle(
                color: AsgColors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
            Text(
              _formatCompactScore(ambit.score),
              style: TextStyle(
                color: ambitInk,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: AsgMaturityBadge(
              label:
                  maturity.isOfficial
                      ? maturity.label
                      : 'Madurez no disponible',
              colorHex: maturity.colorHex,
            ),
          ),
        ),
        children: [
          if (ambit.feedback != null && ambit.feedback!.trim().isNotEmpty) ...[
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
            const SizedBox(height: AsgSpacing.md),
          ],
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
    );
  }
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

AsgPageHeader _buildTabPageHeader({
  required String eyebrow,
  required IconData icon,
  required String baseTitle,
  required String? companyName,
  required String subtitle,
}) {
  final trimmed = companyName?.trim();
  return AsgPageHeader(
    eyebrow: eyebrow,
    eyebrowIcon: icon,
    title:
        trimmed != null && trimmed.isNotEmpty
            ? '$baseTitle · $trimmed'
            : baseTitle,
    subtitle: subtitle,
  );
}

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab({
    required this.companyName,
    required this.onOpenEvaluation,
  });

  final String? companyName;
  final ValueChanged<int> onOpenEvaluation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(historicalDashboardProvider);
    final header = _buildTabPageHeader(
      eyebrow: 'EVOLUCIÓN HISTÓRICA',
      icon: Icons.timeline_rounded,
      baseTitle: 'Evolución ASG',
      companyName: companyName,
      subtitle:
          'Tendencia cronológica y variación entre evaluaciones completadas.',
    );

    return historyAsync.when(
      loading:
          () => ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              header,
              const SizedBox(height: AsgSpacing.md),
              const AsgSkeletonList(itemCount: 3),
            ],
          ),
      error:
          (err, _) => ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              header,
              const SizedBox(height: AsgSpacing.md),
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
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              header,
              const SizedBox(height: AsgSpacing.md),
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
        final duplicateDates = _duplicateUtcDateTimestamps(newestFirst);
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

        return ListView(
          padding: const EdgeInsets.all(AsgSpacing.lg),
          children: [
            header,
            const SizedBox(height: AsgSpacing.md),
            HistoryEvolutionChartCard(chronologicalItems: chronological),
            const SizedBox(height: AsgSpacing.lg),
            const AsgSectionHeader(
              title: 'Historial de evaluaciones',
              subtitle:
                  'Variación respecto a la evaluación previa calculada sobre valores exactos.',
            ),
            const SizedBox(height: AsgSpacing.sm),
            ...newestFirst.map((item) {
              final prev = previousByEvalId[item.evaluationId];
              final delta = item.globalDelta;
              final itemVer = (item.methodologyVersion ?? '').trim();
              final prevVer = (prev?.methodologyVersion ?? '').trim();
              final hasCompatibleMethodology =
                  prev != null &&
                  item.methodologyId != null &&
                  prev.methodologyId == item.methodologyId &&
                  (itemVer.isEmpty || prevVer.isEmpty || itemVer == prevVer);
              final itemAmbitIds = item.ambits.map((a) => a.ambitId).toSet();
              final prevAmbitIds =
                  prev?.ambits.map((a) => a.ambitId).toSet() ?? const <int>{};
              final hasMatchingAmbitSet =
                  prev != null &&
                  itemAmbitIds.length == prevAmbitIds.length &&
                  itemAmbitIds.containsAll(prevAmbitIds);
              final hasValidOwnScore =
                  item.globalScore != null &&
                  isValidAsgScore(item.globalScore!);
              final hasValidPrevScore =
                  prev != null &&
                  prev.globalScore != null &&
                  isValidAsgScore(prev.globalScore!);
              final hasValidDelta =
                  hasCompatibleMethodology &&
                  hasMatchingAmbitSet &&
                  delta != null &&
                  delta.isFinite &&
                  hasValidOwnScore &&
                  hasValidPrevScore;
              final isZeroDelta = hasValidDelta && delta.abs() < 1e-9;
              final isPositiveDelta =
                  hasValidDelta && delta > 0 && !isZeroDelta;
              final deltaText =
                  !hasValidDelta
                      ? 'Variación: N/D'
                      : isZeroDelta
                      ? '0.0 pts (sin variación)'
                      : _formatDeltaPoints(delta);
              final isDuplicateDate = duplicateDates.contains(
                item.date.toUtc().millisecondsSinceEpoch,
              );
              final dateLabel = DateFormat('dd/MM/yyyy').format(item.date);
              final titleText =
                  isDuplicateDate
                      ? '$dateLabel (#${item.evaluationId})'
                      : dateLabel;

              return Padding(
                padding: const EdgeInsets.only(bottom: AsgSpacing.md),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AsgSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: AsgSpacing.sm,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              titleText,
                              style: const TextStyle(
                                color: AsgColors.brandPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              _formatScoreOutOfTen(item.globalScore),
                              style: const TextStyle(
                                color: AsgColors.textPrimary,
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: AsgSpacing.sm,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (item.methodologyVersion != null &&
                                item.methodologyVersion!.trim().isNotEmpty)
                              Text(
                                'Metodología ${item.methodologyVersion}',
                                style: const TextStyle(
                                  color: AsgColors.textMuted,
                                  fontSize: 12,
                                ),
                              )
                            else if (item.methodologyId != null)
                              Text(
                                'Metodología #${item.methodologyId}',
                                style: const TextStyle(
                                  color: AsgColors.textMuted,
                                  fontSize: 12,
                                ),
                              ),
                            _DeltaBadge(
                              label: deltaText,
                              hasValidDelta: hasValidDelta,
                              isZero: isZeroDelta,
                              isPositive: isPositiveDelta,
                            ),
                          ],
                        ),
                        if (item.ambits.isNotEmpty) ...[
                          const SizedBox(height: AsgSpacing.sm),
                          Wrap(
                            spacing: AsgSpacing.sm,
                            runSpacing: 6,
                            children:
                                item.ambits.map((a) {
                                  final prevAmbit =
                                      prev?.ambits
                                          .where(
                                            (pa) => pa.ambitId == a.ambitId,
                                          )
                                          .firstOrNull;
                                  final ambitDelta = a.delta;
                                  final hasValidOwnAmbitScore =
                                      a.score != null &&
                                      isValidAsgScore(a.score!);
                                  final hasValidPrevAmbitScore =
                                      hasCompatibleMethodology &&
                                      hasMatchingAmbitSet &&
                                      prevAmbit != null &&
                                      prevAmbit.score != null &&
                                      isValidAsgScore(prevAmbit.score!);
                                  final hasValidAmbitDelta =
                                      ambitDelta != null &&
                                      ambitDelta.isFinite &&
                                      hasValidOwnAmbitScore &&
                                      hasValidPrevAmbitScore;
                                  final ambitName =
                                      a.ambitName ?? 'Ámbito ${a.ambitId}';
                                  final scoreText = _formatCompactScore(
                                    a.score,
                                  );
                                  final String chipLabel;
                                  if (hasValidAmbitDelta) {
                                    final deltaStr =
                                        ambitDelta.abs() < 1e-9
                                            ? '0.0 pts'
                                            : _formatDeltaPoints(ambitDelta);
                                    chipLabel =
                                        '$ambitName: $scoreText ($deltaStr)';
                                  } else if (ambitDelta != null) {
                                    chipLabel =
                                        '$ambitName: $scoreText (Δ N/D)';
                                  } else {
                                    chipLabel = '$ambitName: $scoreText';
                                  }
                                  return Chip(
                                    label: Text(
                                      chipLabel,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  );
                                }).toList(),
                          ),
                        ],
                        const SizedBox(height: AsgSpacing.xs),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 48),
                            ),
                            onPressed:
                                () => onOpenEvaluation(item.evaluationId),
                            icon: const Icon(
                              Icons.visibility_outlined,
                              size: 18,
                            ),
                            label: const Text('Ver detalle'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        );
      },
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

class _CompareTab extends ConsumerStatefulWidget {
  const _CompareTab({required this.companyName, required this.historyAsync});

  final String? companyName;
  final AsyncValue<List<HistoryEvaluationItem>> historyAsync;

  @override
  ConsumerState<_CompareTab> createState() => _CompareTabState();
}

class _CompareTabState extends ConsumerState<_CompareTab> {
  ProviderSubscription<CompanyContextState>? _companySub;
  ProviderSubscription<AuthState>? _authSub;
  int? _eval1Id;
  int? _eval2Id;

  @override
  void initState() {
    super.initState();
    _companySub = ref.listenManual<CompanyContextState>(
      companyContextProvider,
      (prev, next) {
        if (prev?.selectedCompanyId != next.selectedCompanyId ||
            prev?.contextRevision != next.contextRevision) {
          if (!mounted) return;
          setState(() {
            _eval1Id = null;
            _eval2Id = null;
          });
        }
      },
    );
    _authSub = ref.listenManual<AuthState>(authStateProvider, (prev, next) {
      if (prev?.status != next.status || prev?.user?.id != next.user?.id) {
        if (!mounted) return;
        setState(() {
          _eval1Id = null;
          _eval2Id = null;
        });
      }
    });
  }

  @override
  void didUpdateWidget(covariant _CompareTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final historyAsync = widget.historyAsync;
    if (!historyAsync.isLoading &&
        !historyAsync.hasError &&
        historyAsync.hasValue) {
      final items = historyAsync.requireValue;
      if (items.isEmpty) {
        _eval1Id = null;
        _eval2Id = null;
      } else {
        final validIds = items.map((e) => e.evaluationId).toSet();
        if (_eval1Id != null && !validIds.contains(_eval1Id)) {
          _eval1Id = null;
        }
        if (_eval2Id != null && !validIds.contains(_eval2Id)) {
          _eval2Id = null;
        }
      }
    }
  }

  @override
  void dispose() {
    _companySub?.close();
    _authSub?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = _buildTabPageHeader(
      eyebrow: 'ANÁLISIS COMPARATIVO',
      icon: Icons.compare_arrows_rounded,
      baseTitle: 'Comparación temporal ASG',
      companyName: widget.companyName,
      subtitle:
          'Identifica los cambios en el desempeño de tu empresa entre dos evaluaciones.',
    );

    return widget.historyAsync.when(
      loading:
          () => ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              header,
              const SizedBox(height: AsgSpacing.md),
              const AsgSkeletonList(itemCount: 3),
            ],
          ),
      error:
          (err, _) => ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              header,
              const SizedBox(height: AsgSpacing.md),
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
        if (ordered.length < 2) {
          return ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              header,
              const SizedBox(height: AsgSpacing.md),
              const AsgUiState(
                type: AsgUiStateType.empty,
                icon: Icons.compare_arrows_rounded,
                title: 'Comparación no disponible',
                message:
                    'Necesitas al menos 2 evaluaciones completadas para comparar ciclos entre sí.',
              ),
            ],
          );
        }

        final duplicateDates = _duplicateUtcDateTimestamps(ordered);
        final firstId =
            ordered.any((e) => e.evaluationId == _eval1Id)
                ? _eval1Id!
                : ordered[1].evaluationId;
        final secondId =
            ordered.any((e) => e.evaluationId == _eval2Id)
                ? _eval2Id!
                : ordered[0].evaluationId;

        String formatDropdownOption(HistoryEvaluationItem e) {
          final dateStr = DateFormat('dd/MM/yyyy').format(e.date);
          final idSuffix =
              duplicateDates.contains(e.date.toUtc().millisecondsSinceEpoch)
                  ? ' (#${e.evaluationId})'
                  : '';
          return '$dateStr$idSuffix · ${_formatCompactScore(e.globalScore)}';
        }

        final dropdownItems =
            ordered
                .map(
                  (e) => DropdownMenuItem<int>(
                    value: e.evaluationId,
                    child: Text(
                      formatDropdownOption(e),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList();

        final compareAsync =
            firstId != secondId
                ? ref.watch(evaluationComparisonProvider((firstId, secondId)))
                : const AsyncData<EvaluationComparisonResult?>(null);

        return _buildComparisonBody(
          context: context,
          header: header,
          dropdownItems: dropdownItems,
          firstId: firstId,
          secondId: secondId,
          compareAsync: compareAsync,
        );
      },
    );
  }

  Widget _buildComparisonBody({
    required BuildContext context,
    required Widget header,
    required List<DropdownMenuItem<int>> dropdownItems,
    required int firstId,
    required int secondId,
    required AsyncValue<EvaluationComparisonResult?> compareAsync,
  }) {
    return ListView(
      padding: const EdgeInsets.all(AsgSpacing.lg),
      children: [
        header,
        const SizedBox(height: AsgSpacing.md),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final scale = MediaQuery.textScalerOf(
                  context,
                ).scale(1.0).clamp(1.0, 2.0);
                final isWide = constraints.maxWidth >= (640.0 * scale);
                final baseSelect = AsgSelectField<int>(
                  label: 'Evaluación base',
                  labelIcon: Icons.event_outlined,
                  value: firstId,
                  items: dropdownItems,
                  onChanged: (v) => setState(() => _eval1Id = v),
                );
                final comparedSelect = AsgSelectField<int>(
                  label: 'Evaluación comparada',
                  labelIcon: Icons.event_available_outlined,
                  value: secondId,
                  items: dropdownItems,
                  onChanged: (v) => setState(() => _eval2Id = v),
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const AsgSectionHeader(
                      title: 'Seleccionar evaluaciones a comparar',
                      subtitle: 'Dirección de cálculo: Base → Comparada.',
                    ),
                    const SizedBox(height: AsgSpacing.md),
                    if (isWide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: baseSelect),
                          const SizedBox(width: AsgSpacing.md),
                          Expanded(child: comparedSelect),
                        ],
                      )
                    else ...[
                      baseSelect,
                      const SizedBox(height: AsgSpacing.md),
                      comparedSelect,
                    ],
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: AsgSpacing.md),
        if (firstId == secondId)
          const AsgUiState(
            type: AsgUiStateType.info,
            title: 'Selecciona dos evaluaciones distintas',
            message: 'Elige fechas diferentes para calcular diferencias.',
          )
        else
          compareAsync.when(
            loading: () => const AsgSkeletonList(itemCount: 2),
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
                    ? const AsgSkeletonList(itemCount: 2)
                    : const SizedBox.shrink();
              }
              final baseEval = data.evaluations[0];
              final comparedEval = data.evaluations[1];
              if (baseEval.evaluationId != firstId ||
                  comparedEval.evaluationId != secondId) {
                return const SizedBox.shrink();
              }

              final diffs = data.comparable ? data.differences : null;
              final baseScoresById = <int, double?>{
                for (final a in baseEval.ambits) a.ambitId: a.score,
              };
              final comparedScoresById = <int, double?>{
                for (final a in comparedEval.ambits) a.ambitId: a.score,
              };

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final scale = MediaQuery.textScalerOf(
                        context,
                      ).scale(1.0).clamp(1.0, 2.0);
                      final isWide = constraints.maxWidth >= (640.0 * scale);
                      final baseCard = _ComparisonSummaryCard(
                        roleLabel: 'Evaluación base',
                        summary: baseEval,
                      );
                      final comparedCard = _ComparisonSummaryCard(
                        roleLabel: 'Evaluación comparada',
                        summary: comparedEval,
                      );
                      if (isWide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: baseCard),
                            const SizedBox(width: AsgSpacing.md),
                            Expanded(child: comparedCard),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          baseCard,
                          const SizedBox(height: AsgSpacing.sm),
                          comparedCard,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: AsgSpacing.md),
                  if (!data.comparable ||
                      (data.warning != null &&
                          data.warning!.trim().isNotEmpty)) ...[
                    Container(
                      padding: const EdgeInsets.all(AsgSpacing.md),
                      decoration: BoxDecoration(
                        color: AsgColors.warningSurface,
                        borderRadius: BorderRadius.circular(AsgRadii.card),
                        border: Border.all(color: AsgColors.warningBorder),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: AsgColors.warning,
                          ),
                          const SizedBox(width: AsgSpacing.sm),
                          Expanded(
                            child: Text(
                              (data.warning != null &&
                                      data.warning!.trim().isNotEmpty)
                                  ? data.warning!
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
                    ),
                    const SizedBox(height: AsgSpacing.md),
                  ],
                  if (diffs != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AsgSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AsgSectionHeader(
                              title: 'Diferencia neta (Base → Comparada)',
                            ),
                            const SizedBox(height: AsgSpacing.sm),
                            Builder(
                              builder: (context) {
                                final globalDelta = diffs.globalScoreDelta;
                                final hasValidOperands =
                                    baseEval.globalScore != null &&
                                    isValidAsgScore(baseEval.globalScore!) &&
                                    comparedEval.globalScore != null &&
                                    isValidAsgScore(comparedEval.globalScore!);
                                final hasDelta =
                                    hasValidOperands &&
                                    globalDelta != null &&
                                    globalDelta.isFinite;
                                final isZero =
                                    hasDelta && globalDelta.abs() < 1e-9;
                                final isPos =
                                    hasDelta && globalDelta > 0 && !isZero;
                                final label =
                                    !hasDelta
                                        ? 'Global: N/D'
                                        : isZero
                                        ? 'Global: 0.0 pts (sin variación)'
                                        : 'Global: ${_formatDeltaPoints(globalDelta)}';
                                return _DeltaBadge(
                                  label: label,
                                  hasValidDelta: hasDelta,
                                  isZero: isZero,
                                  isPositive: isPos,
                                );
                              },
                            ),
                            const SizedBox(height: AsgSpacing.md),
                            ...diffs.ambits.map((a) {
                              final delta = a.delta;
                              final baseScore = baseScoresById[a.ambitId];
                              final compScore = comparedScoresById[a.ambitId];
                              final hasValidOperands =
                                  baseScore != null &&
                                  isValidAsgScore(baseScore) &&
                                  compScore != null &&
                                  isValidAsgScore(compScore);
                              final hasDelta =
                                  hasValidOperands &&
                                  delta != null &&
                                  delta.isFinite;
                              final isZero = hasDelta && delta.abs() < 1e-9;
                              final isPos = hasDelta && delta > 0 && !isZero;
                              return Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AsgSpacing.sm,
                                ),
                                child: Wrap(
                                  spacing: AsgSpacing.sm,
                                  runSpacing: 4,
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          a.ambitName,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                          ),
                                        ),
                                        Text(
                                          'Base: ${_formatCompactScore(baseScore)} · Comparada: ${_formatCompactScore(compScore)}',
                                          style: const TextStyle(
                                            color: AsgColors.textMuted,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                    _DeltaBadge(
                                      label:
                                          !hasDelta
                                              ? 'N/D'
                                              : isZero
                                              ? '0.0 pts (sin variación)'
                                              : _formatDeltaPoints(delta),
                                      hasValidDelta: hasDelta,
                                      isZero: isZero,
                                      isPositive: isPos,
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    )
                  else
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AsgSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AsgSectionHeader(
                              title: 'Puntuaciones individuales por ámbito',
                              subtitle:
                                  'No se calculan diferencias entre metodologías incompatibles.',
                            ),
                            const SizedBox(height: AsgSpacing.sm),
                            ...baseEval.ambits.map(
                              (a) => Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AsgSpacing.xs,
                                ),
                                child: Text(
                                  'Base · ${a.ambitName}: ${_formatScoreOutOfTen(a.score)}',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            ),
                            if (comparedEval.ambits.isNotEmpty)
                              const Divider(height: AsgSpacing.md),
                            ...comparedEval.ambits.map(
                              (a) => Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AsgSpacing.xs,
                                ),
                                child: Text(
                                  'Comparada · ${a.ambitName}: ${_formatScoreOutOfTen(a.score)}',
                                  style: const TextStyle(fontSize: 13),
                                ),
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
      ],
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
      child: Padding(
        padding: const EdgeInsets.all(AsgSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              roleLabel,
              style: const TextStyle(
                color: AsgColors.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              DateFormat('dd/MM/yyyy').format(summary.date),
              style: const TextStyle(
                color: AsgColors.brandPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Global: ${_formatScoreOutOfTen(summary.globalScore)}',
              style: const TextStyle(
                color: AsgColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (summary.methodologyVersion.trim().isNotEmpty)
              Text(
                'Metodología ${summary.methodologyVersion}',
                style: const TextStyle(
                  color: AsgColors.textMuted,
                  fontSize: 12,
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
    final header = _buildTabPageHeader(
      eyebrow: 'BENCHMARKING SECTORIAL',
      icon: Icons.leaderboard_outlined,
      baseTitle: 'Benchmarking ASG',
      companyName: companyName,
      subtitle:
          'Comparación agregada frente a empresas comparables del mismo sector y tamaño.',
    );

    final ownResult = _resolveOwnEvaluation();
    if (ownResult == null) {
      if ((latestResultAsync.isLoading && !latestResultAsync.hasValue) ||
          (historyAsync.isLoading && !historyAsync.hasValue)) {
        return ListView(
          padding: const EdgeInsets.all(AsgSpacing.lg),
          children: [
            header,
            const SizedBox(height: AsgSpacing.md),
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
          padding: const EdgeInsets.all(AsgSpacing.lg),
          children: [
            header,
            const SizedBox(height: AsgSpacing.md),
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
        padding: const EdgeInsets.all(AsgSpacing.lg),
        children: [
          header,
          const SizedBox(height: AsgSpacing.md),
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
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              header,
              const SizedBox(height: AsgSpacing.md),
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
            onAction: () => ref.invalidate(benchmarkProvider(methodologyId)),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(AsgSpacing.lg),
          children: [
            header,
            const SizedBox(height: AsgSpacing.md),
            stateWidget,
          ],
        );
      },
      data: (benchmark) {
        if (benchmark == null || !benchmark.available) {
          return ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              header,
              const SizedBox(height: AsgSpacing.md),
              const AsgUiState(
                type: AsgUiStateType.empty,
                title: 'Muestra insuficiente para benchmarking',
                message:
                    'Se requieren al menos 5 empresas comparables en el mismo sector y tamaño.',
              ),
            ],
          );
        }

        final isMatchingMethodology =
            ownResult.methodologyId == benchmark.methodologyId;
        final comparableCompanyResult =
            isMatchingMethodology ? ownResult : null;
        final ownScoresById = <int, double?>{
          for (final a
              in comparableCompanyResult?.ambits ?? const <ResultAmbit>[])
            a.ambitId: a.score,
        };
        final methLabel =
            comparableCompanyResult?.methodologyVersion?.trim().isNotEmpty ==
                    true
                ? 'Metodología ${comparableCompanyResult!.methodologyVersion}'
                : 'Metodología #${benchmark.methodologyId}';

        return ListView(
          padding: const EdgeInsets.all(AsgSpacing.lg),
          children: [
            header,
            const SizedBox(height: AsgSpacing.md),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AsgSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Promedio global del grupo comparable',
                      style: TextStyle(
                        color: AsgColors.textMuted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: AsgSpacing.lg,
                      runSpacing: AsgSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _formatScoreOutOfTen(benchmark.globalAverage),
                          style: const TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Tu empresa: ${_formatScoreOutOfTen(comparableCompanyResult?.globalScore)}',
                          style: const TextStyle(
                            color: AsgColors.textSecondary,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AsgSpacing.sm),
                    Text(
                      '$methLabel · Grupo comparable: mismo sector y tamaño (mínimo contractual de 5 empresas; datos agregados anónimos).',
                      style: const TextStyle(
                        color: AsgColors.textMuted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                    if (comparableCompanyResult != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Evaluación propia comparada: ${DateFormat('dd/MM/yyyy').format(comparableCompanyResult.date)} (#${comparableCompanyResult.evaluationId})',
                        style: const TextStyle(
                          color: AsgColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 4),
                      const Text(
                        'Puntuación propia comparable no disponible para la metodología del benchmark.',
                        style: TextStyle(
                          color: AsgColors.warning,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AsgSpacing.md),
            BenchmarkComparisonChartCard(
              benchmark: benchmark,
              companyResult: comparableCompanyResult,
            ),
            const SizedBox(height: AsgSpacing.md),
            ...benchmark.ambits.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: AsgSpacing.sm),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AsgSpacing.md),
                    child: Wrap(
                      spacing: AsgSpacing.md,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              backgroundColor: AsgColors.surfaceBlue,
                              child: Text(
                                item.letter,
                                style: const TextStyle(
                                  color: AsgColors.brandPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: AsgSpacing.sm),
                            Flexible(
                              child: Text(
                                item.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'Grupo: ${_formatScoreOutOfTen(item.average)}',
                              style: const TextStyle(
                                color: AsgColors.brandPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            Text(
                              'Tu empresa: ${_formatScoreOutOfTen(ownScoresById[item.ambitId])}',
                              style: const TextStyle(
                                color: AsgColors.textSecondary,
                                fontWeight: FontWeight.w600,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
