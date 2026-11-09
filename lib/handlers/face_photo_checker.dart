import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

/// A small local interaction check, not a certified anti-spoofing test.
class FacePhotoChecker {
  FacePhotoChecker()
    : _detector = FaceDetector(
        options: FaceDetectorOptions(
          enableClassification: true,
          performanceMode: FaceDetectorMode.accurate,
        ),
      );

  final FaceDetector _detector;

  Future<void> requireOneFace(String path) async {
    await _oneFace(path);
  }

  Future<void> requireEyesOpen(String path) async {
    final face = await _oneFace(path);
    if (!eyesMatch(
      face.leftEyeOpenProbability,
      face.rightEyeOpenProbability,
      open: true,
    )) {
      throw const FaceCheckFailure(
        'Тримайте обидва ока відкритими й повторіть кадр.',
      );
    }
  }

  Future<void> requireEyesClosed(String path) async {
    final face = await _oneFace(path);
    if (!eyesMatch(
      face.leftEyeOpenProbability,
      face.rightEyeOpenProbability,
      open: false,
    )) {
      throw const FaceCheckFailure('Заплющте обидва ока й повторіть кадр.');
    }
  }

  Future<Face> _oneFace(String path) async {
    final faces = await _detector.processImage(InputImage.fromFilePath(path));
    if (faces.length != 1) {
      throw const FaceCheckFailure('У кадрі має бути рівно одне обличчя.');
    }
    return faces.single;
  }

  Future<void> close() => _detector.close();
}

/// Kept pure so the eye thresholds can be checked without a camera.
bool eyesMatch(double? left, double? right, {required bool open}) {
  if (left == null || right == null) return false;
  return open ? left >= 0.65 && right >= 0.65 : left <= 0.35 && right <= 0.35;
}

class FaceCheckFailure implements Exception {
  const FaceCheckFailure(this.message);

  final String message;

  @override
  String toString() => message;
}
