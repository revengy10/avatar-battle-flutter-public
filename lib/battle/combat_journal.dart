import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Bounded, device-only balance diagnostics. No photos, accounts or network.
class CombatJournal {
  static Future<void> _write = Future.value();
  static Future<File> _file() async => File(
    '${(await getApplicationSupportDirectory()).path}/combat-journal.json',
  );

  static Future<List<dynamic>> _read() async {
    final file = await _file();
    if (!await file.exists()) return [];
    try {
      return jsonDecode(await file.readAsString()) as List;
    } on FormatException {
      return [];
    }
  }

  static Future<void> record(Map<String, Object> result) {
    final next = _write.then<void>((_) async {
      final rows = await _read();
      rows.add({
        ...result,
        'flutter': const String.fromEnvironment(
          'FLUTTER_GIT_SHA',
          defaultValue: 'local',
        ),
        'unity': const String.fromEnvironment(
          'UNITY_GIT_SHA',
          defaultValue: 'local',
        ),
      });
      final file = await _file();
      final pending = File('${file.path}.pending');
      await pending.writeAsString(
        jsonEncode(
          rows.skip((rows.length - 30).clamp(0, rows.length)).toList(),
        ),
        flush: true,
      );
      await pending.rename(file.path);
    });
    // Optional diagnostics must never interrupt a fight or its rewards.
    _write = next.catchError(
      (Object error) => debugPrint('Combat journal: $error'),
    );
    return _write;
  }

  static Future<String> export() async {
    await _write;
    return const JsonEncoder.withIndent('  ').convert(await _read());
  }
}
