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
import '../data/camera_capture_service.dart';
import '../data/evidence_repository.dart';
import '../models/evaluation_evidence.dart';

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
  bool _savingText = false;
  bool _uploadingFile = false;
  double? _uploadProgress;
  int? _deletingId;
  int? _downloadingId;
  String? _actionError;

  CancelToken? _loadCancelToken;
  int _requestVersion = 0;

  bool get _isBusy => _savingText || _uploadingFile || _deletingId != null;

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
      _cancelPendingLoad();
      _expanded = false;
      _actionError = null;
      _textController.clear();
      _loadEvidences();
    } else if (oldWidget.canEdit && !widget.canEdit) {
      _actionError = null;
    }
  }

  @override
  void dispose() {
    _cancelPendingLoad();
    _textController.dispose();
    super.dispose();
  }

  void _cancelPendingLoad() {
    _requestVersion++;
    _loadCancelToken?.cancel('Indicator changed');
    _loadCancelToken = null;
  }

  void _setBusy(void Function() mutate) {
    setState(mutate);
    widget.onOperationPendingChanged(_isBusy);
  }

  Future<void> _loadEvidences() async {
    final evaluationId = widget.evaluationId;
    if (evaluationId == null) {
      setState(() {
        _evidences = const [];
        _loading = false;
        _loadError = null;
      });
      return;
    }

    final version = ++_requestVersion;
    final token = CancelToken();
    _loadCancelToken = token;

    setState(() {
      _loading = true;
      _loadError = null;
    });

    try {
      final list = await ref
          .read(evidenceRepositoryProvider)
          .listEvidences(
            evaluationId,
            indicatorId: widget.indicatorId,
            cancelToken: token,
          );
      if (!mounted || version != _requestVersion) return;
      setState(() {
        _evidences = list;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || version != _requestVersion || e.isCancelled) return;
      setState(() {
        _loading = false;
        _loadError = e.message;
      });
    }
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

    final version = _requestVersion;
    _setBusy(() {
      _savingText = true;
      _actionError = null;
    });

    try {
      final created = await ref
          .read(evidenceRepositoryProvider)
          .createTextEvidence(
            evaluationId: evaluationId,
            indicatorId: widget.indicatorId,
            type: _selectedTextType,
            content: raw,
          );
      if (!mounted || version != _requestVersion) return;
      _textController.clear();
      _setBusy(() {
        _savingText = false;
        _evidences = [..._evidences, created];
      });
    } on ApiException catch (e) {
      if (!mounted || version != _requestVersion) return;
      _setBusy(() {
        _savingText = false;
        _actionError = e.message;
      });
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

    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg'],
    );
    if (picked == null || picked.files.isEmpty) return;

    final file = picked.files.first;
    final path = file.path;
    if (path == null) {
      setState(() => _actionError = 'No fue posible acceder al archivo.');
      return;
    }

    final validationError = EvidenceValidator.validateFileMetadata(
      filename: file.name,
      sizeBytes: file.size,
    );
    if (validationError != null) {
      setState(() => _actionError = validationError);
      return;
    }

    await _uploadSelectedPath(
      evaluationId: evaluationId,
      path: path,
      filename: file.name,
    );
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

    final captureStore = ref.read(pendingCameraCaptureStoreProvider);
    final picker = ref.read(imagePickerGatewayProvider);

    if (source == ImageSource.camera) {
      final userId = ref.read(authStateProvider).user?.id;
      final companyId = ref.read(companyContextProvider).selectedCompanyId;
      if (userId != null && companyId != null) {
        await captureStore.save(
          PendingCameraCapture(
            userId: userId,
            companyId: companyId,
            evaluationId: evaluationId,
            indicatorId: widget.indicatorId,
            ambitIndex: widget.ambitIndex,
            questionIndex: widget.questionIndex,
            createdAt: DateTime.now().toUtc(),
          ),
        );
      }
    }

    final image = await picker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 2400,
      maxHeight: 2400,
    );

    if (source == ImageSource.camera) {
      await captureStore.clear();
    }

    if (image == null || !mounted) return;

    final bytesLength = await image.length();
    if (!mounted) return;
    final validationError = EvidenceValidator.validateFileMetadata(
      filename: image.name,
      sizeBytes: bytesLength,
    );
    if (validationError != null) {
      setState(() => _actionError = validationError);
      return;
    }

    await _uploadSelectedPath(
      evaluationId: evaluationId,
      path: image.path,
      filename: image.name,
    );
  }

  Future<void> _uploadSelectedPath({
    required int evaluationId,
    required String path,
    required String filename,
  }) async {
    final version = _requestVersion;
    _setBusy(() {
      _uploadingFile = true;
      _uploadProgress = 0;
      _actionError = null;
    });

    try {
      final created = await ref
          .read(evidenceRepositoryProvider)
          .uploadFileEvidence(
            evaluationId: evaluationId,
            indicatorId: widget.indicatorId,
            filePath: path,
            fileName: filename,
            onProgress: (sent, total) {
              if (!mounted || version != _requestVersion || total <= 0) {
                return;
              }
              setState(() {
                _uploadProgress = sent / total;
              });
            },
          );
      if (!mounted || version != _requestVersion) return;
      _setBusy(() {
        _uploadingFile = false;
        _uploadProgress = null;
        _evidences = [..._evidences, created];
      });
    } on ApiException catch (e) {
      if (!mounted || version != _requestVersion) return;
      _setBusy(() {
        _uploadingFile = false;
        _uploadProgress = null;
        _actionError = e.message;
      });
    }
  }

  Future<void> _deleteEvidence(EvaluationEvidence evidence) async {
    final evaluationId = widget.evaluationId;
    if (!widget.canEdit || evaluationId == null || _isBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Eliminar evidencia'),
            content: const Text('¿Deseas eliminar esta evidencia?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Eliminar'),
              ),
            ],
          ),
    );
    if (confirmed != true) return;

    final version = _requestVersion;
    _setBusy(() {
      _deletingId = evidence.id;
      _actionError = null;
    });

    try {
      await ref
          .read(evidenceRepositoryProvider)
          .deleteEvidence(evaluationId: evaluationId, evidenceId: evidence.id);
      if (!mounted || version != _requestVersion) return;
      _setBusy(() {
        _deletingId = null;
        _evidences = _evidences.where((e) => e.id != evidence.id).toList();
      });
    } on ApiException catch (e) {
      if (!mounted || version != _requestVersion) return;
      _setBusy(() {
        _deletingId = null;
        _actionError = e.message;
      });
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
    final canAddMore =
        widget.canEdit &&
        count < EvidenceValidator.maxEvidencesPerIndicator &&
        !_loading &&
        _loadError == null;

    return Card(
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(AsgRadii.card),
            onTap:
                _isBusy ? null : () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              child: Row(
                children: [
                  const Icon(
                    Icons.attach_file_rounded,
                    color: AsgColors.brandPrimary,
                  ),
                  const SizedBox(width: AsgSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Evidencias ($count / ${EvidenceValidator.maxEvidencesPerIndicator})',
                          style: const TextStyle(
                            color: AsgColors.brandPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          widget.canEdit
                              ? 'PDF, PNG, JPG (máx. 10 MB), enlace HTTPS o comentario'
                              : 'Guarda una respuesta para adjuntar evidencias',
                          style: const TextStyle(
                            color: AsgColors.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: AsgColors.textMuted,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.all(AsgSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_loading)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(AsgSpacing.md),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else if (_loadError != null)
                    Column(
                      children: [
                        Text(
                          _loadError!,
                          style: const TextStyle(color: AsgColors.error),
                        ),
                        TextButton(
                          onPressed: _loadEvidences,
                          child: const Text('Reintentar'),
                        ),
                      ],
                    )
                  else if (_evidences.isEmpty)
                    const Text(
                      'No hay evidencias registradas en este indicador.',
                      style: TextStyle(
                        color: AsgColors.textMuted,
                        fontSize: 13,
                      ),
                    )
                  else ...[
                    const Text(
                      'Evidencias adjuntas',
                      style: TextStyle(
                        color: AsgColors.brandPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AsgSpacing.xs),
                    ..._evidences.map(
                      (evidence) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(switch (evidence.type) {
                          EvidenceType.comment => Icons.comment_outlined,
                          EvidenceType.url => Icons.link_rounded,
                          EvidenceType.file => Icons.description_outlined,
                        }, color: AsgColors.brandPrimary),
                        title: Text(
                          evidence.displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14),
                        ),
                        subtitle: Text(
                          evidence.type.label,
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (evidence.type != EvidenceType.comment)
                              IconButton(
                                tooltip: 'Abrir',
                                onPressed:
                                    _downloadingId == evidence.id
                                        ? null
                                        : () => _openEvidence(evidence),
                                icon:
                                    _downloadingId == evidence.id
                                        ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                        : const Icon(Icons.open_in_new_rounded),
                              ),
                            if (widget.canEdit)
                              IconButton(
                                tooltip: 'Eliminar',
                                onPressed:
                                    _isBusy
                                        ? null
                                        : () => _deleteEvidence(evidence),
                                icon:
                                    _deletingId == evidence.id
                                        ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                        : const Icon(
                                          Icons.delete_outline_rounded,
                                          color: AsgColors.error,
                                        ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (_actionError != null) ...[
                    const SizedBox(height: AsgSpacing.sm),
                    Text(
                      _actionError!,
                      style: const TextStyle(
                        color: AsgColors.error,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (_uploadingFile) ...[
                    const SizedBox(height: AsgSpacing.sm),
                    LinearProgressIndicator(value: _uploadProgress),
                    const SizedBox(height: 4),
                    const Text(
                      'Subiendo archivo...',
                      style: TextStyle(
                        color: AsgColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  if (canAddMore) ...[
                    const SizedBox(height: AsgSpacing.md),
                    const Divider(),
                    const SizedBox(height: AsgSpacing.md),
                    const Text(
                      'Agregar nueva evidencia',
                      style: TextStyle(
                        color: AsgColors.brandPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AsgSpacing.sm),
                    SegmentedButton<EvidenceType>(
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
                    ),
                    const SizedBox(height: AsgSpacing.sm),
                    TextField(
                      controller: _textController,
                      enabled: !_isBusy,
                      maxLines:
                          _selectedTextType == EvidenceType.comment ? 3 : 1,
                      decoration: InputDecoration(
                        labelText:
                            _selectedTextType == EvidenceType.comment
                                ? 'Comentario de evidencia'
                                : 'URL HTTPS (https://...)',
                      ),
                    ),
                    const SizedBox(height: AsgSpacing.sm),
                    OutlinedButton(
                      onPressed: _isBusy ? null : _submitTextEvidence,
                      child: Text(
                        _savingText
                            ? 'Guardando...'
                            : 'Agregar ${_selectedTextType.label.toLowerCase()}',
                      ),
                    ),
                    const SizedBox(height: AsgSpacing.md),
                    Wrap(
                      spacing: AsgSpacing.sm,
                      runSpacing: AsgSpacing.sm,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _isBusy ? null : _pickAndUploadFile,
                          icon: const Icon(Icons.upload_file_rounded, size: 18),
                          label: const Text('Archivo PDF/Img'),
                        ),
                        OutlinedButton.icon(
                          onPressed:
                              _isBusy
                                  ? null
                                  : () =>
                                      _pickAndUploadImage(ImageSource.camera),
                          icon: const Icon(
                            Icons.photo_camera_outlined,
                            size: 18,
                          ),
                          label: const Text('Cámara'),
                        ),
                        OutlinedButton.icon(
                          onPressed:
                              _isBusy
                                  ? null
                                  : () =>
                                      _pickAndUploadImage(ImageSource.gallery),
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 18,
                          ),
                          label: const Text('Galería'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
