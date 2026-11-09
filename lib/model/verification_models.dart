class EnrollmentResult {
  const EnrollmentResult({
    required this.deviceId,
    required this.accessToken,
    required this.expiresAt,
  });

  final String deviceId;
  final String accessToken;
  final DateTime expiresAt;
}

class ClaimedChallenge {
  const ClaimedChallenge({
    required this.attemptId,
    required this.clientLabel,
    required this.resourceLabel,
    required this.expiresAt,
  });

  final String attemptId;
  final String clientLabel;
  final String resourceLabel;
  final DateTime expiresAt;
}

class CapturedPhoto {
  const CapturedPhoto(this.path, this.capturedAt);

  final String path;
  final DateTime capturedAt;
}

class ApiFailure implements Exception {
  const ApiFailure(this.code, this.message, {this.statusCode});

  final String code;
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}
