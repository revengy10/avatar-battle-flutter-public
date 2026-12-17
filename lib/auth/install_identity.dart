import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:injectable/injectable.dart';
import 'package:uuid/uuid.dart';

/// The app has no sign-in screen, so an account is identified by an install id
/// and a secret generated on first launch and kept in secure storage.
///
/// Unlike Glow Up, these entries are deliberately NOT iCloud-synchronizable:
/// a reinstall is meant to start a fresh account, and main.dart wipes secure
/// storage on a fresh install, which drops this pair with it.
@singleton
class InstallIdentity {
  static const _kInstallIdKey = 'avatarx_install_id';
  static const _kSecretKey = 'avatarx_install_secret';
  static const _secretBytes = 32;

  final FlutterSecureStorage _storage;

  InstallIdentity(this._storage);

  String? _cachedInstallId;
  String? _cachedSecret;

  Future<String> installId() async {
    _cachedInstallId ??= await _readOrCreate(
      _kInstallIdKey,
      () => const Uuid().v4(),
    );
    return _cachedInstallId!;
  }

  Future<String> secret() async {
    _cachedSecret ??= await _readOrCreate(_kSecretKey, _generateSecret);
    return _cachedSecret!;
  }

  Future<String> _readOrCreate(String key, String Function() create) async {
    final existing = await _storage.read(key: key);
    if (existing != null && existing.isNotEmpty) return existing;
    final created = create();
    await _storage.write(key: key, value: created);
    return created;
  }

  static String _generateSecret() {
    final random = Random.secure();
    final bytes = List<int>.generate(_secretBytes, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}
