import 'package:avatarx/data/services/api_client.dart';
import 'package:avatarx/data/services/auth_exceptions.dart';
import 'package:avatarx/podo/avatar.dart';
import 'package:injectable/injectable.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:dio/dio.dart';
import 'dart:developer' as developer;

@singleton
class AvatarService {
  final ApiClient _apiClient;
  final FlutterSecureStorage _storage;

  AvatarService(this._apiClient, this._storage);

  Future<List<Avatar>> getAvatars() async {
    try {
      final token = await _storage.read(key: 'access_token');
      final response = await _apiClient.client.get(
        '/api/avatar-battle/avatars/',
        options: token != null
            ? Options(headers: {'Authorization': 'Bearer $token'})
            : null,
      );

      if (response.statusCode == 200) {
        final List<dynamic> data = response.data;
        return data.map((json) => Avatar.fromJson(json)).toList();
      } else {
        throw Exception('Failed to fetch avatars: ${response.statusCode}');
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw AuthExpiredException();
      }
      developer.log('AvatarService Fetch Error: $e');
      throw Exception('Network error fetching avatars');
    } catch (e) {
      developer.log('AvatarService Fetch Error: $e');
      throw Exception('Network error fetching avatars');
    }
  }

  Future<void> deleteAvatar(String id) async {
    try {
      final token = await _storage.read(key: 'access_token');
      final response = await _apiClient.client.delete(
        '/api/avatar-battle/avatars/$id/',
        options: token != null
            ? Options(headers: {'Authorization': 'Bearer $token'})
            : null,
      );

      if (response.statusCode != 204 && response.statusCode != 200) {
        throw Exception('Failed to delete avatar: ${response.statusCode}');
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw AuthExpiredException();
      }
      developer.log('AvatarService Delete Error: $e');
      throw Exception('Network error deleting avatar');
    }
  }
}
