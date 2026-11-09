import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reauth_mobile/model/verification_models.dart';
import 'package:reauth_mobile/repository/verification_api_repository.dart';

void main() {
  test('enrollment, claim and liveness use the backend contract', () async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path.endsWith('/enrollments')) {
        expect(request.method, 'POST');
        expect(
          jsonDecode(request.body)['enrollment_token'],
          'enrollment-code-123',
        );
        return http.Response(
          jsonEncode({
            'device_id': 'device-1',
            'access_token': 'mobile-secret',
            'expires_at': '2027-01-01T00:00:00Z',
          }),
          201,
        );
      }
      expect(request.headers['authorization'], 'Bearer mobile-secret');
      if (request.url.path.endsWith('/claim')) {
        expect(jsonDecode(request.body)['qr_payload'], 'reauth:v1:abc');
        return http.Response(
          jsonEncode({
            'attempt_id': 'attempt-1',
            'client_label': 'Демо',
            'resource_label': 'Профіль',
            'attempt_expires_at': '2027-01-01T00:05:00Z',
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      expect(request.headers['idempotency-key'], 'liveness-key-12345');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['status'], 'passed');
      expect(body['method_id'], 'guided-eyes-open-closed-open-v1');
      expect(body['completed_at'], '2026-11-03T10:00:00.000Z');
      return http.Response(
        jsonEncode({'attempt_id': 'attempt-1', 'next_step': 'capture_photos'}),
        200,
      );
    });
    final api = VerificationApiRepository(
      baseUrl: 'http://localhost:8000',
      client: client,
    );

    final device = await api.enroll(
      enrollmentToken: 'enrollment-code-123',
      deviceLabel: 'Phone',
    );
    final challenge = await api.claim(
      accessToken: device.accessToken,
      qrPayload: 'reauth:v1:abc',
    );
    final next = await api.reportLiveness(
      accessToken: device.accessToken,
      attemptId: challenge.attemptId,
      status: 'passed',
      idempotencyKey: 'liveness-key-12345',
      completedAt: DateTime.utc(2026, 11, 3, 10),
    );
    expect(next, 'capture_photos');
    expect(paths, [
      '/v1/mobile/enrollments',
      '/v1/mobile/challenges/claim',
      '/v1/mobile/attempts/attempt-1/liveness',
    ]);
    api.close();
  });

  test('evidence sends both JPEG parts and capture times', () async {
    final folder = await Directory.systemTemp.createTemp('reauth-mobile-test-');
    final face = File('${folder.path}/face.jpg');
    final action = File('${folder.path}/action.jpg');
    await face.writeAsBytes([1, 2, 3]);
    await action.writeAsBytes([4, 5, 6]);
    final client = MockClient((request) async {
      expect(request.url.path, '/v1/mobile/attempts/attempt-1/evidence');
      expect(request.headers['authorization'], 'Bearer mobile-secret');
      expect(request.headers['idempotency-key'], 'evidence-key-12345');
      expect(
        request.headers['content-type'],
        startsWith('multipart/form-data'),
      );
      expect(request.body, contains('name="face_photo"'));
      expect(request.body, contains('name="action_photo"'));
      expect(request.body, contains('name="face_captured_at"'));
      expect(request.body, contains('name="action_captured_at"'));
      expect(request.body, contains('image/jpeg'));
      return http.Response(
        '{"attempt_id":"attempt-1","state":"processing"}',
        202,
      );
    });
    final api = VerificationApiRepository(
      baseUrl: 'http://localhost:8000',
      client: client,
    );
    try {
      await api.sendEvidence(
        accessToken: 'mobile-secret',
        attemptId: 'attempt-1',
        idempotencyKey: 'evidence-key-12345',
        facePhoto: CapturedPhoto(face.path, DateTime.utc(2026, 11, 3, 10)),
        actionPhoto: CapturedPhoto(
          action.path,
          DateTime.utc(2026, 11, 3, 10, 0, 2),
        ),
      );
    } finally {
      api.close();
      await folder.delete(recursive: true);
    }
  });

  test('problem response preserves backend code and status', () async {
    final client = MockClient(
      (request) async =>
          http.Response('{"code":"request_expired","detail":"Expired"}', 410),
    );
    final api = VerificationApiRepository(
      baseUrl: 'http://localhost:8000',
      client: client,
    );
    try {
      await api.claim(accessToken: 'mobile-secret', qrPayload: 'reauth:v1:abc');
      fail('Expected ApiFailure');
    } on ApiFailure catch (error) {
      expect(error.statusCode, 410);
      expect(error.code, 'request_expired');
    } finally {
      api.close();
    }
  });
}
