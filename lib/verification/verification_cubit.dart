// Keep public named constructor parameters and private dependencies.
// ignore_for_file: prefer_initializing_formals

import 'dart:io';
import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/device_credentials_store.dart';
import '../data/verification_api_repository.dart';
import 'face_photo_checker.dart';

enum FlowStep {
  loading,
  enrollment,
  scanner,
  eyesOpen,
  eyesClosed,
  facePhoto,
  livenessPending,
  actionPhoto,
  evidencePending,
  finished,
}

class VerificationState {
  const VerificationState({
    required this.step,
    this.busy = false,
    this.message,
    this.challenge,
    this.rejectedPhotos = 0,
  });

  final FlowStep step;
  final bool busy;
  final String? message;
  final ClaimedChallenge? challenge;
  final int rejectedPhotos;
}

/// Controls the screen flow. HTTP and token storage stay in separate classes.
class VerificationCubit extends Cubit<VerificationState> {
  VerificationCubit({
    required VerificationApiRepository api,
    required DeviceCredentialsStore credentialsStore,
    required FacePhotoChecker faceChecker,
  }) : _api = api,
       _credentialsStore = credentialsStore,
       _faceChecker = faceChecker,
       super(const VerificationState(step: FlowStep.loading));

  final VerificationApiRepository _api;
  final DeviceCredentialsStore _credentialsStore;
  final FacePhotoChecker _faceChecker;

  EnrollmentResult? _credentials;
  ClaimedChallenge? _challenge;
  CapturedPhoto? _facePhoto;
  CapturedPhoto? _actionPhoto;
  _PendingLiveness? _pendingLiveness;
  String? _evidenceKey;
  int _rejectedPhotos = 0;

  void _show(FlowStep step, {bool busy = false, String? message}) {
    if (isClosed) return;
    emit(
      VerificationState(
        step: step,
        busy: busy,
        message: message,
        challenge: _challenge,
        rejectedPhotos: _rejectedPhotos,
      ),
    );
  }

  Future<void> initialize() async {
    try {
      _credentials = await _credentialsStore.read();
      _show(_credentials == null ? FlowStep.enrollment : FlowStep.scanner);
    } on Exception {
      _show(
        FlowStep.enrollment,
        message: 'Не вдалося прочитати дані пристрою.',
      );
    }
  }

  Future<void> enroll(String enrollmentToken, String deviceLabel) async {
    if (state.busy) return;
    if (enrollmentToken.trim().length < 16 || deviceLabel.trim().isEmpty) {
      _show(
        FlowStep.enrollment,
        message: 'Вкажіть код прив’язки та назву пристрою.',
      );
      return;
    }
    _show(FlowStep.enrollment, busy: true);
    try {
      final result = await _api.enroll(
        enrollmentToken: enrollmentToken.trim(),
        deviceLabel: deviceLabel.trim(),
      );
      await _credentialsStore.save(result);
      _credentials = result;
      _show(FlowStep.scanner);
    } on ApiFailure catch (error) {
      _show(FlowStep.enrollment, message: _message(error));
    } on Exception {
      _show(FlowStep.enrollment, message: 'Не вдалося зберегти дані пристрою.');
    }
  }

  Future<void> forgetDevice() async {
    await _clearPhotos();
    await _credentialsStore.clear();
    _credentials = null;
    _challenge = null;
    _show(FlowStep.enrollment);
  }

  Future<void> claim(String qrPayload) async {
    if (state.step != FlowStep.scanner || state.busy) return;
    if (!RegExp(r'^reauth:v1:[A-Za-z0-9_-]+$').hasMatch(qrPayload.trim())) {
      _show(FlowStep.scanner, message: 'Це не QR-код ReAuth.');
      return;
    }
    _show(FlowStep.scanner, busy: true);
    try {
      _challenge = await _api.claim(
        accessToken: _credentials!.accessToken,
        qrPayload: qrPayload.trim(),
      );
      _rejectedPhotos = 0;
      _pendingLiveness = null;
      _evidenceKey = null;
      _show(FlowStep.eyesOpen);
    } on ApiFailure catch (error) {
      if (error.statusCode == 401) {
        await forgetDevice();
        _show(
          FlowStep.enrollment,
          message: 'Прив’язка пристрою більше не чинна.',
        );
      } else {
        _show(FlowStep.scanner, message: _message(error));
      }
    }
  }

