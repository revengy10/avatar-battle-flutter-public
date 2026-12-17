import 'dart:convert';
import 'dart:math';

import 'package:avatarx/data/services/avatar_service.dart';
import 'package:avatarx/podo/avatar.dart';
import 'package:injectable/injectable.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../battle/roster.dart' show kMinLevel;
import '../battle/endless_progress.dart';
import 'local_world_store.dart';

abstract class ProfileRepository {
  Future<EndlessProgress> worldProgress();
  Future<void> setWorldProgress(EndlessProgress progress);
  Future<String> exportWorld() async =>
      jsonEncode((await worldProgress()).toJson());
  Future<void> restoreWorld(String data) => setWorldProgress(
    EndlessProgress.fromJson(jsonDecode(data) as Map<String, dynamic>),
  );
  Future<bool> hasSeenOnboarding();
  Future<void> markOnboardingSeen();
  Future<int> battleLevel();
  Future<void> setBattleLevel(int level);
  Future<Map<int, int>> battleStars();
  Future<void> setBattleStars(Map<int, int> stars);
  Future<int> masteryXp(String fighter);
  Future<void> setMasteryXp(String fighter, int xp);
  Future<bool> isSignedIn();
  Future<List<Avatar>> getAvatars();
  Future<void> deleteAvatar(String id);
}

@Injectable(as: ProfileRepository)
class ProfileRepositoryImpl extends ProfileRepository {
  /// Onboarding is shown once per install. The key lives in secure storage,
  /// which main.dart wipes on a genuine fresh install — so a reinstall replays
  /// onboarding, matching the "reinstall resets identity" rule.
  static const String _onboardingSeenKey = 'onboarding_seen';

  /// Legacy progress remains available for migration and Keychain recovery.
  /// Reinstallation no longer deliberately deletes these progress keys.
  static const String _battleLevelKey = 'battle_level';
  static const String _battleStarsKey = 'battle_stars_v1';
  static const String _masteryKey = 'character_mastery_v1';
  static const String _worldKey = 'endless_world_v1';

  final _worldStore = LocalWorldStore();
  DateTime? _lastRecovery;
  int? _lastRecoveryXp;
  Future<void> _worldWrite = Future.value();
  final AvatarService _avatarService;
  final FlutterSecureStorage _storage;

  ProfileRepositoryImpl(this._avatarService, this._storage);

  @override
  Future<EndlessProgress> worldProgress() async {
    try {
      final local = await _worldStore.read();
      if (local != null) return local;
    } catch (_) {
      // A Keychain checkpoint is the second recovery source, never a reset.
      final recovery = await _storage.read(key: _worldKey);
      if (recovery == null) rethrow;
      return EndlessProgress.fromJson(
        jsonDecode(recovery) as Map<String, dynamic>,
      );
    }
    final raw = await _storage.read(key: _worldKey);
    if (raw != null) {
      return EndlessProgress.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    }
    final progress = EndlessProgress.migrate(
      seed: Random.secure().nextInt(0x7fffffff),
      legacyLevel: await battleLevel(),
      legacyStars: await battleStars(),
    );
    await setWorldProgress(progress);
    return progress;
  }

  @override
  Future<void> setWorldProgress(EndlessProgress progress) {
    final next = _worldWrite.then((_) async {
      await _worldStore.write(progress);
      final now = DateTime.now();
      if (_lastRecovery == null ||
          progress.xp != _lastRecoveryXp ||
          now.difference(_lastRecovery!).inSeconds >= 60) {
        await _storage.write(
          key: _worldKey,
          value: jsonEncode(progress.toJson()),
        );
        _lastRecovery = now;
        _lastRecoveryXp = progress.xp;
      }
    });
    _worldWrite = next.catchError((Object _) {});
    return next;
  }

  @override
  Future<void> restoreWorld(String data) async {
    final restored = EndlessProgress.fromJson(
      jsonDecode(data) as Map<String, dynamic>,
    );
    _lastRecovery = null;
    await setWorldProgress(restored);
  }

  @override
  Future<bool> hasSeenOnboarding() async {
    final seen = await _storage.read(key: _onboardingSeenKey);
    return seen == 'true';
  }

  @override
  Future<void> markOnboardingSeen() {
    return _storage.write(key: _onboardingSeenKey, value: 'true');
  }

  @override
  Future<int> battleLevel() async {
    final raw = await _storage.read(key: _battleLevelKey);
    final parsed = int.tryParse(raw ?? '') ?? kMinLevel;
    return max(kMinLevel, parsed);
  }

  @override
  Future<void> setBattleLevel(int level) {
    return _storage.write(
      key: _battleLevelKey,
      value: max(kMinLevel, level).toString(),
    );
  }

  @override
  Future<Map<int, int>> battleStars() async {
    final raw = await _storage.read(key: _battleStarsKey);
    if (raw == null) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const {};
      return {
        for (final entry in decoded.entries)
          if (int.tryParse(entry.key) case final level? when level >= kMinLevel)
            level: (entry.value as num?)?.toInt().clamp(0, 3) ?? 0,
      };
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<void> setBattleStars(Map<int, int> stars) {
    final safe = {
      for (final entry in stars.entries)
        if (entry.key >= kMinLevel)
          entry.key.toString(): entry.value.clamp(0, 3),
    };
    return _storage.write(key: _battleStarsKey, value: jsonEncode(safe));
  }

  Future<Map<String, int>> _masteryMap() async {
    final raw = await _storage.read(key: _masteryKey);
    if (raw == null) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const {};
      return {
        for (final entry in decoded.entries)
          if (entry.value is num)
            entry.key: (entry.value as num).toInt().clamp(0, 1000000),
      };
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<int> masteryXp(String fighter) async {
    final mastery = await _masteryMap();
    return mastery[fighter] ?? 0;
  }

  @override
  Future<void> setMasteryXp(String fighter, int xp) async {
    final mastery = await _masteryMap();
    final updated = Map<String, int>.of(mastery)
      ..[fighter] = xp.clamp(0, 1000000);
    await _storage.write(key: _masteryKey, value: jsonEncode(updated));
  }

  @override
  Future<bool> isSignedIn() async {
    final token = await _storage.read(key: 'access_token');
    return token != null;
  }

  @override
  Future<List<Avatar>> getAvatars() async {
    return _avatarService.getAvatars();
  }

  @override
  Future<void> deleteAvatar(String id) async {
    return _avatarService.deleteAvatar(id);
  }
}
