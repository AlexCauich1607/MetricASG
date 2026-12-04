import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:metric_asg/app/theme/asg_theme.dart';
import 'package:metric_asg/app/theme/asg_tokens.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/network/api_exception.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/core/widgets/asg_design_system.dart';
import 'package:metric_asg/core/widgets/asg_ui_state.dart';
import 'package:metric_asg/features/evaluation/data/evaluation_repository.dart';
import 'package:metric_asg/features/evaluation/models/evaluation_models.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_controller.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_screen.dart';
import 'package:metric_asg/features/evidence/data/camera_capture_service.dart';
import 'package:metric_asg/features/evidence/data/evidence_repository.dart';
import 'package:metric_asg/features/evidence/models/evaluation_evidence.dart';
import 'package:metric_asg/features/evidence/presentation/indicator_evidences_panel.dart';

import '../fixtures/api_fixtures.dart';

class _EvidenceEvalGateway implements EvaluationGateway {
  _EvidenceEvalGateway({this.persistedDraft = true});

  final bool persistedDraft;

  @override
  Future<EvaluationDraft?> getDraft(
    int companyId, {
    CancelToken? cancelToken,
  }) async {
    if (!persistedDraft) return null;
    return EvaluationDraft(
      evaluationId: 77,
      status: 'DRAFT',
      responses: const [
        EvaluationDraftResponseItem(indicatorId: 101, indicatorAnswerId: 1001),
      ],
    );
  }

  @override
  Future<EvaluationStructure> getStructure({CancelToken? cancelToken}) async {
    return EvaluationStructure.fromJson(fixtureEvaluationStructureJson);
  }

  @override
  Future<EvaluationDraftSaveResult> saveDraft({
    required int companyId,
    required Map<int, int> responses,
  }) async {
    return const EvaluationDraftSaveResult(evaluationId: 77, status: 'DRAFT');
  }

  @override
  Future<EvaluationSubmitResult> submitEvaluation({
    required int companyId,
    required Map<int, int> responses,
  }) async {
    return const EvaluationSubmitResult(
      evaluationId: 77,
      globalScore: 9.0,
      globalMaturityLevelId: 2,
      status: 'COMPLETED',
    );
  }
}

class _FakeEvidenceRepository extends EvidenceRepository {
  _FakeEvidenceRepository({List<EvaluationEvidence>? initial})
    : _items = List<EvaluationEvidence>.from(initial ?? const []),
      super(_UnusedApiClient());

  final List<EvaluationEvidence> _items;
  int listCalls = 0;
  int createTextCalls = 0;
  int uploadCalls = 0;
  int deleteCalls = 0;

  int? lastEvaluationId;
  int? lastIndicatorId;
  EvidenceType? lastCreatedType;
  String? lastCreatedContent;
  String? lastUploadedFileName;
  int? lastDeletedEvidenceId;

  Completer<List<EvaluationEvidence>>? listCompleter;
  Completer<EvaluationEvidence>? createTextCompleter;
  Completer<EvaluationEvidence>? uploadCompleter;
  Completer<void>? deleteCompleter;

  Object? listError;
  Object? createTextError;
  Object? uploadError;
  Object? deleteError;

  int _nextId = 900;

  @override
  Future<List<EvaluationEvidence>> listEvidences(
    int evaluationId, {
    int? indicatorId,
    CancelToken? cancelToken,
  }) async {
    listCalls++;
    lastEvaluationId = evaluationId;
    lastIndicatorId = indicatorId;
    if (listCompleter != null) {
      return listCompleter!.future;
    }
    if (listError != null) {
      throw listError!;
    }
    return List<EvaluationEvidence>.from(_items);
  }

  @override
  Future<EvaluationEvidence> createTextEvidence({
    required int evaluationId,
    required int indicatorId,
    required EvidenceType type,
    required String content,
  }) async {
    createTextCalls++;
    lastEvaluationId = evaluationId;
    lastIndicatorId = indicatorId;
    lastCreatedType = type;
    lastCreatedContent = content;
    if (createTextCompleter != null) {
      return createTextCompleter!.future;
    }
    if (createTextError != null) {
      throw createTextError!;
    }
    final created = EvaluationEvidence(
      id: ++_nextId,
      evaluationId: evaluationId,
      indicatorId: indicatorId,
      type: type,
      content: content.trim(),
      createdAt: DateTime.utc(2026, 2, 1),
      updatedAt: DateTime.utc(2026, 2, 1),
    );
    _items.add(created);
    return created;
  }

  @override
  Future<EvaluationEvidence> uploadFileEvidence({
    required int evaluationId,
    required int indicatorId,
    required String filePath,
    required String fileName,
    ProgressCallback? onProgress,
  }) async {
    uploadCalls++;
    lastEvaluationId = evaluationId;
    lastIndicatorId = indicatorId;
    lastUploadedFileName = fileName;
    onProgress?.call(50, 100);
    if (uploadCompleter != null) {
      return uploadCompleter!.future;
    }
    if (uploadError != null) {
      throw uploadError!;
    }
    final created = EvaluationEvidence(
      id: ++_nextId,
      evaluationId: evaluationId,
      indicatorId: indicatorId,
      type: EvidenceType.file,
      originalFilename: fileName,
      mimeType: EvidenceValidator.resolveMimeForFilename(fileName),
      fileSize: 1024,
      createdAt: DateTime.utc(2026, 2, 1),
      updatedAt: DateTime.utc(2026, 2, 1),
    );
    _items.add(created);
    return created;
  }

  @override
  Future<void> deleteEvidence({
    required int evaluationId,
    required int evidenceId,
  }) async {
    deleteCalls++;
    lastEvaluationId = evaluationId;
    lastDeletedEvidenceId = evidenceId;
    if (deleteCompleter != null) {
      return deleteCompleter!.future;
    }
    if (deleteError != null) {
      throw deleteError!;
    }
    _items.removeWhere((item) => item.id == evidenceId);
  }
}

class _UnusedApiClient implements ApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeXFile extends XFile {
  _FakeXFile(super.path, {required String name, required int sizeBytes})
    : _name = name,
      _sizeBytes = sizeBytes;

  final String _name;
  final int _sizeBytes;

  @override
  String get name => _name;

  @override
  Future<int> length() async => _sizeBytes;
}

class _FakeImagePickerGateway implements ImagePickerGateway {
  XFile? nextFile;
  Completer<XFile?>? pickCompleter;
  ImageSource? lastSource;
  int pickCalls = 0;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    int? imageQuality,
    double? maxWidth,
    double? maxHeight,
  }) async {
    pickCalls++;
    lastSource = source;
    if (pickCompleter != null) {
      return pickCompleter!.future;
    }
    return nextFile;
  }

  @override
  Future<LostCameraImageResult> retrieveLostImage() async {
    return const LostCameraImageResult();
  }
}

class _FakePendingCameraCaptureStore extends PendingCameraCaptureStore {
  _FakePendingCameraCaptureStore(super.ref);

  final List<PendingCameraCapture> saved = [];
  PendingCameraCapture? current;
  Completer<void>? saveCompleter;
  int clearCalls = 0;

  @override
  Future<void> save(PendingCameraCapture capture) async {
    saved.add(capture);
    current = capture;
    if (saveCompleter != null) {
      await saveCompleter!.future;
    }
  }

