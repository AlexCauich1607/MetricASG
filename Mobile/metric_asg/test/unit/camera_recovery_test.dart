import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:metric_asg/core/network/api_client.dart';
import 'package:metric_asg/core/session/auth_state.dart';
import 'package:metric_asg/core/session/company_context.dart';
import 'package:metric_asg/core/session/session_store.dart';
import 'package:metric_asg/features/evaluation/data/evaluation_repository.dart';
import 'package:metric_asg/features/evaluation/models/evaluation_models.dart';
import 'package:metric_asg/features/evaluation/presentation/evaluation_controller.dart';
import 'package:metric_asg/features/evidence/data/camera_capture_service.dart';
import 'package:metric_asg/features/evidence/data/camera_recovery_coordinator.dart';
import 'package:metric_asg/features/evidence/data/evidence_repository.dart';
import 'package:metric_asg/features/evidence/models/evaluation_evidence.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fixtures/api_fixtures.dart';

class _FakeAuthNotifier extends AuthStateNotifier {
  _FakeAuthNotifier(super.ref, AuthState initial) {
    state = initial;
  }
}

class _FakeCompanyNotifier extends CompanyContextNotifier {
  _FakeCompanyNotifier(super.ref, CompanyContextState initial)
    : super(initialState: initial);

  @override
  Future<void> loadMemberships({int? preferredCompanyId}) async {}
}

class _FakeImagePickerGateway implements ImagePickerGateway {
  _FakeImagePickerGateway(this.lostResult);

  LostCameraImageResult lostResult;
  int retrieveCalls = 0;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    int? imageQuality,
    double? maxWidth,
    double? maxHeight,
  }) async => null;

  @override
  Future<LostCameraImageResult> retrieveLostImage() async {
    retrieveCalls++;
    return lostResult;
  }
}

class _FakeEvidenceRepository extends EvidenceRepository {
  _FakeEvidenceRepository(super.client);

  int uploadCalls = 0;
  int? lastEvaluationId;
  int? lastIndicatorId;
  String? lastFileName;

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
    lastFileName = fileName;
    final now = DateTime.utc(2026, 12, 1);
    return EvaluationEvidence(
      id: 900,
      evaluationId: evaluationId,
      indicatorId: indicatorId,
      type: EvidenceType.file,
      content: 'evidences/900/$fileName',
      originalFilename: fileName,
      fileSize: 128,
      mimeType: 'image/jpeg',
      createdAt: now,
      updatedAt: now,
    );
  }
}

class _FakeEvalGateway implements EvaluationGateway {
  @override
  Future<EvaluationStructure> getStructure({CancelToken? cancelToken}) async =>
      EvaluationStructure.fromJson(fixtureEvaluationStructureJson);

  @override
  Future<EvaluationDraft?> getDraft(
    int companyId, {
    CancelToken? cancelToken,
  }) async => const EvaluationDraft(
    evaluationId: 55,
    status: 'DRAFT',
    responses: [
      EvaluationDraftResponseItem(indicatorId: 102, indicatorAnswerId: 1003),
    ],
  );

  @override
  Future<EvaluationDraftSaveResult> saveDraft({
    required int companyId,
    required Map<int, int> responses,
  }) async =>
      const EvaluationDraftSaveResult(evaluationId: 55, status: 'DRAFT');

  @override
  Future<EvaluationSubmitResult> submitEvaluation({
    required int companyId,
    required Map<int, int> responses,
  }) async => const EvaluationSubmitResult(
    evaluationId: 55,
    globalScore: 8.5,
    globalMaturityLevelId: 2,
    status: 'COMPLETED',
  );
}

