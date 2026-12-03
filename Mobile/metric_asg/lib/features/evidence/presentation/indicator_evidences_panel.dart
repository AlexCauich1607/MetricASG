import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme/asg_tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/session/auth_state.dart';
import '../../../core/session/company_context.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/asg_design_system.dart';
import '../../../core/widgets/asg_ui_state.dart';
import '../data/camera_capture_service.dart';
import '../data/evidence_repository.dart';
import '../models/evaluation_evidence.dart';

class _EvidenceOpContext {
  const _EvidenceOpContext({
    required this.opId,
    required this.evaluationId,
    required this.indicatorId,
    required this.userId,
    required this.authGeneration,
  });

  final int opId;
  final int evaluationId;
  final int indicatorId;
  final int? userId;
  final int authGeneration;
}

class IndicatorEvidencesPanel extends ConsumerStatefulWidget {
  const IndicatorEvidencesPanel({
    super.key,
    required this.evaluationId,
    required this.indicatorId,
    required this.canEdit,
    required this.onOperationPendingChanged,
    this.ambitIndex = 0,
    this.questionIndex = 0,
  });

  final int? evaluationId;
  final int indicatorId;
  final bool canEdit;
  final ValueChanged<bool> onOperationPendingChanged;
  final int ambitIndex;
  final int questionIndex;

  @override
  ConsumerState<IndicatorEvidencesPanel> createState() =>
      _IndicatorEvidencesPanelState();
}

