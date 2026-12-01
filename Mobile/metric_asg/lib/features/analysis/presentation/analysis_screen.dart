import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/asg_app_bar.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../evidence/models/evaluation_evidence.dart';
import '../data/analysis_repository.dart';
import '../models/evaluation_result.dart';

class AnalysisScreen extends ConsumerStatefulWidget {
  const AnalysisScreen({super.key});

  @override
  ConsumerState<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends ConsumerState<AnalysisScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _downloadingPdf = false;
  int? _downloadingEvidenceId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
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

  @override
  Widget build(BuildContext context) {
    final companyState = ref.watch(companyContextProvider);
    final resultAsync = ref.watch(latestAnalysisResultProvider);

    return Scaffold(
      appBar: const AsgAppBar(),
      body: SafeArea(
        child:
            companyState.selectedCompanyId == null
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
                        labelColor: AsgColors.brandPrimary,
                        unselectedLabelColor: AsgColors.textMuted,
                        indicatorColor: AsgColors.brandPrimary,
                        tabs: const [
                          Tab(text: 'Resultados'),
                          Tab(text: 'Evolución'),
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
                            downloadingPdf: _downloadingPdf,
                            downloadingEvidenceId: _downloadingEvidenceId,
                            onRetry:
                                () => ref.invalidate(
                                  latestAnalysisResultProvider,
                                ),
                            onDownloadPdf: _downloadPdf,
                            onOpenEvidence: _openEvidence,
                          ),
                          const _HistoryTab(),
                          _BenchmarkTab(
                            methodologyId:
                                resultAsync.valueOrNull?.methodologyId,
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

class _ResultsTab extends ConsumerWidget {
  const _ResultsTab({
    required this.resultAsync,
    required this.downloadingPdf,
    required this.downloadingEvidenceId,
    required this.onRetry,
    required this.onDownloadPdf,
    required this.onOpenEvidence,
  });

  final AsyncValue<EvaluationResult?> resultAsync;
  final bool downloadingPdf;
  final int? downloadingEvidenceId;
  final VoidCallback onRetry;
  final ValueChanged<int> onDownloadPdf;
  final void Function(int evaluationId, EvaluationEvidence evidence)
  onOpenEvidence;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () => ref.refresh(latestAnalysisResultProvider.future),
      child: resultAsync.when(
        loading:
            () => ListView(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              children: const [
                AsgUiState(
                  type: AsgUiStateType.loading,
                  title: 'Cargando resultados ASG...',
                ),
              ],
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
                      'Completa un autodiagnóstico ASG para consultar resultados, recomendaciones por ámbito y reporte PDF.',
                ),
              ],
            );
          }

          final evidencesAsync = ref.watch(
            evaluationEvidencesReadOnlyProvider(result.evaluationId),
          );

          return ListView(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AsgSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Puntuación global',
                                  style: TextStyle(
                                    color: AsgColors.textMuted,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${result.globalScore.toStringAsFixed(1)} / 10',
                                  style: const TextStyle(
                                    color: AsgColors.brandPrimary,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (result.globalMaturityLevel.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AsgSpacing.md,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: parseAsgColor(
                                  result.globalMaturityColor,
                                ).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(
                                  AsgRadii.pill,
                                ),
                              ),
                              child: Text(
                                result.globalMaturityLevel,
                                style: TextStyle(
                                  color: parseAsgColor(
                                    result.globalMaturityColor,
                                  ),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: AsgSpacing.sm),
                      Text(
                        'Periodo: ${formatEvaluationPeriod(result.date)}',
                        style: const TextStyle(
                          color: AsgColors.textMuted,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: AsgSpacing.md),
                      OutlinedButton.icon(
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
                                  ),
                                )
                                : const Icon(Icons.picture_as_pdf_outlined),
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
              const SizedBox(height: AsgSpacing.lg),
              const Text(
                'Detalle y recomendaciones por ámbito',
                style: TextStyle(
                  color: AsgColors.brandPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AsgSpacing.sm),
              ...result.ambits.map(
                (ambit) => Padding(
                  padding: const EdgeInsets.only(bottom: AsgSpacing.md),
                  child: _AmbitAnalysisCard(ambit: ambit),
                ),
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
                          fontWeight: FontWeight.w700,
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

class _AmbitAnalysisCard extends StatelessWidget {
  const _AmbitAnalysisCard({required this.ambit});

  final ResultAmbit ambit;

  @override
  Widget build(BuildContext context) {
    final ambitColor = parseAsgColor(ambit.color);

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
            style: TextStyle(color: ambitColor, fontWeight: FontWeight.w800),
          ),
        ),
        title: Text(
          ambit.ambitName,
          style: const TextStyle(
            color: AsgColors.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
        subtitle: Text(
          '${ambit.score.toStringAsFixed(1)} / 10 · ${ambit.maturityLevel}',
          style: const TextStyle(color: AsgColors.textMuted, fontSize: 13),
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
  const _HistoryTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(historicalDashboardProvider);

    return historyAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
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

        final ordered = items.reversed.toList();
        return ListView.separated(
          padding: const EdgeInsets.all(AsgSpacing.lg),
          itemCount: ordered.length,
          separatorBuilder: (_, __) => const SizedBox(height: AsgSpacing.md),
          itemBuilder: (context, index) {
            final item = ordered[index];
            final delta = item.globalDelta;
            final deltaText =
                delta == null
                    ? null
                    : '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)} pts';

            return Card(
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
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (item.methodologyVersion != null)
                          Text(
                            'Metodología ${item.methodologyVersion}',
                            style: const TextStyle(
                              color: AsgColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        const Spacer(),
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
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _BenchmarkTab extends ConsumerWidget {
  const _BenchmarkTab({required this.methodologyId});

  final int? methodologyId;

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
      loading: () => const Center(child: CircularProgressIndicator()),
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
          return const Padding(
            padding: EdgeInsets.all(AsgSpacing.lg),
            child: AsgUiState(
              type: AsgUiStateType.empty,
              title: 'Muestra insuficiente para benchmarking',
              message:
                  'Se requieren al menos 5 empresas comparables en el mismo sector y tamaño.',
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
                    const SizedBox(height: 4),
                    Text(
                      benchmark.globalAverage != null
                          ? '${benchmark.globalAverage!.toStringAsFixed(1)} / 10'
                          : '—',
                      style: const TextStyle(
                        color: AsgColors.brandPrimary,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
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
