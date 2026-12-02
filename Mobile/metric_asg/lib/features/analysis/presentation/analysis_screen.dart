import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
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

class AnalysisScreen extends ConsumerStatefulWidget {
  const AnalysisScreen({super.key});

  @override
  ConsumerState<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends ConsumerState<AnalysisScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  int? _lastCompanyId;
  int? _selectedEvaluationId;
  bool _downloadingPdf = false;
  int? _downloadingEvidenceId;
  bool _loadingAiExplanation = false;
  AiExplanationResult? _aiExplanation;
  String? _aiExplanationError;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _downloadPdf(int evaluationId) async {
    if (_downloadingPdf) return;
    setState(() => _downloadingPdf = true);
    try {
      final file = await ref
          .read(analysisRepositoryProvider)
          .downloadCorporateReportPdf(evaluationId);
      if (!mounted) return;
      setState(() => _downloadingPdf = false);
      await OpenFilex.open(file.path);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _downloadingPdf = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _openEvidence(
    int evaluationId,
    EvaluationEvidence evidence,
  ) async {
    if (evidence.type == EvidenceType.url && evidence.content != null) {
      final uri = Uri.tryParse(evidence.content!);
      if (uri != null && uri.scheme == 'https') {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return;
    }

    if (evidence.type == EvidenceType.file) {
      setState(() => _downloadingEvidenceId = evidence.id);
      try {
        final file = await ref
            .read(analysisRepositoryProvider)
            .evidenceRepository
            .downloadEvidenceToTemp(
              evaluationId: evaluationId,
              evidence: evidence,
            );
        if (!mounted) return;
        setState(() => _downloadingEvidenceId = null);
        await OpenFilex.open(file.path);
      } on ApiException catch (e) {
        if (!mounted) return;
        setState(() => _downloadingEvidenceId = null);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _generateAiExplanation(int evaluationId) async {
    if (_loadingAiExplanation) return;
    setState(() {
      _loadingAiExplanation = true;
      _aiExplanationError = null;
    });
    try {
      final result = await ref
          .read(analysisRepositoryProvider)
          .generateAiExplanation(evaluationId);
      if (!mounted) return;
      setState(() {
        _loadingAiExplanation = false;
        _aiExplanation = result;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingAiExplanation = false;
        _aiExplanationError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingAiExplanation = false;
        _aiExplanationError =
            'El análisis ejecutivo por IA no está disponible en este momento.';
      });
    }
  }

  void _selectEvaluation(int? evalId) {
    setState(() {
      _selectedEvaluationId = evalId;
      _aiExplanation = null;
      _aiExplanationError = null;
    });
    _tabController.animateTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final companyState = ref.watch(companyContextProvider);
    final companyId = companyState.selectedCompanyId;
    if (_lastCompanyId != companyId) {
      _lastCompanyId = companyId;
      _selectedEvaluationId = null;
      _aiExplanation = null;
      _aiExplanationError = null;
    }

    final resultAsync =
        _selectedEvaluationId != null
            ? ref.watch(evaluationResultByIdProvider(_selectedEvaluationId!))
            : ref.watch(latestAnalysisResultProvider);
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
                              onOpenEvaluation:
                                  (evalId) => _selectEvaluation(evalId),
                            ),
                            _CompareTab(
                              historyItems:
                                  historyAsync.valueOrNull ?? const [],
                            ),
                            _BenchmarkTab(
                              companyResult: resultAsync.valueOrNull,
                              methodologyId:
                                  resultAsync.valueOrNull?.methodologyId,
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
              children: const [AsgSkeletonList(itemCount: 4)],
            ),
        error:
            (err, _) => ListView(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              children: [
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
              children: const [
                AsgUiState(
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
          final sortedAmbits = [...result.ambits]
            ..sort((a, b) => b.score.compareTo(a.score));
          final highest = sortedAmbits.isNotEmpty ? sortedAmbits.first : null;
          final lowest = sortedAmbits.length > 1 ? sortedAmbits.last : null;

          final historyNewestFirst = historyItems.reversed.toList();

          return ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              if (historyNewestFirst.length > 1) ...[
                DropdownButtonFormField<int?>(
                  value:
                      historyNewestFirst.any(
                            (e) => e.evaluationId == result.evaluationId,
                          )
                          ? result.evaluationId
                          : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Evaluación consultada',
                  ),
                  items:
                      historyNewestFirst
                          .map(
                            (item) => DropdownMenuItem<int?>(
                              value: item.evaluationId,
                              child: Text(
                                '${DateFormat('dd/MM/yyyy').format(item.date)} · ${item.globalScore.toStringAsFixed(1)}/10',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                  onChanged: (value) => onSelectEvaluation(value),
                ),
                const SizedBox(height: AsgSpacing.md),
              ],
              AsgGlobalHeroCard(
                result: result,
                periodLabel: 'Periodo: ${formatEvaluationPeriod(result.date)}',
                trailingAction: Wrap(
                  spacing: AsgSpacing.sm,
                  runSpacing: AsgSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(AsgRadii.pill),
                      ),
                      child: Text(
                        '${result.globalScore.toStringAsFixed(1)} / 10',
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
                        minimumSize: const Size(0, 40),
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
              if (highest != null || lowest != null) ...[
                Wrap(
                  spacing: AsgSpacing.md,
                  runSpacing: AsgSpacing.sm,
                  children: [
                    if (highest != null)
                      _HighlightPill(
                        label: 'Mayor fortaleza',
                        value:
                            '${highest.ambitName} (${highest.score.toStringAsFixed(1)}/10)',
                        color: AsgColors.success,
                        bgColor: AsgColors.successSurface,
                        icon: Icons.trending_up_rounded,
                      ),
                    if (lowest != null)
                      _HighlightPill(
                        label: 'Oportunidad prioritaria',
                        value:
                            '${lowest.ambitName} (${lowest.score.toStringAsFixed(1)}/10)',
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
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AsgSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Evidencias adjuntas',
                        style: TextStyle(
                          color: AsgColors.brandPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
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
                          return Column(
                            children:
                                evidences
                                    .map(
                                      (ev) => ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        leading: Icon(switch (ev.type) {
                                          EvidenceType.comment =>
                                            Icons.comment_outlined,
                                          EvidenceType.url =>
                                            Icons.link_rounded,
                                          EvidenceType.file =>
                                            Icons.description_outlined,
                                        }, color: AsgColors.brandPrimary),
                                        title: Text(
                                          ev.displayTitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 14),
                                        ),
                                        subtitle: Text(ev.type.label),
                                        trailing:
                                            ev.type == EvidenceType.comment
                                                ? null
                                                : IconButton(
                                                  tooltip: 'Abrir',
                                                  onPressed:
                                                      downloadingEvidenceId ==
                                                              ev.id
                                                          ? null
                                                          : () => onOpenEvidence(
                                                            result.evaluationId,
                                                            ev,
                                                          ),
                                                  icon:
                                                      downloadingEvidenceId ==
                                                              ev.id
                                                          ? const SizedBox(
                                                            width: 18,
                                                            height: 18,
                                                            child:
                                                                CircularProgressIndicator(
                                                                  strokeWidth:
                                                                      2,
                                                                ),
                                                          )
                                                          : const Icon(
                                                            Icons
                                                                .open_in_new_rounded,
                                                          ),
                                                ),
                                      ),
                                    )
                                    .toList(),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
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
        title: Row(
          children: [
            Expanded(
              child: Text(
                ambit.ambitName,
                style: const TextStyle(
                  color: AsgColors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
            Text(
              '${ambit.score.toStringAsFixed(1)}/10',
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
              label: ambit.maturityLevel,
              colorHex: ambit.maturityColor,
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
              padding: const EdgeInsets.only(bottom: AsgSpacing.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      comp.name,
                      style: const TextStyle(
                        color: AsgColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    comp.score != null
                        ? '${comp.score!.toStringAsFixed(1)}/10'
                        : '—',
                    style: const TextStyle(
                      color: AsgColors.brandPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab({required this.onOpenEvaluation});

  final ValueChanged<int> onOpenEvaluation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(historicalDashboardProvider);

    return historyAsync.when(
      loading:
          () => const Padding(
            padding: EdgeInsets.all(AsgSpacing.lg),
            child: AsgSkeletonList(itemCount: 3),
          ),
      error:
          (err, _) => Padding(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: AsgUiState(
              type: AsgUiStateType.error,
              title: 'Error al cargar historial',
              message: err.toString(),
              actionLabel: 'Reintentar',
              onAction: () => ref.invalidate(historicalDashboardProvider),
            ),
          ),
      data: (items) {
        if (items.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(AsgSpacing.lg),
            child: AsgUiState(
              type: AsgUiStateType.empty,
              title: 'Sin historial disponible',
              message:
                  'Necesitas al menos una evaluación completada para consultar la evolución.',
            ),
          );
        }

        final newestFirst = items.reversed.toList();
        return ListView(
          padding: const EdgeInsets.all(AsgSpacing.lg),
          children: [
            HistoryEvolutionChartCard(chronologicalItems: items),
            const SizedBox(height: AsgSpacing.lg),
            const AsgSectionHeader(
              title: 'Historial de evaluaciones',
              subtitle:
                  'Variación respecto a la evaluación previa calculada sobre valores exactos.',
            ),
            const SizedBox(height: AsgSpacing.sm),
            ...newestFirst.map((item) {
              final delta = item.globalDelta;
              final deltaText =
                  delta == null
                      ? null
                      : '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)} pts';

              return Padding(
                padding: const EdgeInsets.only(bottom: AsgSpacing.md),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AsgSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              DateFormat('dd/MM/yyyy').format(item.date),
                              style: const TextStyle(
                                color: AsgColors.brandPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              '${item.globalScore.toStringAsFixed(1)} / 10',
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
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (item.methodologyVersion != null)
                              Text(
                                'Metodología ${item.methodologyVersion}',
                                style: const TextStyle(
                                  color: AsgColors.textMuted,
                                  fontSize: 12,
                                ),
                              ),
                            if (delta != null && deltaText != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      delta >= 0
                                          ? AsgColors.successSurface
                                          : AsgColors.errorSurface,
                                  borderRadius: BorderRadius.circular(
                                    AsgRadii.pill,
                                  ),
                                ),
                                child: Text(
                                  deltaText,
                                  style: TextStyle(
                                    color:
                                        delta >= 0
                                            ? AsgColors.success
                                            : AsgColors.error,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (item.ambits.isNotEmpty) ...[
                          const SizedBox(height: AsgSpacing.sm),
                          Wrap(
                            spacing: AsgSpacing.sm,
                            runSpacing: 4,
                            children:
                                item.ambits
                                    .map(
                                      (a) => Chip(
                                        label: Text(
                                          '${a.ambitName ?? 'Ámbito ${a.ambitId}'}: ${a.score.toStringAsFixed(1)}',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    )
                                    .toList(),
                          ),
                        ],
                        const SizedBox(height: AsgSpacing.xs),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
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

class _CompareTab extends ConsumerStatefulWidget {
  const _CompareTab({required this.historyItems});

  final List<HistoryEvaluationItem> historyItems;

  @override
  ConsumerState<_CompareTab> createState() => _CompareTabState();
}

class _CompareTabState extends ConsumerState<_CompareTab> {
  int? _eval1Id;
  int? _eval2Id;

  @override
  Widget build(BuildContext context) {
    final ordered = widget.historyItems.reversed.toList();
    if (ordered.length < 2) {
      return const Padding(
        padding: EdgeInsets.all(AsgSpacing.lg),
        child: AsgUiState(
          type: AsgUiStateType.empty,
          icon: Icons.compare_arrows_rounded,
          title: 'Comparación no disponible',
          message:
              'Necesitas al menos 2 evaluaciones completadas para comparar ciclos entre sí.',
        ),
      );
    }

    final firstId =
        ordered.any((e) => e.evaluationId == _eval1Id)
            ? _eval1Id!
            : ordered[1].evaluationId;
    final secondId =
        ordered.any((e) => e.evaluationId == _eval2Id)
            ? _eval2Id!
            : ordered[0].evaluationId;

    final compareAsync =
        firstId != secondId
            ? ref.watch(evaluationComparisonProvider((firstId, secondId)))
            : const AsyncData<EvaluationComparisonResult?>(null);

    return ListView(
      padding: const EdgeInsets.all(AsgSpacing.lg),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Seleccionar evaluaciones a comparar',
                  style: TextStyle(
                    color: AsgColors.brandPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: AsgSpacing.md),
                DropdownButtonFormField<int>(
                  value: firstId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Evaluación base',
                  ),
                  items:
                      ordered
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.evaluationId,
                              child: Text(
                                '${DateFormat('dd/MM/yyyy').format(e.date)} · ${e.globalScore.toStringAsFixed(1)}/10',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                  onChanged: (v) => setState(() => _eval1Id = v),
                ),
                const SizedBox(height: AsgSpacing.md),
                DropdownButtonFormField<int>(
                  value: secondId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Evaluación comparada',
                  ),
                  items:
                      ordered
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.evaluationId,
                              child: Text(
                                '${DateFormat('dd/MM/yyyy').format(e.date)} · ${e.globalScore.toStringAsFixed(1)}/10',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                  onChanged: (v) => setState(() => _eval2Id = v),
                ),
              ],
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
              if (data == null) return const SizedBox.shrink();
              final diffs = data.differences;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (data.warning != null && data.warning!.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(AsgSpacing.md),
                      decoration: BoxDecoration(
                        color: AsgColors.warningSurface,
                        borderRadius: BorderRadius.circular(AsgRadii.card),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: AsgColors.warning,
                          ),
                          const SizedBox(width: AsgSpacing.sm),
                          Expanded(
                            child: Text(
                              data.warning!,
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
                            const Text(
                              'Diferencia neta',
                              style: TextStyle(
                                color: AsgColors.brandPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: AsgSpacing.sm),
                            Text(
                              'Global: ${diffs.globalScoreDelta >= 0 ? '+' : ''}${diffs.globalScoreDelta.toStringAsFixed(1)} pts',
                              style: TextStyle(
                                color:
                                    diffs.globalScoreDelta >= 0
                                        ? AsgColors.success
                                        : AsgColors.error,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: AsgSpacing.md),
                            ...diffs.ambits.map(
                              (a) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: Text(
                                  a.ambitName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                trailing: Text(
                                  '${a.delta >= 0 ? '+' : ''}${a.delta.toStringAsFixed(1)} pts',
                                  style: TextStyle(
                                    color:
                                        a.delta >= 0
                                            ? AsgColors.success
                                            : AsgColors.error,
                                    fontWeight: FontWeight.w700,
                                  ),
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

class _BenchmarkTab extends ConsumerWidget {
  const _BenchmarkTab({
    required this.methodologyId,
    required this.companyResult,
  });

  final int? methodologyId;
  final EvaluationResult? companyResult;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (methodologyId == null) {
      return const Padding(
        padding: EdgeInsets.all(AsgSpacing.lg),
        child: AsgUiState(
          type: AsgUiStateType.empty,
          title: 'Benchmarking no disponible',
          message:
              'Completa una evaluación para comparar tu desempeño con el promedio agregado de tu sector y tamaño.',
        ),
      );
    }

    final benchmarkAsync = ref.watch(benchmarkProvider(methodologyId!));

    return benchmarkAsync.when(
      loading:
          () => const Padding(
            padding: EdgeInsets.all(AsgSpacing.lg),
            child: AsgSkeletonList(itemCount: 2),
          ),
      error:
          (err, _) => Padding(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: AsgUiState(
              type: AsgUiStateType.info,
              title: 'Benchmarking no disponible',
              message: err.toString(),
            ),
          ),
      data: (benchmark) {
        if (benchmark == null || !benchmark.available) {
          return const Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: EdgeInsets.all(AsgSpacing.lg),
              child: AsgUiState(
                type: AsgUiStateType.empty,
                title: 'Muestra insuficiente para benchmarking',
                message:
                    'Se requieren al menos 5 empresas comparables en el mismo sector y tamaño.',
              ),
            ),
          );
        }

        return ListView(
          padding: const EdgeInsets.all(AsgSpacing.lg),
          children: [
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
                          benchmark.globalAverage != null
                              ? '${benchmark.globalAverage!.toStringAsFixed(1)} / 10'
                              : '—',
                          style: const TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (companyResult != null)
                          Text(
                            'Tu empresa: ${companyResult!.globalScore.toStringAsFixed(1)} / 10',
                            style: const TextStyle(
                              color: AsgColors.textSecondary,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AsgSpacing.md),
            BenchmarkComparisonChartCard(
              benchmark: benchmark,
              companyResult: companyResult,
            ),
            const SizedBox(height: AsgSpacing.md),
            ...benchmark.ambits.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: AsgSpacing.sm),
                child: Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AsgColors.surfaceBlue,
                      child: Text(
                        item.letter,
                        style: const TextStyle(
                          color: AsgColors.brandPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    title: Text(
                      item.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    trailing: Text(
                      '${item.average.toStringAsFixed(1)} / 10',
                      style: const TextStyle(
                        color: AsgColors.brandPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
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