class _IndicatorEvidencesPanelState
    extends ConsumerState<IndicatorEvidencesPanel> {
  bool _expanded = false;
  bool _loading = false;
  String? _loadError;
  List<EvaluationEvidence> _evidences = const [];

  EvidenceType _selectedTextType = EvidenceType.comment;
  final _textController = TextEditingController();
  bool _pickingMedia = false;
  bool _savingText = false;
  bool _uploadingFile = false;
  double? _uploadProgress;
  int? _deletingId;
  bool _confirmingDelete = false;
  int? _downloadingId;
  String? _actionError;

  CancelToken? _loadCancelToken;
  int _loadVersion = 0;
  int _writeEpoch = 0;
  int _writeOpSeq = 0;
  int? _activeWriteOpId;

  bool get _isBusy =>
      _pickingMedia || _savingText || _uploadingFile || _deletingId != null;

  _EvidenceOpContext _captureOpContext(int evaluationId) {
    return _EvidenceOpContext(
      opId: ++_writeOpSeq,
      evaluationId: evaluationId,
      indicatorId: widget.indicatorId,
      userId: ref.read(authStateProvider).user?.id,
      authGeneration: ref.read(apiClientProvider).authGeneration,
    );
  }

  bool _matchesOpContext(_EvidenceOpContext ctx) {
    if (!mounted) return false;
    return widget.evaluationId == ctx.evaluationId &&
        widget.indicatorId == ctx.indicatorId &&
        ref.read(authStateProvider).user?.id == ctx.userId &&
        ref.read(apiClientProvider).authGeneration == ctx.authGeneration;
  }

  void _releaseWriteIfActive(int opId, {String? actionError}) {
    if (!mounted || _activeWriteOpId != opId) return;
    _setBusy(() {
      _activeWriteOpId = null;
      _pickingMedia = false;
      _savingText = false;
      _uploadingFile = false;
      _uploadProgress = null;
      _deletingId = null;
      if (actionError != null) {
        _actionError = actionError;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _loadEvidences();
  }

  @override
  void didUpdateWidget(covariant IndicatorEvidencesPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedTarget =
        oldWidget.evaluationId != widget.evaluationId ||
        oldWidget.indicatorId != widget.indicatorId;
    if (changedTarget) {
      final wasBusy = _isBusy;
      _cancelPendingLoad();
      _activeWriteOpId = null;
      _pickingMedia = false;
      _savingText = false;
      _uploadingFile = false;
      _uploadProgress = null;
      _deletingId = null;
      _downloadingId = null;
      _expanded = false;
      _actionError = null;
      _textController.clear();
      if (wasBusy) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            widget.onOperationPendingChanged(_isBusy);
          }
        });
      }
      _loadEvidences();
    } else if (oldWidget.canEdit && !widget.canEdit) {
      _actionError = null;
    }
  }

  @override
  void dispose() {
    _cancelPendingLoad();
    _activeWriteOpId = null;
    _textController.dispose();
    super.dispose();
  }

  void _cancelPendingLoad() {
    _loadVersion++;
    _loadCancelToken?.cancel('Indicator changed');
    _loadCancelToken = null;
  }

  void _setBusy(void Function() mutate) {
    setState(mutate);
    widget.onOperationPendingChanged(_isBusy);
  }

  Future<void> _loadEvidences({bool isPostWriteReconcile = false}) async {
    final evaluationId = widget.evaluationId;
    final indicatorId = widget.indicatorId;
    if (evaluationId == null) {
      setState(() {
        _evidences = const [];
        _loading = false;
        _loadError = null;
      });
      return;
    }

    final version = ++_loadVersion;
    final writeEpoch = _writeEpoch;
    final token = CancelToken();
    _loadCancelToken = token;

    if (!isPostWriteReconcile) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }

    try {
      final list = await ref
          .read(evidenceRepositoryProvider)
          .listEvidences(
            evaluationId,
            indicatorId: indicatorId,
            cancelToken: token,
          );
      if (!mounted ||
          version != _loadVersion ||
          writeEpoch != _writeEpoch ||
          widget.evaluationId != evaluationId ||
          widget.indicatorId != indicatorId) {
        return;
      }
      setState(() {
        _evidences = list;
        _loading = false;
        _loadError = null;
      });
    } on ApiException catch (e) {
      if (!mounted || version != _loadVersion || e.isCancelled) return;
      if (!isPostWriteReconcile) {
        setState(() {
          _loading = false;
          _loadError = e.message;
        });
      }
    }
  }

  void _reconcileConcurrentLoadAfterWrite() {
    if (!_loading) return;
    _cancelPendingLoad();
    setState(() {
      _loading = false;
    });
    _loadEvidences(isPostWriteReconcile: true);
  }

  Future<void> _submitTextEvidence() async {
    final evaluationId = widget.evaluationId;
    if (!widget.canEdit || evaluationId == null || _isBusy) return;
    if (_evidences.length >= EvidenceValidator.maxEvidencesPerIndicator) {
      setState(() {
        _actionError =
            'Se alcanzó el límite de ${EvidenceValidator.maxEvidencesPerIndicator} evidencias por indicador.';
      });
      return;
    }

    final raw = _textController.text;
    final validationError =
        _selectedTextType == EvidenceType.comment
            ? EvidenceValidator.validateComment(raw)
            : EvidenceValidator.validateHttpsUrl(raw);
    if (validationError != null) {
      setState(() => _actionError = validationError);
      return;
    }

    final ctx = _captureOpContext(evaluationId);
    _setBusy(() {
      _activeWriteOpId = ctx.opId;
      _savingText = true;
      _actionError = null;
    });

    try {
      final created = await ref
          .read(evidenceRepositoryProvider)
          .createTextEvidence(
            evaluationId: ctx.evaluationId,
            indicatorId: ctx.indicatorId,
            type: _selectedTextType,
            content: raw,
          );
      if (!mounted || _activeWriteOpId != ctx.opId) return;
      if (!_matchesOpContext(ctx)) {
        _releaseWriteIfActive(ctx.opId);
        return;
      }
      _textController.clear();
      _writeEpoch++;
      _setBusy(() {
        _activeWriteOpId = null;
        _savingText = false;
        if (_evidences.every((e) => e.id != created.id)) {
          _evidences = [..._evidences, created];
        }
      });
      _reconcileConcurrentLoadAfterWrite();
    } on ApiException catch (e) {
      if (!mounted || _activeWriteOpId != ctx.opId) return;
      _releaseWriteIfActive(
        ctx.opId,
        actionError: _matchesOpContext(ctx) ? e.message : null,
      );
    } catch (_) {
      _releaseWriteIfActive(ctx.opId);
    }
  }

  Future<void> _pickAndUploadFile() async {
    final evaluationId = widget.evaluationId;
    if (!widget.canEdit || evaluationId == null || _isBusy) return;
    if (_evidences.length >= EvidenceValidator.maxEvidencesPerIndicator) {
      setState(() {
        _actionError =
            'Se alcanzó el límite de ${EvidenceValidator.maxEvidencesPerIndicator} evidencias por indicador.';
      });
      return;
    }

    final ctx = _captureOpContext(evaluationId);
    _setBusy(() {
      _activeWriteOpId = ctx.opId;
      _pickingMedia = true;
      _actionError = null;
    });

    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg'],
      );
      if (!mounted || _activeWriteOpId != ctx.opId) return;
      if (!_matchesOpContext(ctx) || !widget.canEdit) {
        _releaseWriteIfActive(ctx.opId);
        return;
      }
      if (picked == null || picked.files.isEmpty) {
        _releaseWriteIfActive(ctx.opId);
        return;
      }

      final file = picked.files.first;
      final path = file.path;
      if (path == null) {
        _releaseWriteIfActive(
          ctx.opId,
          actionError: 'No fue posible acceder al archivo.',
        );
        return;
      }

      final validationError = EvidenceValidator.validateFileMetadata(
        filename: file.name,
        sizeBytes: file.size,
      );
      if (validationError != null) {
        _releaseWriteIfActive(ctx.opId, actionError: validationError);
        return;
      }

      await _uploadSelectedPath(ctx: ctx, path: path, filename: file.name);
    } catch (_) {
      _releaseWriteIfActive(ctx.opId);
    }
  }

  Future<void> _pickAndUploadImage(ImageSource source) async {
    final evaluationId = widget.evaluationId;
    if (!widget.canEdit || evaluationId == null || _isBusy) return;
    if (_evidences.length >= EvidenceValidator.maxEvidencesPerIndicator) {
      setState(() {
        _actionError =
            'Se alcanzó el límite de ${EvidenceValidator.maxEvidencesPerIndicator} evidencias por indicador.';
      });
      return;
    }

    final ctx = _captureOpContext(evaluationId);
    final captureStore = ref.read(pendingCameraCaptureStoreProvider);
    final picker = ref.read(imagePickerGatewayProvider);

    _setBusy(() {
      _activeWriteOpId = ctx.opId;
      _pickingMedia = true;
      _actionError = null;
    });

    try {
      if (source == ImageSource.camera) {
        final userId = ctx.userId;
        final companyId = ref.read(companyContextProvider).selectedCompanyId;
        if (userId != null && companyId != null) {
          await captureStore.save(
            PendingCameraCapture(
              userId: userId,
              companyId: companyId,
              evaluationId: ctx.evaluationId,
              indicatorId: ctx.indicatorId,
              ambitIndex: widget.ambitIndex,
              questionIndex: widget.questionIndex,
              createdAt: DateTime.now().toUtc(),
            ),
          );
        }
      }

      if (!mounted ||
          _activeWriteOpId != ctx.opId ||
          !_matchesOpContext(ctx) ||
          !widget.canEdit) {
        _releaseWriteIfActive(ctx.opId);
        return;
      }

      final image = await picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 2400,
        maxHeight: 2400,
      );

      if (source == ImageSource.camera &&
          mounted &&
          _activeWriteOpId == ctx.opId &&
          _matchesOpContext(ctx)) {
        await captureStore.clear();
      }

      if (!mounted || _activeWriteOpId != ctx.opId) return;
      if (!_matchesOpContext(ctx) || !widget.canEdit) {
        _releaseWriteIfActive(ctx.opId);
        return;
      }
      if (image == null) {
        _releaseWriteIfActive(ctx.opId);
        return;
      }

      final bytesLength = await image.length();
      if (!mounted || _activeWriteOpId != ctx.opId) return;
      if (!_matchesOpContext(ctx) || !widget.canEdit) {
        _releaseWriteIfActive(ctx.opId);
        return;
      }
      final validationError = EvidenceValidator.validateFileMetadata(
        filename: image.name,
        sizeBytes: bytesLength,
      );
      if (validationError != null) {
        _releaseWriteIfActive(ctx.opId, actionError: validationError);
        return;
      }

      await _uploadSelectedPath(
        ctx: ctx,
        path: image.path,
        filename: image.name,
      );
    } catch (_) {
      _releaseWriteIfActive(ctx.opId);
    }
  }

  Future<void> _uploadSelectedPath({
    required _EvidenceOpContext ctx,
    required String path,
    required String filename,
  }) async {
    if (!mounted || _activeWriteOpId != ctx.opId || !_matchesOpContext(ctx)) {
      _releaseWriteIfActive(ctx.opId);
      return;
    }
    _setBusy(() {
      _pickingMedia = false;
      _uploadingFile = true;
      _uploadProgress = 0;
      _actionError = null;
    });

    try {
      final created = await ref
          .read(evidenceRepositoryProvider)
          .uploadFileEvidence(
            evaluationId: ctx.evaluationId,
            indicatorId: ctx.indicatorId,
            filePath: path,
            fileName: filename,
            onProgress: (sent, total) {
              if (!mounted ||
                  _activeWriteOpId != ctx.opId ||
                  !_matchesOpContext(ctx) ||
                  total <= 0) {
                return;
              }
              setState(() {
                _uploadProgress = sent / total;
              });
            },
          );
      if (!mounted || _activeWriteOpId != ctx.opId) return;
      if (!_matchesOpContext(ctx)) {
        _releaseWriteIfActive(ctx.opId);
        return;
      }
      _writeEpoch++;
      _setBusy(() {
        _activeWriteOpId = null;
        _uploadingFile = false;
        _uploadProgress = null;
        if (_evidences.every((e) => e.id != created.id)) {
          _evidences = [..._evidences, created];
        }
      });
      _reconcileConcurrentLoadAfterWrite();
    } on ApiException catch (e) {
      if (!mounted || _activeWriteOpId != ctx.opId) return;
      _releaseWriteIfActive(
        ctx.opId,
        actionError: _matchesOpContext(ctx) ? e.message : null,
      );
    } catch (_) {
      _releaseWriteIfActive(ctx.opId);
    }
  }

  Future<void> _deleteEvidence(EvaluationEvidence evidence) async {
    final evaluationId = widget.evaluationId;
    if (!widget.canEdit ||
        evaluationId == null ||
        _isBusy ||
        _confirmingDelete) {
      return;
    }

    final ctx = _captureOpContext(evaluationId);
    _confirmingDelete = true;
    bool? confirmed;
    try {
      confirmed = await showAppFormDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder:
            (dialogContext) => AppFormDialog(
              title: 'Eliminar evidencia',
              subtitle: 'Esta acción quitará la evidencia del indicador.',
              icon: Icons.delete_outline_rounded,
              iconColor: AsgColors.error,
              maxWidth: AppFormDialog.confirmationMaxWidth,
              content: const Text(
                '¿Deseas eliminar esta evidencia?',
                style: AsgTypography.bodyPrimary,
              ),
              actions: [
                OutlinedButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AsgColors.error,
                  ),
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('Eliminar'),
                ),
              ],
            ),
      );
    } finally {
      _confirmingDelete = false;
    }

    if (confirmed != true ||
        !mounted ||
        !_matchesOpContext(ctx) ||
        !widget.canEdit ||
        _isBusy) {
      return;
    }

    _setBusy(() {
      _activeWriteOpId = ctx.opId;
      _deletingId = evidence.id;
      _actionError = null;
    });

    try {
      await ref
          .read(evidenceRepositoryProvider)
          .deleteEvidence(
            evaluationId: ctx.evaluationId,
            evidenceId: evidence.id,
          );
      if (!mounted || _activeWriteOpId != ctx.opId) return;
      if (!_matchesOpContext(ctx)) {
        _releaseWriteIfActive(ctx.opId);
        return;
      }
      _writeEpoch++;
      _setBusy(() {
        _activeWriteOpId = null;
        _deletingId = null;
        _evidences = _evidences.where((e) => e.id != evidence.id).toList();
      });
      _reconcileConcurrentLoadAfterWrite();
    } on ApiException catch (e) {
      if (!mounted || _activeWriteOpId != ctx.opId) return;
      _releaseWriteIfActive(
        ctx.opId,
        actionError: _matchesOpContext(ctx) ? e.message : null,
      );
    } catch (_) {
      _releaseWriteIfActive(ctx.opId);
    }
  }

  Future<void> _openEvidence(EvaluationEvidence evidence) async {
    if (evidence.type == EvidenceType.url && evidence.content != null) {
      final uri = Uri.tryParse(evidence.content!);
      if (uri != null && uri.scheme == 'https') {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return;
    }

    if (evidence.type == EvidenceType.file && widget.evaluationId != null) {
      setState(() {
        _downloadingId = evidence.id;
        _actionError = null;
      });
      try {
        final file = await ref
            .read(evidenceRepositoryProvider)
            .downloadEvidenceToTemp(
              evaluationId: widget.evaluationId!,
              evidence: evidence,
            );
        if (!mounted) return;
        setState(() => _downloadingId = null);
        await OpenFilex.open(file.path);
      } on ApiException catch (e) {
        if (!mounted) return;
        setState(() {
          _downloadingId = null;
          _actionError = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(recoveredEvidenceTickProvider(widget.indicatorId), (
      previous,
      next,
    ) {
      if (previous != next && mounted) {
        _loadEvidences();
      }
    });

    final count = _evidences.length;
    final hasKnownCount =
        widget.evaluationId != null && !_loading && _loadError == null;
    final canAddMore =
        widget.canEdit &&
        count < EvidenceValidator.maxEvidencesPerIndicator &&
        !_loading &&
        _loadError == null;

    return Container(
      decoration: buildAsgCardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _EvidencePanelHeader(
              expanded: _expanded,
              busy: _isBusy,
              canEdit: widget.canEdit,
              count: count,
              hasKnownCount: hasKnownCount,
              onToggle: () => setState(() => _expanded = !_expanded),
            ),
            if (_expanded) ...[
              const Divider(height: 1, color: AsgColors.divider),
              Padding(
                padding: const EdgeInsets.all(AsgSpacing.lg),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isWidePanel = constraints.maxWidth >= 520;
                    final textScale = MediaQuery.textScalerOf(context).scale(1);
                    final useCompactActions = !isWidePanel || textScale >= 1.3;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildEvidencesContent(
                          count: count,
                          useCompactActions: useCompactActions,
                        ),
                        if (_actionError != null) ...[
                          const SizedBox(height: AsgSpacing.md),
                          _EvidenceActionErrorBanner(message: _actionError!),
                        ],
                        if (_uploadingFile) ...[
                          const SizedBox(height: AsgSpacing.md),
                          _EvidenceUploadProgressCard(
                            progress: _uploadProgress,
                          ),
                        ],
                        if (canAddMore) ...[
                          const SizedBox(height: AsgSpacing.lg),
                          _buildAddEvidenceSection(
                            isWidePanel: isWidePanel,
                            textScale: textScale,
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEvidencesContent({
    required int count,
    required bool useCompactActions,
  }) {
    if (_loading) {
      return Semantics(
        liveRegion: true,
        label: 'Cargando evidencias del indicador',
        child: AsgSkeletonList(itemCount: 2),
      );
    }

    if (_loadError != null) {
      return AsgUiState(
        type: AsgUiStateType.error,
        title: 'No se pudieron cargar las evidencias',
        message: _loadError!,
        actionLabel: 'Reintentar',
        onAction: _loadEvidences,
      );
    }

    if (_evidences.isEmpty) {
      return const AsgUiState(
        type: AsgUiStateType.empty,
        title: 'Sin evidencias adjuntas',
        message: 'No hay evidencias registradas en este indicador.',
        icon: Icons.folder_open_rounded,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AsgSectionHeader(
          title: 'Evidencias adjuntas',
          subtitle:
              '$count de ${EvidenceValidator.maxEvidencesPerIndicator} '
              'registradas',
        ),
        const SizedBox(height: AsgSpacing.sm),
        ..._evidences.map(
          (evidence) => Padding(
            padding: const EdgeInsets.only(bottom: AsgSpacing.sm),
            child: _EvidenceItemCard(
              evidence: evidence,
              canEdit: widget.canEdit,
              isBusy: _isBusy,
              isDownloading: _downloadingId == evidence.id,
              isDeleting: _deletingId == evidence.id,
              useCompactActions: useCompactActions,
              onOpen:
                  evidence.type != EvidenceType.comment
                      ? () => _openEvidence(evidence)
                      : null,
              onDelete: widget.canEdit ? () => _deleteEvidence(evidence) : null,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAddEvidenceSection({
    required bool isWidePanel,
    required double textScale,
  }) {
    final isComment = _selectedTextType == EvidenceType.comment;
    final maxLength =
        isComment
            ? EvidenceValidator.maxCommentLength
            : EvidenceValidator.maxUrlLength;
    final stackControls = !isWidePanel || textScale >= 1.3;

    final typeSelector = SegmentedButton<EvidenceType>(
      style: SegmentedButton.styleFrom(
        minimumSize: const Size(
          AsgInteraction.minTouchTarget,
          AsgInteraction.minTouchTarget,
        ),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      segments: const [
        ButtonSegment(
          value: EvidenceType.comment,
          label: Text('Nota'),
          icon: Icon(Icons.comment_outlined, size: 16),
        ),
        ButtonSegment(
          value: EvidenceType.url,
          label: Text('Enlace'),
          icon: Icon(Icons.link_rounded, size: 16),
        ),
      ],
      selected: {_selectedTextType},
      onSelectionChanged:
          _isBusy
              ? null
              : (selection) {
                setState(() {
                  _selectedTextType = selection.first;
                  _actionError = null;
                });
              },
    );

    final submitTextButton = ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AsgInteraction.minTouchTarget,
      ),
      child: FilledButton.icon(
        onPressed: _isBusy ? null : _submitTextEvidence,
        icon:
            _savingText
                ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AsgColors.textInverse,
                  ),
                )
                : Icon(
                  isComment
                      ? Icons.add_comment_outlined
                      : Icons.add_link_rounded,
                  size: 18,
                ),
        label: Text(
          _savingText
              ? 'Guardando...'
              : 'Agregar ${_selectedTextType.label.toLowerCase()}',
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(AsgSpacing.lg),
      decoration: BoxDecoration(
        color: AsgColors.surfaceDefault,
        borderRadius: BorderRadius.circular(AsgRadii.card),
        border: Border.all(color: AsgColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AsgSectionHeader(
            title: 'Agregar nueva evidencia',
            subtitle:
                'Registra comentarios, enlaces HTTPS o archivos de respaldo.',
          ),
          const SizedBox(height: AsgSpacing.md),
          if (stackControls)
            typeSelector
          else
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: typeSelector,
            ),
          const SizedBox(height: AsgSpacing.md),
          AsgTextField(
            controller: _textController,
            enabled: !_isBusy,
            label: isComment ? 'Comentario de evidencia' : 'URL HTTPS',
            labelIcon: isComment ? Icons.comment_outlined : Icons.link_rounded,
            hintText:
                isComment
                    ? 'Describe el respaldo o hallazgo del indicador'
                    : 'https://...',
            keyboardType:
                isComment ? TextInputType.multiline : TextInputType.url,
            minLines: isComment ? 2 : 1,
            maxLines: isComment ? 4 : 2,
          ),
          const SizedBox(height: AsgSpacing.xs),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _textController,
            builder: (context, value, _) {
              final length = value.text.trim().length;
              final exceedsLimit = length > maxLength;
              return Text(
                '$length / $maxLength caracteres',
                textAlign: TextAlign.end,
                style: AsgTypography.metadata.copyWith(
                  color: exceedsLimit ? AsgColors.error : AsgColors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              );
            },
          ),
          const SizedBox(height: AsgSpacing.sm),
          if (stackControls)
            submitTextButton
          else
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: submitTextButton,
            ),
          const SizedBox(height: AsgSpacing.md),
          const Divider(height: 1, color: AsgColors.divider),
          const SizedBox(height: AsgSpacing.md),
          const Text(
            'Adjuntar archivo o fotografía',
            style: TextStyle(
              color: AsgColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AsgSpacing.xs),
          const Text(
            'Formatos permitidos: PDF, PNG, JPG, JPEG · Máximo 10 MiB',
            style: AsgTypography.metadata,
          ),
          const SizedBox(height: AsgSpacing.sm),
          Wrap(
            spacing: AsgSpacing.sm,
            runSpacing: AsgSpacing.sm,
            children: [
              _EvidenceSourceButton(
                icon: Icons.upload_file_rounded,
                label: 'Archivo PDF/Img',
                onPressed: _isBusy ? null : _pickAndUploadFile,
              ),
              _EvidenceSourceButton(
                icon: Icons.photo_camera_outlined,
                label: 'Cámara',
                onPressed:
                    _isBusy
                        ? null
                        : () => _pickAndUploadImage(ImageSource.camera),
              ),
              _EvidenceSourceButton(
                icon: Icons.photo_library_outlined,
                label: 'Galería',
                onPressed:
                    _isBusy
                        ? null
                        : () => _pickAndUploadImage(ImageSource.gallery),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EvidencePanelHeader extends StatelessWidget {
  const _EvidencePanelHeader({
    required this.expanded,
    required this.busy,
    required this.canEdit,
    required this.count,
    required this.hasKnownCount,
    required this.onToggle,
  });

  final bool expanded;
  final bool busy;
  final bool canEdit;
  final int count;
  final bool hasKnownCount;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final subtitle =
        canEdit
            ? 'PDF, PNG, JPG (máx. 10 MiB), enlace HTTPS o comentario'
            : 'La edición de evidencias no está disponible en el estado actual.';

    return Semantics(
      button: true,
      expanded: expanded,
      enabled: !busy,
      label:
          hasKnownCount
              ? 'Evidencias ($count de ${EvidenceValidator.maxEvidencesPerIndicator}). $subtitle'
              : 'Evidencias. $subtitle',
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: AsgInteraction.minTouchTarget,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AsgRadii.card),
          onTap: busy ? null : onToggle,
          child: Padding(
            padding: const EdgeInsets.all(AsgSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AsgIconTile(
                  icon: Icons.attach_file_rounded,
                  color: AsgColors.brandPrimary,
                  backgroundColor: AsgColors.surfaceTintBlue,
                ),
                const SizedBox(width: AsgSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AsgSpacing.sm,
                        runSpacing: AsgSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Evidencias',
                            style: AsgTypography.section.copyWith(fontSize: 16),
                          ),
                          if (hasKnownCount)
                            _EvidenceCountBadge(
                              count: count,
                              max: EvidenceValidator.maxEvidencesPerIndicator,
                            ),
                        ],
                      ),
                      const SizedBox(height: AsgSpacing.xs),
                      Text(subtitle, style: AsgTypography.metadata),
                    ],
                  ),
                ),
                const SizedBox(width: AsgSpacing.sm),
                Padding(
                  padding: const EdgeInsets.only(top: AsgSpacing.xs),
                  child: Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: AsgColors.iconMuted,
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

class _EvidenceCountBadge extends StatelessWidget {
  const _EvidenceCountBadge({required this.count, required this.max});

  final int count;
  final int max;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AsgSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: AsgColors.surfaceTintBlue,
        borderRadius: BorderRadius.circular(AsgRadii.pill),
        border: Border.all(color: AsgColors.borderBlueSubtle),
      ),
      child: Text(
        '$count / $max',
        style: const TextStyle(
          color: AsgColors.brandPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _EvidenceItemCard extends StatelessWidget {
  const _EvidenceItemCard({
    required this.evidence,
    required this.canEdit,
    required this.isBusy,
    required this.isDownloading,
    required this.isDeleting,
    required this.useCompactActions,
    this.onOpen,
    this.onDelete,
  });

  final EvaluationEvidence evidence;
  final bool canEdit;
  final bool isBusy;
  final bool isDownloading;
  final bool isDeleting;
  final bool useCompactActions;
  final VoidCallback? onOpen;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color) = switch (evidence.type) {
      EvidenceType.comment => (Icons.comment_outlined, AsgColors.brandPrimary),
      EvidenceType.url => (Icons.link_rounded, AsgColors.focus),
      EvidenceType.file => (
        Icons.description_outlined,
        AsgColors.actionSuccess,
      ),
    };

    final metadataParts = <String>[
      if (evidence.fileSize != null && evidence.fileSize! > 0)
        _formatBytes(evidence.fileSize!),
      if (evidence.mimeType != null && evidence.mimeType!.trim().isNotEmpty)
        evidence.mimeType!.trim(),
    ];

    final actions = <Widget>[
      if (onOpen != null)
        IconButton(
          tooltip: 'Abrir',
          constraints: const BoxConstraints(
            minWidth: AsgInteraction.minTouchTarget,
            minHeight: AsgInteraction.minTouchTarget,
          ),
          onPressed: isDownloading ? null : onOpen,
          icon:
              isDownloading
                  ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                  : const Icon(
                    Icons.open_in_new_rounded,
                    color: AsgColors.brandPrimary,
                  ),
        ),
      if (canEdit && onDelete != null)
        IconButton(
          tooltip: 'Eliminar',
          constraints: const BoxConstraints(
            minWidth: AsgInteraction.minTouchTarget,
            minHeight: AsgInteraction.minTouchTarget,
          ),
          onPressed: isBusy ? null : onDelete,
          icon:
              isDeleting
                  ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                  : const Icon(
                    Icons.delete_outline_rounded,
                    color: AsgColors.error,
                  ),
        ),
    ];

    return Container(
      padding: const EdgeInsets.all(AsgSpacing.md),
      decoration: BoxDecoration(
        color: AsgColors.surfaceTintBlue,
        borderRadius: BorderRadius.circular(AsgRadii.md),
        border: Border.all(color: AsgColors.borderBlueSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AsgIconTile(
                icon: icon,
                color: color,
                backgroundColor: AsgColors.surfaceDefault,
                surfaceColor: AsgColors.surfaceTintBlue,
                containerSize: 40,
                iconSize: 20,
              ),
              const SizedBox(width: AsgSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _EvidenceTypeBadge(
                      icon: icon,
                      label: evidence.type.label,
                      color: color,
                    ),
                    const SizedBox(height: AsgSpacing.xs),
                    Text(
                      evidence.displayTitle,
                      style: AsgTypography.bodySecondary.copyWith(
                        color: AsgColors.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (metadataParts.isNotEmpty) ...[
                      const SizedBox(height: AsgSpacing.xs),
                      Text(
                        metadataParts.join(' · '),
                        style: AsgTypography.metadata,
                      ),
                    ],
                  ],
                ),
              ),
              if (!useCompactActions && actions.isNotEmpty) ...[
                const SizedBox(width: AsgSpacing.xs),
                Row(mainAxisSize: MainAxisSize.min, children: actions),
              ],
            ],
          ),
          if (useCompactActions && actions.isNotEmpty) ...[
            const SizedBox(height: AsgSpacing.xs),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AsgSpacing.xs,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).round()} KiB';
    }
    return '$bytes B';
  }
}

class _EvidenceTypeBadge extends StatelessWidget {
  const _EvidenceTypeBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final resolved = resolveAccessibleForegroundColor(
      preferred: color,
      background: AsgColors.surfaceDefault,
      baseCanvas: AsgColors.surfaceTintBlue,
    );
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AsgSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: AsgColors.surfaceDefault,
        borderRadius: BorderRadius.circular(AsgRadii.pill),
        border: Border.all(color: AsgColors.borderBlueSubtle),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AsgSpacing.xs,
        runSpacing: 2,
        children: [
          Icon(icon, size: 13, color: resolved),
          Text(
            label,
            style: TextStyle(
              color: resolved,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _EvidenceActionErrorBanner extends StatelessWidget {
  const _EvidenceActionErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(AsgSpacing.md),
        decoration: BoxDecoration(
          color: AsgColors.errorSurface,
          borderRadius: BorderRadius.circular(AsgRadii.md),
          border: Border.all(color: AsgColors.error.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: AsgColors.error,
              size: 18,
            ),
            const SizedBox(width: AsgSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: AsgColors.error,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EvidenceUploadProgressCard extends StatelessWidget {
  const _EvidenceUploadProgressCard({required this.progress});

  final double? progress;

  @override
  Widget build(BuildContext context) {
    final hasRealProgress = progress != null && progress! > 0;
    final label =
        hasRealProgress
            ? 'Subiendo archivo... ${(progress! * 100).round().clamp(1, 100)}%'
            : 'Subiendo archivo...';
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(AsgSpacing.md),
        decoration: BoxDecoration(
          color: AsgColors.surfaceTintBlue,
          borderRadius: BorderRadius.circular(AsgRadii.md),
          border: Border.all(color: AsgColors.borderBlueSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinearProgressIndicator(value: hasRealProgress ? progress : null),
            const SizedBox(height: AsgSpacing.sm),
            Text(
              label,
              style: AsgTypography.metadata.copyWith(
                color: AsgColors.brandPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EvidenceSourceButton extends StatelessWidget {
  const _EvidenceSourceButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AsgInteraction.minTouchTarget,
      ),
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(label),
      ),
    );
  }
}