  @override
  Future<void> clear() async {
    clearCalls++;
    current = null;
  }
}

class _TestAuthNotifier extends AuthStateNotifier {
  _TestAuthNotifier(super.ref) {
    state = const AuthState(
      status: AuthStatus.authenticated,
      user: StoredUserSummary(
        id: 42,
        name: 'Usuario Prueba',
        email: 'admin@metricasg.test',
        role: 'USER',
      ),
    );
  }

  void switchUser(int newId) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: StoredUserSummary(
        id: newId,
        name: 'Usuario $newId',
        email: 'user$newId@metricasg.test',
        role: 'USER',
      ),
    );
  }
}

class _TestCompanyNotifier extends CompanyContextNotifier {
  _TestCompanyNotifier(super.ref, CompanyContextState initial) {
    state = initial;
  }

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {}
}

List<EvaluationEvidence> _sampleRichEvidences() {
  return [
    EvaluationEvidence(
      id: 11,
      evaluationId: 77,
      indicatorId: 101,
      type: EvidenceType.comment,
      content:
          'Registro detallado de auditoría energética trimestral con seguimiento de consumo por planta y verificación documental.',
      createdAt: DateTime.utc(2026, 2, 1),
      updatedAt: DateTime.utc(2026, 2, 1),
    ),
    EvaluationEvidence(
      id: 12,
      evaluationId: 77,
      indicatorId: 101,
      type: EvidenceType.url,
      content:
          'https://portal.corporativo-sostenible.example.com/repositorio/esg/2026/energia/informe-verificado-anual',
      createdAt: DateTime.utc(2026, 2, 1),
      updatedAt: DateTime.utc(2026, 2, 1),
    ),
    EvaluationEvidence(
      id: 13,
      evaluationId: 77,
      indicatorId: 101,
      type: EvidenceType.file,
      originalFilename:
          'bitacora_consumo_energetico_planta_norte_2026_verificada.pdf',
      mimeType: 'application/pdf',
      fileSize: 1572864,
      createdAt: DateTime.utc(2026, 2, 1),
      updatedAt: DateTime.utc(2026, 2, 1),
    ),
  ];
}

Future<EvaluationController> _pumpEvaluationWithEvidences(
  WidgetTester tester, {
  required _FakeEvidenceRepository evidenceRepo,
  _EvidenceEvalGateway? evalGateway,
  _FakeImagePickerGateway? pickerGateway,
  _FakePendingCameraCaptureStore Function(Ref ref)? captureStoreBuilder,
  CompanyRole role = CompanyRole.asgManager,
  double textScale = 1.0,
  EdgeInsets viewInsets = EdgeInsets.zero,
  ValueNotifier<EdgeInsets>? viewInsetsListenable,
}) async {
  late EvaluationController controller;
  final gateway = evalGateway ?? _EvidenceEvalGateway();
  final membership = UserCompanyMembership(
    membershipId: 1,
    companyId: 10,
    companyName: 'Corporativo Industrial Sostenible S.A.',
    role: role,
    joinedAt: DateTime.utc(2026, 1, 1),
  );

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
        authStateProvider.overrideWith(_TestAuthNotifier.new),
        companyContextProvider.overrideWith(
          (ref) => _TestCompanyNotifier(
            ref,
            CompanyContextState(
              memberships: [membership],
              selectedCompanyId: 10,
            ),
          ),
        ),
        evaluationRepositoryProvider.overrideWithValue(gateway),
        evidenceRepositoryProvider.overrideWithValue(evidenceRepo),
        if (pickerGateway != null)
          imagePickerGatewayProvider.overrideWithValue(pickerGateway),
        if (captureStoreBuilder != null)
          pendingCameraCaptureStoreProvider.overrideWith(captureStoreBuilder),
        evaluationControllerProvider.overrideWith((ref) {
          controller = EvaluationController(
            gateway: gateway,
            companyId: 10,
            role: role,
            debounceDuration: const Duration(hours: 1),
          );
          controller.load();
          return controller;
        }),
      ],
      child: MaterialApp(
        theme: buildAsgTheme(),
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          if (viewInsetsListenable != null) {
            return ValueListenableBuilder<EdgeInsets>(
              valueListenable: viewInsetsListenable,
              builder:
                  (context, insets, _) => MediaQuery(
                    data: mq.copyWith(
                      textScaler: TextScaler.linear(textScale),
                      viewInsets: insets,
                    ),
                    child: child!,
                  ),
            );
          }
          return MediaQuery(
            data: mq.copyWith(
              textScaler: TextScaler.linear(textScale),
              viewInsets: viewInsets,
            ),
            child: child!,
          );
        },
        home: const EvaluationScreen(),
      ),
    ),
  );
  return controller;
}

Future<void> _expandEvidencesPanel(WidgetTester tester) async {
  final header = find.text('Evidencias');
  await tester.ensureVisible(header);
  await tester.pumpAndSettle();
  await tester.tap(header);
  await tester.pumpAndSettle();
}

