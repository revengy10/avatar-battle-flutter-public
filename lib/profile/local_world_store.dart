import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import '../battle/endless_progress.dart';

/// Copy-on-write chunks and two manifests. A crash cannot expose half a save.
class LocalWorldStore {
  LocalWorldStore({this.directory});
  final Directory? directory;
  Future<Directory> _root() async =>
      (directory ??
              Directory(
                '${(await getApplicationSupportDirectory()).path}/world-v2',
              ))
          .create(recursive: true);

  Future<EndlessProgress?> read() async {
    final root = await _root();
    var existed = false;
    for (final name in ['current.json', 'previous.json']) {
      final file = File('${root.path}/$name');
      if (!await file.exists()) continue;
      existed = true;
      try {
        final raw = await file.readAsString();
        final manifest = jsonDecode(raw) as Map<String, dynamic>;
        final stars = <String, dynamic>{};
        final discovered = <int>[];
        final sites = <int>[];
        for (final name
            in (manifest.remove('chunks') as Map).values.cast<String>()) {
          if (!RegExp(r'^chunk-[0-9]+-[0-9]+\.json$').hasMatch(name)) {
            throw const FormatException('Invalid chunk name');
          }
          final chunk =
              jsonDecode(await File('${root.path}/$name').readAsString())
                  as Map;
          stars.addAll(Map<String, dynamic>.from(chunk['stars'] as Map));
          discovered.addAll((chunk['discovered'] as List).cast<int>());
          sites.addAll((chunk['sites'] as List).cast<int>());
        }
        final result = EndlessProgress.fromJson({
          ...manifest,
          'stars': stars,
          'discovered': discovered,
          'completedSites': sites,
        });
        if (name == 'previous.json') await _replace(root, 'current.json', raw);
        return result;
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    if (existed) {
      throw const FormatException('World save and backup could not be read');
    }
    return null;
  }

  Future<void> write(EndlessProgress progress) async {
    final root = await _root();
    final current = File('${root.path}/current.json');
    Map<String, dynamic> previous = {};
    String? previousRaw;
    if (await current.exists()) {
      try {
        previousRaw = await current.readAsString();
        previous = jsonDecode(previousRaw) as Map<String, dynamic>;
      } on FormatException {
        previousRaw = null;
      }
    }
    final chunks = <int, Map<String, dynamic>>{};
    Map<String, dynamic> chunk(int id) => chunks.putIfAbsent(
      id ~/ 256,
      () => {'stars': <String, int>{}, 'discovered': <int>[], 'sites': <int>[]},
    );
    for (final id in progress.discovered.toList()..sort()) {
      (chunk(id)['discovered'] as List<int>).add(id);
    }
    for (final entry
        in progress.stars.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key))) {
      (chunk(entry.key)['stars'] as Map<String, int>)[entry.key.toString()] =
          entry.value;
    }
    for (final id in progress.completedSites.toList()..sort()) {
      (chunk(id)['sites'] as List<int>).add(id);
    }
    final revision = DateTime.now().microsecondsSinceEpoch;
    final refs = <String, String>{};
    final oldRefs = previous['chunks'] is Map ? previous['chunks'] as Map : {};
    for (final entry in chunks.entries) {
      final key = '${entry.key}', data = jsonEncode(entry.value);
      final old = oldRefs[key];
      if (old is String &&
          RegExp(r'^chunk-[0-9]+-[0-9]+\.json$').hasMatch(old)) {
        final oldFile = File('${root.path}/$old');
        if (await oldFile.exists() && await oldFile.readAsString() == data) {
          refs[key] = old;
          continue;
        }
      }
      final name = 'chunk-$key-$revision.json';
      await File('${root.path}/$name').writeAsString(data, flush: true);
      refs[key] = name;
    }
    final metadata = progress.toJson()
      ..remove('stars')
      ..remove('discovered')
      ..remove('completedSites');
    if (previousRaw != null) {
      await _replace(root, 'previous.json', previousRaw);
    }
    await _replace(
      root,
      'current.json',
      jsonEncode({...metadata, 'chunks': refs}),
    );
    // Both generations remain recoverable; discard orphaned/older chunks.
    final retained = {...refs.values, ...oldRefs.values.whereType<String>()};
    await for (final file in root.list()) {
      final name = file.uri.pathSegments.last;
      if (name.startsWith('chunk-') && !retained.contains(name)) {
        try {
          await file.delete();
        } on FileSystemException {
          /* Retry next save. */
        }
      }
    }
  }

  Future<void> _replace(Directory root, String name, String value) async {
    final pending = File('${root.path}/$name.pending');
    await pending.writeAsString(value, flush: true);
    await pending.rename('${root.path}/$name');
  }
}