void main() {
  test(
    'BUG-MOB-001: PendingCameraCaptureStore persists, rejects expired records, and clears cleanly',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final store = container.read(pendingCameraCaptureStoreProvider);
      final now = DateTime.utc(2026, 12, 1, 12, 0);
      await store.save(
        PendingCameraCapture(
          userId: 7,
          companyId: 10,
          evaluationId: 55,
          indicatorId: 102,
          ambitIndex: 0,
          questionIndex: 1,
          createdAt: now,
        ),
      );

      final loaded = store.readValid(now: now.add(const Duration(minutes: 5)));
      expect(loaded, isNotNull);
      expect(loaded!.indicatorId, 102);
      expect(loaded.questionIndex, 1);

      expect(
        store.readValid(now: now.add(const Duration(minutes: 45))),
        isNull,
      );

      await store.clear();
      expect(store.readValid(now: now), isNull);
    },
  );

  test(
    'BUG-MOB-001: CameraRecoveryCoordinator restores target question, uploads lost photo once, and clears pending state',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final tempDir = await Directory.systemTemp.createTemp('metricasg_cam_');
      final photoFile = File('${tempDir.path}/evidencia_camara.jpg');
      await photoFile.writeAsBytes([1, 2, 3, 4]);
      addTearDown(() => tempDir.delete(recursive: true));

      final fakeGateway = _FakeImagePickerGateway(
        LostCameraImageResult(file: XFile(photoFile.path, name: 'foto.jpg')),
      );
      final dummyClient = ApiClient(
        baseUri: Uri.parse('https://api.metricasg.test'),
        sessionStore: InMemorySessionStore(),
        onSessionExpired: () async {},
      );
      final fakeEvidenceRepo = _FakeEvidenceRepository(dummyClient);

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          imagePickerGatewayProvider.overrideWithValue(fakeGateway),
          evidenceRepositoryProvider.overrideWithValue(fakeEvidenceRepo),
          authStateProvider.overrideWith(
            (ref) => _FakeAuthNotifier(
              ref,
              const AuthState(
                status: AuthStatus.authenticated,
                user: StoredUserSummary(
                  id: 7,
                  name: 'Alex',
                  email: 'alex@empresa.com',
                  role: 'USER',
                ),
              ),
            ),
          ),
          companyContextProvider.overrideWith(
            (ref) => _FakeCompanyNotifier(
              ref,
              CompanyContextState(
                selectedCompanyId: 10,
                memberships: [
                  UserCompanyMembership(
                    membershipId: 1,
                    companyId: 10,
                    companyName: 'Plenumsoft',
                    role: CompanyRole.asgManager,
                    joinedAt: DateTime.utc(2026, 1, 1),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(pendingCameraCaptureStoreProvider)
          .save(
            PendingCameraCapture(
              userId: 7,
              companyId: 10,
              evaluationId: 55,
              indicatorId: 102,
              ambitIndex: 1,
              questionIndex: 0,
              createdAt: DateTime.now().toUtc(),
            ),
          );

      final coordinator = container.read(cameraRecoveryCoordinatorProvider);
      expect(await coordinator.prepareColdStartEvaluationResume(), isTrue);

      final evalController = EvaluationController(
        gateway: _FakeEvalGateway(),
        companyId: 10,
        role: CompanyRole.asgManager,
      );
      addTearDown(evalController.dispose);
      await evalController.load();

      final outcome = await coordinator.recoverInEvaluation(
        controller: evalController,
        currentState: evalController.state,
      );
      expect(outcome?.type, CameraRecoveryOutcomeType.uploaded);
      expect(evalController.state.ambitIndex, 1);
      expect(evalController.state.questionIndex, 0);
      expect(fakeEvidenceRepo.uploadCalls, 1);
      expect(fakeEvidenceRepo.lastEvaluationId, 55);
      expect(fakeEvidenceRepo.lastIndicatorId, 102);
      expect(container.read(recoveredEvidenceTickProvider(102)), 1);
      expect(
        container.read(pendingCameraCaptureStoreProvider).readValid(),
        isNull,
      );

      // Segundo intento no debe duplicar la subida.
      final second = await coordinator.recoverInEvaluation(
        controller: evalController,
        currentState: evalController.state,
      );
      expect(second, isNull);
      expect(fakeEvidenceRepo.uploadCalls, 1);
    },
  );
}
