import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

/// The only place that knows the backend URLs and JSON formats.
class VerificationApiRepository {
  VerificationApiRepository({required String baseUrl, http.Client? client})
    : _baseUrl = Uri.parse(baseUrl),
      _client = client ?? http.Client() {
    if (!_baseUrl.hasScheme || !_baseUrl.hasAuthority) {
      throw ArgumentError('API_BASE_URL must be an absolute HTTP(S) URL');
    }
    if (_baseUrl.scheme != 'http' && _baseUrl.scheme != 'https') {
      throw ArgumentError('API_BASE_URL must use HTTP or HTTPS');
    }
  }

  final Uri _baseUrl;
  final http.Client _client;

  Uri _url(String path) => _baseUrl.replace(
    path: '${_baseUrl.path.replaceFirst(RegExp(r'/$'), '')}$path',
  );

  Future<EnrollmentResult> enroll({
    required String enrollmentToken,
    required String deviceLabel,
  }) async {
    final body = await _postJson('/v1/mobile/enrollments', {
      'enrollment_token': enrollmentToken,
      'device_label': deviceLabel,
    }, expectedStatus: 201);
    return EnrollmentResult(
      deviceId: body['device_id'] as String,
      accessToken: body['access_token'] as String,
      expiresAt: DateTime.parse(body['expires_at'] as String).toUtc(),
    );
  }

  Future<ClaimedChallenge> claim({
    required String accessToken,
    required String qrPayload,
  }) async {
    final body = await _postJson(
      '/v1/mobile/challenges/claim',
      {'qr_payload': qrPayload},
      accessToken: accessToken,
      expectedStatus: 200,
    );
    return ClaimedChallenge(
      attemptId: body['attempt_id'] as String,
      clientLabel: body['client_label'] as String,
      resourceLabel: body['resource_label'] as String,
      expiresAt: DateTime.parse(body['attempt_expires_at'] as String).toUtc(),
    );
  }

  Future<String> reportLiveness({
    required String accessToken,
    required String attemptId,
    required String status,
    required String idempotencyKey,
    required DateTime completedAt,
  }) async {
    final body = await _postJson(
      '/v1/mobile/attempts/$attemptId/liveness',
      {
        'status': status,
        'method_id': 'guided-eyes-open-closed-open-v1',
        'sdk_version': 'google_mlkit_face_detection 0.15.1',
        'completed_at': completedAt.toUtc().toIso8601String(),
      },
      accessToken: accessToken,
      idempotencyKey: idempotencyKey,
      expectedStatus: 200,
    );
    return body['next_step'] as String;
  }

  Future<void> sendEvidence({
    required String accessToken,
    required String attemptId,
    required String idempotencyKey,
    required CapturedPhoto facePhoto,
    required CapturedPhoto actionPhoto,
  }) async {
    for (final photo in [facePhoto, actionPhoto]) {
      if (await File(photo.path).length() > 5 * 1024 * 1024) {
        throw const ApiFailure(
          'photo_too_large',
          'Фото завелике (максимум 5 МіБ).',
        );
      }
    }
    final request =
        http.MultipartRequest(
            'POST',
            _url('/v1/mobile/attempts/$attemptId/evidence'),
          )
          ..headers['Authorization'] = 'Bearer $accessToken'
          ..headers['Idempotency-Key'] = idempotencyKey
          ..fields['face_captured_at'] = facePhoto.capturedAt
              .toUtc()
              .toIso8601String()
          ..fields['action_captured_at'] = actionPhoto.capturedAt
              .toUtc()
              .toIso8601String();
    request.files.add(
      await http.MultipartFile.fromPath(
        'face_photo',
        facePhoto.path,
        filename: 'face.jpg',
        contentType: MediaType('image', 'jpeg'),
      ),
    );
    request.files.add(
      await http.MultipartFile.fromPath(
        'action_photo',
        actionPhoto.path,
        filename: 'action.jpg',
        contentType: MediaType('image', 'jpeg'),
      ),
    );
    final response = await _network(
      () async => http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 60)),
      ),
    );
    _parse(response, 202);
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body, {
    String? accessToken,
    String? idempotencyKey,
    required int expectedStatus,
  }) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (accessToken != null) headers['Authorization'] = 'Bearer $accessToken';
    if (idempotencyKey != null) headers['Idempotency-Key'] = idempotencyKey;
    final response = await _network(
      () => _client
          .post(_url(path), headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 20)),
    );
    return _parse(response, expectedStatus);
  }

  Future<T> _network<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on TimeoutException {
      throw const ApiFailure(
        'network_timeout',
        'Сервер не відповідає. Спробуйте ще раз.',
      );
    } on Exception {
      throw const ApiFailure('network_error', 'Немає з’єднання із сервером.');
    }
  }

  Map<String, dynamic> _parse(http.Response response, int expectedStatus) {
    Map<String, dynamic> body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } on Exception {
      throw const ApiFailure(
        'invalid_response',
        'Сервер повернув некоректну відповідь.',
      );
    }
    if (response.statusCode != expectedStatus) {
      throw ApiFailure(
        body['code'] as String? ?? 'request_failed',
        body['detail'] as String? ?? 'Сервер відхилив запит.',
        statusCode: response.statusCode,
      );
    }
    return body;
  }

  void close() => _client.close();
}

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
