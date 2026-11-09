import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../model/verification_models.dart';

/// Keeps the mobile bearer out of ordinary preferences and UI state.
class DeviceCredentialsStore {
  DeviceCredentialsStore(this._storage);

  final FlutterSecureStorage _storage;

  static const _tokenKey = 'device_access_token';
  static const _idKey = 'device_id';
  static const _expiresKey = 'device_expires_at';

  Future<EnrollmentResult?> read() async {
    final token = await _storage.read(key: _tokenKey);
    final id = await _storage.read(key: _idKey);
    final expiresText = await _storage.read(key: _expiresKey);
    final expires = DateTime.tryParse(expiresText ?? '');
    if (token == null ||
        id == null ||
        expires == null ||
        !expires.isAfter(DateTime.now().toUtc())) {
      await clear();
      return null;
    }
    return EnrollmentResult(
      deviceId: id,
      accessToken: token,
      expiresAt: expires,
    );
  }

  Future<void> save(EnrollmentResult result) async {
    await _storage.write(key: _tokenKey, value: result.accessToken);
    await _storage.write(key: _idKey, value: result.deviceId);
    await _storage.write(
      key: _expiresKey,
      value: result.expiresAt.toIso8601String(),
    );
  }

  Future<void> clear() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _idKey);
    await _storage.delete(key: _expiresKey);
  }
}
