import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class BattlePreferences extends ChangeNotifier {
  static final instance = BattlePreferences._();
  BattlePreferences._();
  final _storage = const FlutterSecureStorage();
  double sound = .8, music = .5;
  bool reducedMotion = false, haptics = true;
  bool _loaded = false;
  Future<void> _writes = Future.value();

  Future<void> load() async {
    if (_loaded) return;
    try {
      final raw = await _storage.read(key: 'battle_preferences_v1');
      if (raw != null) {
        final data = jsonDecode(raw) as Map;
        sound = (data['sound'] as num).toDouble().clamp(0, 1);
        music = (data['music'] as num).toDouble().clamp(0, 1);
        reducedMotion = data['reducedMotion'] == true;
        haptics = data['haptics'] != false;
      }
      _loaded = true;
      notifyListeners();
    } catch (_) {
      /* Defaults remain usable if preferences cannot load. */
    }
  }

  Future<void> update({
    double? sound,
    double? music,
    bool? reducedMotion,
    bool? haptics,
  }) {
    this.sound = (sound ?? this.sound).clamp(0, 1);
    this.music = (music ?? this.music).clamp(0, 1);
    this.reducedMotion = reducedMotion ?? this.reducedMotion;
    this.haptics = haptics ?? this.haptics;
    _loaded = true;
    notifyListeners();
    final value = jsonEncode({
      'sound': this.sound,
      'music': this.music,
      'reducedMotion': this.reducedMotion,
      'haptics': this.haptics,
    });
    final next = _writes.then(
      (_) => _storage.write(key: 'battle_preferences_v1', value: value),
    );
    _writes = next.catchError((Object _) {});
    return next;
  }
}