  Future<void> acceptPhoto(String path) async {
    final step = state.step;
    if (state.busy ||
        !{
          FlowStep.eyesOpen,
          FlowStep.eyesClosed,
          FlowStep.facePhoto,
          FlowStep.actionPhoto,
        }.contains(step)) {
      await _delete(path);
      return;
    }
    _show(step, busy: true);
    try {
      switch (step) {
        case FlowStep.eyesOpen:
          await _faceChecker.requireEyesOpen(path);
          await _delete(path);
          _rejectedPhotos = 0;
          _show(FlowStep.eyesClosed);
        case FlowStep.eyesClosed:
          await _faceChecker.requireEyesClosed(path);
          await _delete(path);
          _rejectedPhotos = 0;
          _show(FlowStep.facePhoto);
        case FlowStep.facePhoto:
          await _faceChecker.requireEyesOpen(path);
          final capturedAt = DateTime.now().toUtc();
          _facePhoto = CapturedPhoto(path, capturedAt);
          _pendingLiveness = _PendingLiveness(
            status: 'passed',
            key: _newKey(),
            completedAt: capturedAt,
          );
          _show(FlowStep.livenessPending);
          await retryLiveness();
        case FlowStep.actionPhoto:
          await _faceChecker.requireOneFace(path);
          _actionPhoto = CapturedPhoto(path, DateTime.now().toUtc());
          _evidenceKey = _newKey();
          _show(FlowStep.evidencePending);
          await retryEvidence();
        default:
          await _delete(path);
      }
    } on FaceCheckFailure catch (error) {
      await _delete(path);
      _rejectedPhotos++;
      if (step != FlowStep.actionPhoto && _rejectedPhotos >= 3) {
        _pendingLiveness = _PendingLiveness(
          status: 'failed',
          key: _newKey(),
          completedAt: DateTime.now().toUtc(),
        );
        _show(FlowStep.livenessPending);
        await retryLiveness();
      } else {
        _show(step, message: '${error.message} Спроба $_rejectedPhotos/3.');
      }
    } on Exception {
      if (_facePhoto?.path != path && _actionPhoto?.path != path) {
        await _delete(path);
      }
      _show(step, message: 'Не вдалося перевірити кадр. Спробуйте ще раз.');
    }
  }

  Future<void> retryLiveness() async {
    if (state.step != FlowStep.livenessPending || _pendingLiveness == null) {
      return;
    }
    _show(FlowStep.livenessPending, busy: true);
    try {
      final report = _pendingLiveness!;
      final nextStep = await _api.reportLiveness(
        accessToken: _credentials!.accessToken,
        attemptId: _challenge!.attemptId,
        status: report.status,
        idempotencyKey: report.key,
        completedAt: report.completedAt,
      );
      if (report.status == 'passed' && nextStep == 'capture_photos') {
        _show(FlowStep.actionPhoto);
      } else if (report.status != 'passed' && nextStep == 'finished') {
        await _finish();
      } else {
        _show(
          FlowStep.livenessPending,
          message: 'Неочікуваний стан відповіді сервера.',
        );
      }
    } on ApiFailure catch (error) {
      await _handleAttemptError(error, FlowStep.livenessPending);
    }
  }

  Future<void> retryEvidence() async {
    if (state.step != FlowStep.evidencePending ||
        _facePhoto == null ||
        _actionPhoto == null) {
      return;
    }
    _show(FlowStep.evidencePending, busy: true);
    try {
      await _api.sendEvidence(
        accessToken: _credentials!.accessToken,
        attemptId: _challenge!.attemptId,
        idempotencyKey: _evidenceKey!,
        facePhoto: _facePhoto!,
        actionPhoto: _actionPhoto!,
      );
      await _finish();
    } on ApiFailure catch (error) {
      await _handleAttemptError(error, FlowStep.evidencePending);
    } on Exception {
      _show(
        FlowStep.evidencePending,
        message: 'Не вдалося передати фото. Спробуйте ще раз.',
      );
    }
  }

  Future<void> _finish() async {
    await _clearPhotos();
    _show(FlowStep.finished);
  }

  Future<void> _handleAttemptError(ApiFailure error, FlowStep retryStep) async {
    if (error.statusCode == 401) {
      await forgetDevice();
      _show(
        FlowStep.enrollment,
        message: 'Прив’язка пристрою більше не чинна.',
      );
    } else if (error.statusCode == 410) {
      await startAgain();
      _show(FlowStep.scanner, message: _message(error));
    } else {
      _show(retryStep, message: _message(error));
    }
  }

  Future<void> startAgain() async {
    await _clearPhotos();
    _challenge = null;
    _pendingLiveness = null;
    _evidenceKey = null;
    _rejectedPhotos = 0;
    _show(FlowStep.scanner);
  }

  Future<void> _clearPhotos() async {
    if (_facePhoto != null) await _delete(_facePhoto!.path);
    if (_actionPhoto != null) await _delete(_actionPhoto!.path);
    _facePhoto = null;
    _actionPhoto = null;
  }

  Future<void> _delete(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Camera-cache cleanup is best effort; no photo contents are logged.
    }
  }

  String _message(ApiFailure error) => switch (error.code) {
    'request_expired' => 'Час перевірки минув. Створіть новий QR-код на сайті.',
    'request_already_claimed' => 'Цей QR-код уже використано.',
    'request_not_found' => 'QR-код не належить цьому пристрою або недоступний.',
    'invalid_credentials' => 'Прив’язка пристрою більше не чинна.',
    'enrollment_not_found' => 'Код прив’язки не знайдено.',
    'enrollment_used' => 'Код прив’язки вже використано.',
    'enrollment_expired' => 'Час дії коду прив’язки минув.',
    _ => error.message,
  };

  String _newKey() {
    final random = Random.secure();
    return List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  @override
  Future<void> close() async {
    await _clearPhotos();
    await _faceChecker.close();
    _api.close();
    await super.close();
  }
}

class _PendingLiveness {
  const _PendingLiveness({
    required this.status,
    required this.key,
    required this.completedAt,
  });

  final String status;
  final String key;
  final DateTime completedAt;
}
