import 'package:avatarx/data/services/api_client.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:injectable/injectable.dart';
import 'dart:developer' as developer;

@singleton
class AuthService {
  final ApiClient _apiClient;
  final FlutterSecureStorage _storage;

  AuthService(this._apiClient, this._storage);
  // Google/Apple sign-in still points at avatarx: the new backend has no
  // such endpoints, and this whole flow is removed in the sign-in PR.
  Future<void> loginWithGoogle(String idToken) async {
    try {
      final response = await _apiClient.client.post(
        '/api/avatarx/auth/google/',
        data: {'id_token': idToken},
      );

      if (response.statusCode == 200) {
        await _saveTokens(response.data);
      } else {
        throw Exception('Failed to login with Google: ${response.statusCode}');
      }
    } catch (e) {
      developer.log('AuthService Google Login Error: $e');
      rethrow;
    }
  }

  Future<void> loginWithApple(String authCode, {bool isIos = true}) async {
    try {
      final response = await _apiClient.client.post(
        '/api/avatarx/auth/apple/',
        data: {'code': authCode, 'is_ios': isIos},
      );

      if (response.statusCode == 200) {
        await _saveTokens(response.data);
      } else {
        throw Exception('Failed to login with Apple: ${response.statusCode}');
      }
    } catch (e) {
      developer.log('AuthService Apple Login Error: $e');
      rethrow;
    }
  }

  /// Accountless identity: the per-install device id is traded for a backend
  /// session, so nothing needs an account to save avatars.
  Future<void> loginWithDevice(String installId, String secret) async {
    try {
      final response = await _apiClient.client.post(
        '/api/avatar-battle/auth/device/',
        data: {'install_id': installId, 'secret': secret},
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        await _saveTokens(response.data);
      } else {
        throw Exception('Failed to claim account: ${response.statusCode}');
      }
    } catch (e) {
      developer.log('AuthService Device Login Error: $e');
      rethrow;
    }
  }

  Future<void> _saveTokens(Map<String, dynamic> data) async {
    final accessToken = data['access'];
    final refreshToken = data['refresh'];
    final profileId = data['profile_id']; // Optional usage

    if (accessToken != null) {
      await _storage.write(key: 'access_token', value: accessToken);
    }
    if (refreshToken != null) {
      await _storage.write(key: 'refresh_token', value: refreshToken);
    }
    if (profileId != null) {
      await _storage.write(key: 'profile_id', value: profileId.toString());
    }
  }

  Future<void> logout() async {
    await _storage.delete(key: 'access_token');
    await _storage.delete(key: 'refresh_token');
    await _storage.delete(key: 'profile_id');
  }
}