void main() {
  group('M12.10.6 IndicatorEvidencesPanel responsive matrix (12 combinations)', () {
    const viewports = [
      (label: '320x640', size: Size(320, 640)),
      (label: '390x844', size: Size(390, 844)),
      (label: '753x1205', size: Size(753, 1205)),
      (label: '1205x753', size: Size(1205, 753)),
    ];
    const scales = [1.0, 1.3, 2.0];

    for (final vp in viewports) {
      for (final scale in scales) {
        testWidgets(
          'renders evidences, controls, >= 48 dp touch targets, and action at ${vp.label} ${scale}x',
          (tester) async {
            await tester.binding.setSurfaceSize(vp.size);
            addTearDown(() => tester.binding.setSurfaceSize(null));

            final repo = _FakeEvidenceRepository(
              initial: _sampleRichEvidences(),
            );
            await _pumpEvaluationWithEvidences(
              tester,
              evidenceRepo: repo,
              textScale: scale,
            );
            await tester.pumpAndSettle();

            await _expandEvidencesPanel(tester);

            // Verifica listado con comentario extenso, enlace extenso y archivo extenso.
            expect(find.text('Evidencias adjuntas'), findsOneWidget);
            expect(
              find.textContaining('Registro detallado de auditoría energética'),
              findsOneWidget,
            );
            expect(
              find.textContaining('https://portal.corporativo-sostenible'),
              findsOneWidget,
            );
            expect(
              find.textContaining('bitacora_consumo_energetico_planta_norte'),
              findsOneWidget,
            );
            expect(find.textContaining('1.5 MiB'), findsOneWidget);

            // Verifica encabezado >= 48 dp.
            final headerInkWell = find.ancestor(
              of: find.text('Evidencias'),
              matching: find.byType(InkWell),
            );
            final headerSize = tester.getSize(headerInkWell);
            expect(
              headerSize.width,
              greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            );
            expect(
              headerSize.height,
              greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            );

            // Verifica controles de apertura y eliminación >= 48 dp.
            final openButtons = find.byTooltip('Abrir');
            expect(openButtons, findsNWidgets(2));
            for (var i = 0; i < 2; i++) {
              final size = tester.getSize(openButtons.at(i));
              expect(
                size.width,
                greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
              );
              expect(
                size.height,
                greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
              );
            }

            final deleteButtons = find.byTooltip('Eliminar');
            expect(deleteButtons, findsNWidgets(3));
            final firstDeleteSize = tester.getSize(deleteButtons.first);
            expect(
              firstDeleteSize.width,
              greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            );
            expect(
              firstDeleteSize.height,
              greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            );

            // Desplaza al formulario y valida campo institucional + botones >= 48 dp.
            await tester.ensureVisible(find.byType(AsgTextField));
            await tester.pumpAndSettle();
            expect(find.text('0 / 2000 caracteres'), findsOneWidget);

            // Cambia de Nota a Enlace y comprueba tamaño >= 48 dp y efecto real.
            final segmentedSize = tester.getSize(
              find.byType(SegmentedButton<EvidenceType>),
            );
            expect(
              segmentedSize.width,
              greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            );
            expect(
              segmentedSize.height,
              greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
            );
            final linkSegment = find.text('Enlace');
            await tester.ensureVisible(linkSegment);
            await tester.pumpAndSettle();
            await tester.tap(linkSegment);
            await tester.pumpAndSettle();
            expect(find.text('URL HTTPS'), findsOneWidget);
            expect(find.text('0 / 2048 caracteres'), findsOneWidget);

            // Comprueba botones de acción >= 48 dp en ancho y alto.
            for (final label in const [
              'Agregar enlace https',
              'Archivo PDF/Img',
              'Cámara',
              'Galería',
            ]) {
              final finder = find.text(label);
              await tester.ensureVisible(finder);
              await tester.pumpAndSettle();
              final btn = find.ancestor(
                of: finder,
                matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
              );
              final btnSize = tester.getSize(btn);
              expect(
                btnSize.width,
                greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
                reason:
                    '$label width must be >= 48 dp at ${vp.label} ${scale}x',
              );
              expect(
                btnSize.height,
                greaterThanOrEqualTo(AsgInteraction.minTouchTarget),
                reason:
                    '$label height must be >= 48 dp at ${vp.label} ${scale}x',
              );
            }

            // Comprueba apertura y cancelación de confirmación de eliminación.
            await tester.ensureVisible(deleteButtons.first);
            await tester.pumpAndSettle();
            await tester.tap(deleteButtons.first);
            await tester.pumpAndSettle();
            expect(find.text('Eliminar evidencia'), findsOneWidget);
            await tester.ensureVisible(find.text('Cancelar'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Cancelar'));
            await tester.pumpAndSettle();
            expect(repo.deleteCalls, 0);

            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets(
      'preserves focus and typed text with open keyboard (reduced height) at 390x844',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _FakeEvidenceRepository();
        final insetsNotifier = ValueNotifier<EdgeInsets>(EdgeInsets.zero);
        addTearDown(insetsNotifier.dispose);
        await _pumpEvaluationWithEvidences(
          tester,
          evidenceRepo: repo,
          viewInsetsListenable: insetsNotifier,
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        final fieldFinder = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(TextFormField),
        );
        await tester.ensureVisible(fieldFinder);
        await tester.pumpAndSettle();
        await tester.tap(fieldFinder);
        await tester.enterText(fieldFinder, 'Nota con teclado abierto');
        await tester.pumpAndSettle();

        final EditableTextState editableBefore = tester.state(
          find.descendant(of: fieldFinder, matching: find.byType(EditableText)),
        );
        expect(editableBefore.widget.focusNode.hasFocus, isTrue);

        // Abre el teclado modificando viewInsets manteniendo el foco activo.
        insetsNotifier.value = const EdgeInsets.only(bottom: 240);
        await tester.pumpAndSettle();

        final EditableTextState editableAfter = tester.state(
          find.descendant(of: fieldFinder, matching: find.byType(EditableText)),
        );
        expect(identical(editableBefore, editableAfter), isTrue);
        expect(find.text('Nota con teclado abierto'), findsOneWidget);
        expect(find.text('24 / 2000 caracteres'), findsOneWidget);
        expect(editableAfter.widget.focusNode.hasFocus, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.10.6 IndicatorEvidencesPanel functional regressions (A-L)', () {
    testWidgets(
      'A: renders loading skeleton, recoverable error with retry, empty state, and fixture list',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final listCompleter = Completer<List<EvaluationEvidence>>();
        final repo = _FakeEvidenceRepository()..listCompleter = listCompleter;
        await _pumpEvaluationWithEvidences(tester, evidenceRepo: repo);
        await tester.pumpAndSettle();

        await _expandEvidencesPanel(tester);
        expect(find.byType(AsgSkeletonList), findsOneWidget);

        // Error recuperable -> Reintentar -> Lista vacía.
        listCompleter.completeError(
          ApiException(statusCode: 503, message: 'Error de red en evidencias'),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AsgUiState), findsOneWidget);
        expect(find.text('Error de red en evidencias'), findsOneWidget);

        repo.listCompleter = null;
        await tester.ensureVisible(find.text('Reintentar'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();

        expect(find.text('Sin evidencias adjuntas'), findsOneWidget);
        expect(repo.listCalls, 2);
      },
    );

    testWidgets(
      'B & C: locks editing when evaluationId is null or role is AUDITOR',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // B: Sin evaluationId persistido.
        final repoNoEval = _FakeEvidenceRepository();
        await _pumpEvaluationWithEvidences(
          tester,
          evidenceRepo: repoNoEval,
          evalGateway: _EvidenceEvalGateway(persistedDraft: false),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'La edición de evidencias no está disponible en el estado actual.',
          ),
          findsOneWidget,
        );
        await _expandEvidencesPanel(tester);
        expect(find.text('Agregar nueva evidencia'), findsNothing);
        expect(find.byTooltip('Eliminar'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // C: Rol AUDITOR en EvaluationScreen (canEdit == false) y panel solo lectura con evidencias existentes.
        final repoAuditor = _FakeEvidenceRepository(
          initial: _sampleRichEvidences(),
        );
        await _pumpEvaluationWithEvidences(
          tester,
          evidenceRepo: repoAuditor,
          role: CompanyRole.auditor,
        );
        await tester.pumpAndSettle();
        final auditorPanel = tester.widget<IndicatorEvidencesPanel>(
          find.byType(IndicatorEvidencesPanel),
        );
        expect(auditorPanel.canEdit, isFalse);
        await _expandEvidencesPanel(tester);
        expect(find.byTooltip('Eliminar'), findsNothing);
        expect(find.text('Agregar nueva evidencia'), findsNothing);

        // Panel en modo solo lectura con evaluationId persistido muestra listado y Abrir sin controles de edición.
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              evidenceRepositoryProvider.overrideWithValue(repoAuditor),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: IndicatorEvidencesPanel(
                    evaluationId: 77,
                    indicatorId: 101,
                    canEdit: false,
                    onOperationPendingChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);
        expect(find.text('Evidencias adjuntas'), findsOneWidget);
        expect(find.byTooltip('Abrir'), findsNWidgets(2));
        expect(find.byTooltip('Eliminar'), findsNothing);
        expect(find.text('Agregar nueva evidencia'), findsNothing);
      },
    );

    testWidgets(
      'D & E: registers valid comment and HTTPS URL and rejects invalid inputs without API calls',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _FakeEvidenceRepository();
        await _pumpEvaluationWithEvidences(tester, evidenceRepo: repo);
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        // D: Comentario inválido (vacío y > 2000 caracteres).
        await tester.ensureVisible(find.text('Agregar comentario'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Agregar comentario'));
        await tester.pumpAndSettle();
        expect(find.text('El comentario es obligatorio.'), findsOneWidget);
        expect(repo.createTextCalls, 0);

        final fieldFinder = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(fieldFinder, 'a' * 2001);
        await tester.pump();
        expect(find.text('2001 / 2000 caracteres'), findsOneWidget);
        await tester.tap(find.text('Agregar comentario'));
        await tester.pumpAndSettle();
        expect(
          find.text('El comentario no puede superar 2000 caracteres.'),
          findsOneWidget,
        );
        expect(repo.createTextCalls, 0);

        // D: Comentario válido.
        await tester.enterText(
          fieldFinder,
          '  Evidencia verificada en planta  ',
        );
        await tester.pump();
        await tester.tap(find.text('Agregar comentario'));
        await tester.pumpAndSettle();
        expect(repo.createTextCalls, 1);
        expect(repo.lastCreatedType, EvidenceType.comment);
        expect(repo.lastEvaluationId, 77);
        expect(repo.lastIndicatorId, 101);
        expect(find.text('Evidencia verificada en planta'), findsOneWidget);
        expect(find.text('1 / 5'), findsOneWidget);

        // E: Enlace inválido (http://) y enlace HTTPS válido.
        await tester.ensureVisible(find.text('Enlace'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Enlace'));
        await tester.pumpAndSettle();

        await tester.enterText(fieldFinder, 'http://inseguro.example.com');
        await tester.pump();
        await tester.ensureVisible(find.text('Agregar enlace https'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Agregar enlace https'));
        await tester.pumpAndSettle();
        expect(find.text('Introduce un enlace HTTPS válido.'), findsOneWidget);
        expect(repo.createTextCalls, 1);

        await tester.enterText(
          fieldFinder,
          'https://metricasg.example.com/informe',
        );
        await tester.pump();
        await tester.tap(find.text('Agregar enlace https'));
        await tester.pumpAndSettle();
        expect(repo.createTextCalls, 2);
        expect(repo.lastCreatedType, EvidenceType.url);
        expect(
          find.text('https://metricasg.example.com/informe'),
          findsOneWidget,
        );
        expect(find.text('2 / 5'), findsOneWidget);
      },
    );

    testWidgets(
      'F, G & L: camera capture, pending upload lock, and onOperationPendingChanged blocks EvaluationScreen navigation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final uploadCompleter = Completer<EvaluationEvidence>();
        final repo =
            _FakeEvidenceRepository()..uploadCompleter = uploadCompleter;
        final picker =
            _FakeImagePickerGateway()
              ..nextFile = _FakeXFile(
                '/tmp/captura_planta.jpg',
                name: 'captura_planta.jpg',
                sizeBytes: 64,
              );
        late _FakePendingCameraCaptureStore captureStore;

        await _pumpEvaluationWithEvidences(
          tester,
          evidenceRepo: repo,
          pickerGateway: picker,
          captureStoreBuilder: (ref) {
            captureStore = _FakePendingCameraCaptureStore(ref);
            return captureStore;
          },
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        await tester.ensureVisible(find.text('Cámara'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cámara'));
        for (var i = 0; i < 4; i++) {
          await tester.pump();
        }

        expect(picker.pickCalls, 1);
        expect(picker.lastSource, ImageSource.camera);
        expect(captureStore.saved.length, 1);
        expect(captureStore.saved.single.evaluationId, 77);
        expect(captureStore.saved.single.indicatorId, 101);
        expect(captureStore.clearCalls, 1);
        expect(repo.uploadCalls, 1);

        // Feedback de subida pendiente y bloqueo en Evaluación (onOperationPendingChanged).
        expect(find.textContaining('Subiendo archivo...'), findsOneWidget);
        final nextBtn = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('Siguiente'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );
        expect(nextBtn.onPressed, isNull);

        // Doble activación bloqueada mientras sube.
        await tester.tap(find.text('Cámara'));
        for (var i = 0; i < 4; i++) {
          await tester.pump();
        }
        expect(repo.uploadCalls, 1);

        uploadCompleter.complete(
          EvaluationEvidence(
            id: 999,
            evaluationId: 77,
            indicatorId: 101,
            type: EvidenceType.file,
            originalFilename: 'captura_planta.jpg',
            mimeType: 'image/jpeg',
            fileSize: 64,
            createdAt: DateTime.utc(2026, 2, 1),
            updatedAt: DateTime.utc(2026, 2, 1),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('captura_planta.jpg'), findsOneWidget);
        final nextBtnAfter = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('Siguiente'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );
        expect(nextBtnAfter.onPressed, isNotNull);
      },
    );

    testWidgets(
      'H, I & J: error recovery preserves text without duplicate writes, delete confirmation works, and indicator switch resets cleanly',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _FakeEvidenceRepository(initial: _sampleRichEvidences());
        repo.createTextError = ApiException(
          statusCode: 500,
          message: 'Fallo temporal al guardar comentario',
        );

        final controller = await _pumpEvaluationWithEvidences(
          tester,
          evidenceRepo: repo,
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        // H: Error al guardar conserva texto y permite reintento sin duplicar.
        final fieldFinder = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(TextFormField),
        );
        await tester.ensureVisible(fieldFinder);
        await tester.pumpAndSettle();
        await tester.enterText(fieldFinder, 'Comentario recuperable');
        await tester.pump();
        await tester.tap(find.text('Agregar comentario'));
        await tester.pumpAndSettle();

        expect(
          find.text('Fallo temporal al guardar comentario'),
          findsOneWidget,
        );
        expect(find.text('Comentario recuperable'), findsOneWidget);
        expect(repo.createTextCalls, 1);

        repo.createTextError = null;
        await tester.tap(find.text('Agregar comentario'));
        await tester.pumpAndSettle();
        expect(repo.createTextCalls, 2);
        expect(find.text('Comentario recuperable'), findsOneWidget);

        // I: Confirmación de eliminación con AppFormDialog (Cancelar vs Eliminar).
        final deleteBtn = find.byTooltip('Eliminar').first;
        await tester.ensureVisible(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        expect(find.text('Eliminar evidencia'), findsOneWidget);
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        expect(repo.deleteCalls, 0);

        final deleteBtnConfirm = find.byTooltip('Eliminar').first;
        await tester.ensureVisible(deleteBtnConfirm);
        await tester.pumpAndSettle();
        await tester.tap(deleteBtnConfirm);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Eliminar'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Eliminar'));
        await tester.pumpAndSettle();
        expect(repo.deleteCalls, 1);
        expect(repo.lastDeletedEvidenceId, 11);
        expect(repo.lastEvaluationId, 77);

        // J: Cambio de indicador actualiza indicatorId y contrae/limpia el panel.
        await tester.ensureVisible(find.text('Siguiente'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();
        expect(controller.state.currentQuestionNumber, 2);
        expect(repo.lastIndicatorId, isNot(101));
      },
    );

    testWidgets(
      'K: preserves exact State identity, typed text, and expanded state across 390x844 -> 1205x753 -> 753x1205 resizes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _FakeEvidenceRepository();
        await _pumpEvaluationWithEvidences(tester, evidenceRepo: repo);
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        final State initialState = tester.state(
          find.byType(IndicatorEvidencesPanel),
        );
        final fieldFinder = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(TextFormField),
        );
        await tester.ensureVisible(fieldFinder);
        await tester.pumpAndSettle();
        await tester.enterText(fieldFinder, 'Texto persistente en resize');
        await tester.pump();

        // 390x844 -> 1205x753
        await tester.binding.setSurfaceSize(const Size(1205, 753));
        await tester.pumpAndSettle();
        final State landscapeState = tester.state(
          find.byType(IndicatorEvidencesPanel),
        );
        expect(identical(initialState, landscapeState), isTrue);
        expect(find.text('Texto persistente en resize'), findsOneWidget);
        expect(find.text('Agregar nueva evidencia'), findsOneWidget);

        // 1205x753 -> 753x1205
        await tester.binding.setSurfaceSize(const Size(753, 1205));
        await tester.pumpAndSettle();
        final State portraitTabletState = tester.state(
          find.byType(IndicatorEvidencesPanel),
        );
        expect(identical(initialState, portraitTabletState), isTrue);
        expect(find.text('Texto persistente en resize'), findsOneWidget);
        expect(find.text('Agregar nueva evidencia'), findsOneWidget);
        expect(repo.listCalls, 1);
      },
    );
  });

  group('M12.10.7A AUD-M10-08 selection concurrency & context safety', () {
    testWidgets(
      'A & B: locks navigation/editing/selection while pickImage() is pending and blocks duplicate pick',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final pickCompleter = Completer<XFile?>();
        final repo = _FakeEvidenceRepository();
        final picker = _FakeImagePickerGateway()..pickCompleter = pickCompleter;
        await _pumpEvaluationWithEvidences(
          tester,
          evidenceRepo: repo,
          pickerGateway: picker,
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        await tester.ensureVisible(find.text('Cámara'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cámara'));
        await tester.pump();

        expect(picker.pickCalls, 1);

        // A: Navegación y edición bloqueadas mientras pickImage() está pendiente.
        final nextBtn = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('Siguiente'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );
        expect(nextBtn.onPressed, isNull);

        // B: Segunda activación de Galería no debe disparar pickImage().
        await tester.tap(find.text('Galería'));
        await tester.pump();
        expect(picker.pickCalls, 1);

        // D: Cancelar (null) libera bloqueo sin subir archivo.
        pickCompleter.complete(null);
        await tester.pumpAndSettle();
        expect(repo.uploadCalls, 0);
        final nextBtnAfter = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('Siguiente'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );
        expect(nextBtnAfter.onPressed, isNotNull);
      },
    );

    testWidgets(
      'C, E & F: discards stale pickImage() on indicator switch, unmount, or user change',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // C: Cambio de indicador A (101) -> B (102) mientras pickImage() está pendiente.
        final pickCompleterC = Completer<XFile?>();
        final repoC = _FakeEvidenceRepository();
        final pickerC =
            _FakeImagePickerGateway()..pickCompleter = pickCompleterC;
        int currentIndicator = 101;
        late StateSetter hostSetState;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith(_TestAuthNotifier.new),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [
                      UserCompanyMembership(
                        membershipId: 1,
                        companyId: 10,
                        companyName: 'Empresa',
                        role: CompanyRole.asgManager,
                        joinedAt: DateTime.utc(2026, 1, 1),
                      ),
                    ],
                    selectedCompanyId: 10,
                  ),
                ),
              ),
              evidenceRepositoryProvider.overrideWithValue(repoC),
              imagePickerGatewayProvider.overrideWithValue(pickerC),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    hostSetState = setState;
                    return SingleChildScrollView(
                      child: IndicatorEvidencesPanel(
                        evaluationId: 77,
                        indicatorId: currentIndicator,
                        canEdit: true,
                        onOperationPendingChanged: (_) {},
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);
        await tester.ensureVisible(find.text('Galería'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Galería'));
        await tester.pump();
        expect(pickerC.pickCalls, 1);

        // Cambia a indicador B mientras la selección sigue pendiente.
        hostSetState(() => currentIndicator = 102);
        await tester.pumpAndSettle();

        pickCompleterC.complete(
          _FakeXFile('/tmp/foto.jpg', name: 'foto.jpg', sizeBytes: 64),
        );
        await tester.pumpAndSettle();
        expect(repoC.uploadCalls, 0);

        // E: Desmontar panel mientras pickImage() está pendiente.
        final pickCompleterE = Completer<XFile?>();
        final pickerE =
            _FakeImagePickerGateway()..pickCompleter = pickCompleterE;
        final repoE = _FakeEvidenceRepository();
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith(_TestAuthNotifier.new),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [
                      UserCompanyMembership(
                        membershipId: 1,
                        companyId: 10,
                        companyName: 'Empresa',
                        role: CompanyRole.asgManager,
                        joinedAt: DateTime.utc(2026, 1, 1),
                      ),
                    ],
                    selectedCompanyId: 10,
                  ),
                ),
              ),
              evidenceRepositoryProvider.overrideWithValue(repoE),
              imagePickerGatewayProvider.overrideWithValue(pickerE),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: IndicatorEvidencesPanel(
                    evaluationId: 77,
                    indicatorId: 101,
                    canEdit: true,
                    onOperationPendingChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);
        await tester.ensureVisible(find.text('Galería'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Galería'));
        await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
        pickCompleterE.complete(
          _FakeXFile('/tmp/foto2.jpg', name: 'foto2.jpg', sizeBytes: 64),
        );
        await tester.pumpAndSettle();
        expect(repoE.uploadCalls, 0);
        expect(tester.takeException(), isNull);

        // F: Cambio de usuario durante pickImage() pendiente.
        final pickCompleterF = Completer<XFile?>();
        final pickerF =
            _FakeImagePickerGateway()..pickCompleter = pickCompleterF;
        final repoF = _FakeEvidenceRepository();
        late _TestAuthNotifier authNotifierF;
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) {
                authNotifierF = _TestAuthNotifier(ref);
                return authNotifierF;
              }),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [
                      UserCompanyMembership(
                        membershipId: 1,
                        companyId: 10,
                        companyName: 'Empresa',
                        role: CompanyRole.asgManager,
                        joinedAt: DateTime.utc(2026, 1, 1),
                      ),
                    ],
                    selectedCompanyId: 10,
                  ),
                ),
              ),
              evidenceRepositoryProvider.overrideWithValue(repoF),
              imagePickerGatewayProvider.overrideWithValue(pickerF),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: IndicatorEvidencesPanel(
                    evaluationId: 77,
                    indicatorId: 101,
                    canEdit: true,
                    onOperationPendingChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);
        await tester.ensureVisible(find.text('Galería'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Galería'));
        await tester.pump();

        authNotifierF.switchUser(99);
        await tester.pump();
        pickCompleterF.complete(
          _FakeXFile('/tmp/foto3.jpg', name: 'foto3.jpg', sizeBytes: 64),
        );
        await tester.pumpAndSettle();
        expect(repoF.uploadCalls, 0);
      },
    );
  });

  group('M12.10.7A AUD-M10-09 delete confirmation safety', () {
    testWidgets(
      'B, C & D: aborts delete if context changes, canEdit is revoked, or panel unmounts during confirmation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        int indicatorId = 101;
        bool canEdit = true;
        bool showPanel = true;
        late StateSetter hostSetState;
        final repo = _FakeEvidenceRepository(initial: _sampleRichEvidences());

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [evidenceRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    hostSetState = setState;
                    if (!showPanel) return const SizedBox.shrink();
                    return SingleChildScrollView(
                      child: IndicatorEvidencesPanel(
                        evaluationId: 77,
                        indicatorId: indicatorId,
                        canEdit: canEdit,
                        onOperationPendingChanged: (_) {},
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        // B: Cambia indicatorId mientras el diálogo está abierto -> confirmar no elimina.
        await tester.tap(find.byTooltip('Eliminar').first);
        await tester.pumpAndSettle();
        expect(find.text('Eliminar evidencia'), findsOneWidget);
        hostSetState(() => indicatorId = 102);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Eliminar'));
        await tester.pumpAndSettle();
        expect(repo.deleteCalls, 0);

        // C: Revoca canEdit mientras el diálogo está abierto -> confirmar no elimina.
        hostSetState(() => indicatorId = 101);
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);
        await tester.tap(find.byTooltip('Eliminar').first);
        await tester.pumpAndSettle();
        hostSetState(() => canEdit = false);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Eliminar'));
        await tester.pumpAndSettle();
        expect(repo.deleteCalls, 0);

        // D: Desmonta panel mientras el diálogo está abierto -> confirmar no lanza excepción.
        hostSetState(() => canEdit = true);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Eliminar').first);
        await tester.pumpAndSettle();
        hostSetState(() => showPanel = false);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Eliminar'));
        await tester.pumpAndSettle();
        expect(repo.deleteCalls, 0);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('M12.10.7A AUD-M10-10 operation lock release & stale isolation', () {
    testWidgets(
      'A, B, C, D & E: releases busy lock after reload tick during pending write/upload/delete and isolates context change',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final textCompleter = Completer<EvaluationEvidence>();
        final repo = _FakeEvidenceRepository(initial: _sampleRichEvidences())
          ..createTextCompleter = textCompleter;
        bool? pendingFlag;
        late WidgetRef capturedRef;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [evidenceRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    capturedRef = ref;
                    return SingleChildScrollView(
                      child: IndicatorEvidencesPanel(
                        evaluationId: 77,
                        indicatorId: 101,
                        canEdit: true,
                        onOperationPendingChanged: (v) => pendingFlag = v,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        // A: createTextEvidence pendiente + recarga vía recoveredEvidenceTickProvider.
        final fieldFinder = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(TextFormField),
        );
        await tester.ensureVisible(fieldFinder);
        await tester.pumpAndSettle();
        await tester.enterText(fieldFinder, 'Nota concurrente');
        await tester.pump();
        await tester.tap(find.text('Agregar comentario'));
        await tester.pump();
        expect(pendingFlag, isTrue);

        capturedRef.read(recoveredEvidenceTickProvider(101).notifier).state++;
        await tester.pump();

        textCompleter.complete(
          EvaluationEvidence(
            id: 501,
            evaluationId: 77,
            indicatorId: 101,
            type: EvidenceType.comment,
            content: 'Nota concurrente',
            createdAt: DateTime.utc(2026, 2, 1),
            updatedAt: DateTime.utc(2026, 2, 1),
          ),
        );
        await tester.pumpAndSettle();
        expect(pendingFlag, isFalse);

        // D: ApiException durante escritura tras cambio de contexto no contamina nuevo indicador ni deja lock.
        final failCompleter = Completer<EvaluationEvidence>();
        repo.createTextCompleter = failCompleter;
        int indicatorId = 101;
        late StateSetter hostSetState;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [evidenceRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    hostSetState = setState;
                    return SingleChildScrollView(
                      child: IndicatorEvidencesPanel(
                        evaluationId: 77,
                        indicatorId: indicatorId,
                        canEdit: true,
                        onOperationPendingChanged: (v) => pendingFlag = v,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);
        await tester.ensureVisible(fieldFinder);
        await tester.pumpAndSettle();
        await tester.enterText(fieldFinder, 'Nota que fallará');
        await tester.pump();
        await tester.tap(find.text('Agregar comentario'));
        await tester.pump();
        expect(pendingFlag, isTrue);

        hostSetState(() => indicatorId = 102);
        await tester.pumpAndSettle();

        failCompleter.completeError(
          ApiException(statusCode: 500, message: 'Error obsoleto'),
        );
        await tester.pumpAndSettle();
        expect(pendingFlag, isFalse);
        expect(find.text('Error obsoleto'), findsNothing);
      },
    );

    testWidgets(
      'B & C: releases busy lock after reload tick during pending uploadFileEvidence and deleteEvidence',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final uploadCompleter = Completer<EvaluationEvidence>();
        final deleteCompleter = Completer<void>();
        final repo =
            _FakeEvidenceRepository(initial: _sampleRichEvidences())
              ..uploadCompleter = uploadCompleter
              ..deleteCompleter = deleteCompleter;
        final picker =
            _FakeImagePickerGateway()
              ..nextFile = _FakeXFile(
                '/tmp/foto_concurrente.jpg',
                name: 'foto_concurrente.jpg',
                sizeBytes: 64,
              );
        bool? pendingFlag;
        late WidgetRef capturedRef;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith(_TestAuthNotifier.new),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [
                      UserCompanyMembership(
                        membershipId: 1,
                        companyId: 10,
                        companyName: 'Empresa',
                        role: CompanyRole.asgManager,
                        joinedAt: DateTime.utc(2026, 1, 1),
                      ),
                    ],
                    selectedCompanyId: 10,
                  ),
                ),
              ),
              evidenceRepositoryProvider.overrideWithValue(repo),
              imagePickerGatewayProvider.overrideWithValue(picker),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    capturedRef = ref;
                    return SingleChildScrollView(
                      child: IndicatorEvidencesPanel(
                        evaluationId: 77,
                        indicatorId: 101,
                        canEdit: true,
                        onOperationPendingChanged: (v) => pendingFlag = v,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        // B: uploadFileEvidence pendiente + recarga por recoveredEvidenceTickProvider.
        await tester.ensureVisible(find.text('Cámara'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cámara'));
        for (var i = 0; i < 4; i++) {
          await tester.pump();
        }
        expect(pendingFlag, isTrue);

        capturedRef.read(recoveredEvidenceTickProvider(101).notifier).state++;
        await tester.pump();

        uploadCompleter.complete(
          EvaluationEvidence(
            id: 502,
            evaluationId: 77,
            indicatorId: 101,
            type: EvidenceType.file,
            originalFilename: 'foto_concurrente.jpg',
            mimeType: 'image/jpeg',
            fileSize: 64,
            createdAt: DateTime.utc(2026, 2, 1),
            updatedAt: DateTime.utc(2026, 2, 1),
          ),
        );
        await tester.pumpAndSettle();
        expect(pendingFlag, isFalse);

        // C: deleteEvidence pendiente + recarga por recoveredEvidenceTickProvider.
        final deleteBtn = find.byTooltip('Eliminar').first;
        await tester.ensureVisible(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Eliminar'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Eliminar'));
        await tester.pump();
        expect(pendingFlag, isTrue);

        capturedRef.read(recoveredEvidenceTickProvider(101).notifier).state++;
        await tester.pump();

        deleteCompleter.complete();
        await tester.pumpAndSettle();
        expect(pendingFlag, isFalse);
      },
    );
  });

  group('M12.10.7C AUD-M10-10R stale read vs confirmed write', () {
    testWidgets(
      'A & D: late stale listEvidences does not overwrite confirmed comment and reconciles concurrent recovered evidence',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final initial = _sampleRichEvidences().take(2).toList();
        final repo = _FakeEvidenceRepository(initial: initial);
        bool? pendingFlag;
        late WidgetRef capturedRef;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [evidenceRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    capturedRef = ref;
                    return SingleChildScrollView(
                      child: IndicatorEvidencesPanel(
                        evaluationId: 77,
                        indicatorId: 101,
                        canEdit: true,
                        onOperationPendingChanged: (v) => pendingFlag = v,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        // 2-3. Inicia escritura de evidencia C y la mantiene pendiente.
        final textCompleter = Completer<EvaluationEvidence>();
        repo.createTextCompleter = textCompleter;
        final fieldFinder = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(TextFormField),
        );
        await tester.ensureVisible(fieldFinder);
        await tester.pumpAndSettle();
        await tester.enterText(fieldFinder, 'Evidencia C nueva');
        await tester.pump();
        await tester.tap(find.text('Agregar comentario'));
        await tester.pump();
        expect(pendingFlag, isTrue);

        // 4-5. Dispara recarga concurrente cuyo resultado aún solo tiene A y B.
        final staleListCompleter = Completer<List<EvaluationEvidence>>();
        repo.listCompleter = staleListCompleter;
        capturedRef.read(recoveredEvidenceTickProvider(101).notifier).state++;
        await tester.pump();

        // 6. Completa primero la escritura de C (el servidor ya tiene C y R).
        final createdC = EvaluationEvidence(
          id: 901,
          evaluationId: 77,
          indicatorId: 101,
          type: EvidenceType.comment,
          content: 'Evidencia C nueva',
          createdAt: DateTime.utc(2026, 2, 1),
          updatedAt: DateTime.utc(2026, 2, 1),
        );
        final recoveredR = EvaluationEvidence(
          id: 902,
          evaluationId: 77,
          indicatorId: 101,
          type: EvidenceType.file,
          originalFilename: 'recuperada_R.jpg',
          mimeType: 'image/jpeg',
          fileSize: 128,
          createdAt: DateTime.utc(2026, 2, 1),
          updatedAt: DateTime.utc(2026, 2, 1),
        );
        repo._items
          ..add(createdC)
          ..add(recoveredR);
        repo.listCompleter = null;
        textCompleter.complete(createdC);
        await tester.pumpAndSettle();
        expect(find.text('Evidencia C nueva'), findsOneWidget);

        // 7. Completa después la lectura obsoleta con solo A y B.
        staleListCompleter.complete(List<EvaluationEvidence>.from(initial));
        await tester.pumpAndSettle();

        // 8-9. C no desaparece, R se reconcilia, createTextCalls == 1 y lock libre.
        expect(find.text('Evidencia C nueva'), findsOneWidget);
        expect(find.text('recuperada_R.jpg'), findsOneWidget);
        expect(repo.createTextCalls, 1);
        expect(pendingFlag, isFalse);
      },
    );

    testWidgets(
      'B: late stale listEvidences does not overwrite confirmed file upload',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final initial = _sampleRichEvidences().take(2).toList();
        final repo = _FakeEvidenceRepository(initial: initial);
        final picker =
            _FakeImagePickerGateway()
              ..nextFile = _FakeXFile(
                '/tmp/subida_tardia.jpg',
                name: 'subida_tardia.jpg',
                sizeBytes: 64,
              );
        bool? pendingFlag;
        late WidgetRef capturedRef;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith(_TestAuthNotifier.new),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [
                      UserCompanyMembership(
                        membershipId: 1,
                        companyId: 10,
                        companyName: 'Empresa',
                        role: CompanyRole.asgManager,
                        joinedAt: DateTime.utc(2026, 1, 1),
                      ),
                    ],
                    selectedCompanyId: 10,
                  ),
                ),
              ),
              evidenceRepositoryProvider.overrideWithValue(repo),
              imagePickerGatewayProvider.overrideWithValue(picker),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    capturedRef = ref;
                    return SingleChildScrollView(
                      child: IndicatorEvidencesPanel(
                        evaluationId: 77,
                        indicatorId: 101,
                        canEdit: true,
                        onOperationPendingChanged: (v) => pendingFlag = v,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        final uploadCompleter = Completer<EvaluationEvidence>();
        repo.uploadCompleter = uploadCompleter;
        await tester.ensureVisible(find.text('Cámara'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cámara'));
        for (var i = 0; i < 4; i++) {
          await tester.pump();
        }
        expect(pendingFlag, isTrue);

        final staleListCompleter = Completer<List<EvaluationEvidence>>();
        repo.listCompleter = staleListCompleter;
        capturedRef.read(recoveredEvidenceTickProvider(101).notifier).state++;
        await tester.pump();

        final uploaded = EvaluationEvidence(
          id: 903,
          evaluationId: 77,
          indicatorId: 101,
          type: EvidenceType.file,
          originalFilename: 'subida_tardia.jpg',
          mimeType: 'image/jpeg',
          fileSize: 64,
          createdAt: DateTime.utc(2026, 2, 1),
          updatedAt: DateTime.utc(2026, 2, 1),
        );
        repo._items.add(uploaded);
        repo.listCompleter = null;
        uploadCompleter.complete(uploaded);
        await tester.pumpAndSettle();

        staleListCompleter.complete(List<EvaluationEvidence>.from(initial));
        await tester.pumpAndSettle();

        expect(find.text('subida_tardia.jpg'), findsOneWidget);
        expect(repo.uploadCalls, 1);
        expect(pendingFlag, isFalse);
      },
    );

    testWidgets(
      'C: late stale listEvidences does not resurrect deleted evidence',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final initial = _sampleRichEvidences().take(2).toList();
        final repo = _FakeEvidenceRepository(initial: initial);
        bool? pendingFlag;
        late WidgetRef capturedRef;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [evidenceRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    capturedRef = ref;
                    return SingleChildScrollView(
                      child: IndicatorEvidencesPanel(
                        evaluationId: 77,
                        indicatorId: 101,
                        canEdit: true,
                        onOperationPendingChanged: (v) => pendingFlag = v,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        final deleteCompleter = Completer<void>();
        repo.deleteCompleter = deleteCompleter;
        await tester.tap(find.byTooltip('Eliminar').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Eliminar'));
        await tester.pump();
        expect(pendingFlag, isTrue);

        final staleListCompleter = Completer<List<EvaluationEvidence>>();
        repo.listCompleter = staleListCompleter;
        capturedRef.read(recoveredEvidenceTickProvider(101).notifier).state++;
        await tester.pump();

        // Completa la eliminación (remueve id 11 del remoto simulado).
        repo._items.removeWhere((e) => e.id == 11);
        repo.listCompleter = null;
        deleteCompleter.complete();
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Registro detallado de auditoría energética'),
          findsNothing,
        );

        // Completa lectura obsoleta que aún incluía id 11.
        staleListCompleter.complete(List<EvaluationEvidence>.from(initial));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Registro detallado de auditoría energética'),
          findsNothing,
        );
        expect(repo.deleteCalls, 1);
        expect(pendingFlag, isFalse);
      },
    );
  });

  group('M12.10.7C AUD-M10-08 residual camera capture & op isolation', () {
    testWidgets(
      'E & F: aborts camera flow if context changes during captureStore.save and preserves foreign capture record on session change',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // E: captureStore.save pendiente mientras cambia indicador.
        final saveCompleter = Completer<void>();
        final repoE = _FakeEvidenceRepository();
        final pickerE = _FakeImagePickerGateway();
        late _FakePendingCameraCaptureStore storeE;
        int indicatorId = 101;
        late StateSetter hostSetState;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith(_TestAuthNotifier.new),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [
                      UserCompanyMembership(
                        membershipId: 1,
                        companyId: 10,
                        companyName: 'Empresa',
                        role: CompanyRole.asgManager,
                        joinedAt: DateTime.utc(2026, 1, 1),
                      ),
                    ],
                    selectedCompanyId: 10,
                  ),
                ),
              ),
              evidenceRepositoryProvider.overrideWithValue(repoE),
              imagePickerGatewayProvider.overrideWithValue(pickerE),
              pendingCameraCaptureStoreProvider.overrideWith((ref) {
                storeE = _FakePendingCameraCaptureStore(ref)
                  ..saveCompleter = saveCompleter;
                return storeE;
              }),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    hostSetState = setState;
                    return SingleChildScrollView(
                      child: IndicatorEvidencesPanel(
                        evaluationId: 77,
                        indicatorId: indicatorId,
                        canEdit: true,
                        onOperationPendingChanged: (_) {},
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);
        await tester.ensureVisible(find.text('Cámara'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cámara'));
        await tester.pump();
        expect(pickerE.pickCalls, 0);

        hostSetState(() => indicatorId = 102);
        await tester.pumpAndSettle();
        saveCompleter.complete();
        await tester.pumpAndSettle();
        expect(pickerE.pickCalls, 0);

        // F: Sesión cambia durante pickImage() y existe registro de otra sesión (userId 99).
        final pickCompleterF = Completer<XFile?>();
        final repoF = _FakeEvidenceRepository();
        final pickerF =
            _FakeImagePickerGateway()..pickCompleter = pickCompleterF;
        late _TestAuthNotifier authF;
        late _FakePendingCameraCaptureStore storeF;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
              authStateProvider.overrideWith((ref) {
                authF = _TestAuthNotifier(ref);
                return authF;
              }),
              companyContextProvider.overrideWith(
                (ref) => _TestCompanyNotifier(
                  ref,
                  CompanyContextState(
                    memberships: [
                      UserCompanyMembership(
                        membershipId: 1,
                        companyId: 10,
                        companyName: 'Empresa',
                        role: CompanyRole.asgManager,
                        joinedAt: DateTime.utc(2026, 1, 1),
                      ),
                    ],
                    selectedCompanyId: 10,
                  ),
                ),
              ),
              evidenceRepositoryProvider.overrideWithValue(repoF),
              imagePickerGatewayProvider.overrideWithValue(pickerF),
              pendingCameraCaptureStoreProvider.overrideWith((ref) {
                storeF = _FakePendingCameraCaptureStore(ref);
                return storeF;
              }),
            ],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: IndicatorEvidencesPanel(
                    evaluationId: 77,
                    indicatorId: 101,
                    canEdit: true,
                    onOperationPendingChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);
        await tester.ensureVisible(find.text('Cámara'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cámara'));
        await tester.pump();
        expect(storeF.current?.userId, 42);
        expect(pickerF.pickCalls, 1);

        // Cambia la sesión a user 99 y se registra captura de la nueva sesión.
        authF.switchUser(99);
        storeF.current = PendingCameraCapture(
          userId: 99,
          companyId: 10,
          evaluationId: 88,
          indicatorId: 202,
          ambitIndex: 0,
          questionIndex: 0,
          createdAt: DateTime.now().toUtc(),
        );
        await tester.pump();

        pickCompleterF.complete(
          _FakeXFile('/tmp/foto_u42.jpg', name: 'foto_u42.jpg', sizeBytes: 64),
        );
        await tester.pumpAndSettle();
        expect(repoF.uploadCalls, 0);
        expect(storeF.current?.userId, 99);
      },
    );

    testWidgets(
      'Section 5: late completion of invalidated operation A does not release pending operation B lock',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final completerA = Completer<EvaluationEvidence>();
        final repo =
            _FakeEvidenceRepository()..createTextCompleter = completerA;
        bool? pendingFlag;
        int indicatorId = 101;
        late StateSetter hostSetState;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [evidenceRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              theme: buildAsgTheme(),
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    hostSetState = setState;
                    return SingleChildScrollView(
                      child: IndicatorEvidencesPanel(
                        evaluationId: 77,
                        indicatorId: indicatorId,
                        canEdit: true,
                        onOperationPendingChanged: (v) => pendingFlag = v,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expandEvidencesPanel(tester);

        final fieldFinder = find.descendant(
          of: find.byType(AsgTextField),
          matching: find.byType(TextFormField),
        );
        await tester.ensureVisible(fieldFinder);
        await tester.pumpAndSettle();
        await tester.enterText(fieldFinder, 'Operación A');
        await tester.pump();
        await tester.tap(find.text('Agregar comentario'));
        await tester.pump();
        expect(pendingFlag, isTrue);

        // Cambia de indicador e inicia Operación B.
        final completerB = Completer<EvaluationEvidence>();
        repo.createTextCompleter = completerB;
        hostSetState(() => indicatorId = 102);
        await tester.pumpAndSettle();
        expect(pendingFlag, isFalse);

        await _expandEvidencesPanel(tester);
        await tester.ensureVisible(fieldFinder);
        await tester.pumpAndSettle();
        await tester.enterText(fieldFinder, 'Operación B');
        await tester.pump();
        await tester.tap(find.text('Agregar comentario'));
        await tester.pump();
        expect(pendingFlag, isTrue);

        // Operación A termina tarde mientras B sigue pendiente: no debe liberar B.
        completerA.complete(
          EvaluationEvidence(
            id: 951,
            evaluationId: 77,
            indicatorId: 101,
            type: EvidenceType.comment,
            content: 'Operación A',
            createdAt: DateTime.utc(2026, 2, 1),
            updatedAt: DateTime.utc(2026, 2, 1),
          ),
        );
        await tester.pump();
        expect(pendingFlag, isTrue);
        expect(find.text('Operación A'), findsNothing);

        // Ahora termina B normalmente.
        completerB.complete(
          EvaluationEvidence(
            id: 952,
            evaluationId: 77,
            indicatorId: 102,
            type: EvidenceType.comment,
            content: 'Operación B',
            createdAt: DateTime.utc(2026, 2, 1),
            updatedAt: DateTime.utc(2026, 2, 1),
          ),
        );
        await tester.pumpAndSettle();
        expect(pendingFlag, isFalse);
        expect(find.text('Operación B'), findsOneWidget);
      },
    );
  });
}
