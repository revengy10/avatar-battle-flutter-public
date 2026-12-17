import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import '../home/home_cubit.dart';

/// Independent atomic files: an interrupted batch retains completed fighters.
class LocalAvatarStore {
  LocalAvatarStore({this.directory});
  final Directory? directory;
  Future<Directory> _root() async =>
      (directory ??
              Directory(
                '${(await getApplicationSupportDirectory()).path}/fighter-gallery-v1',
              ))
          .create(recursive: true);

  Future<void> save(String style, Uint8List bytes) async {
    if (!HomeCubit.availableStyles.contains(style) || bytes.isEmpty) return;
    final root = await _root();
    final temporary = File('${root.path}/$style.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename('${root.path}/$style.png');
  }

  Future<Map<String, Uint8List>> read() async {
    final root = await _root();
    final result = <String, Uint8List>{};
    for (final style in HomeCubit.availableStyles) {
      try {
        final bytes = await File('${root.path}/$style.png').readAsBytes();
        if (bytes.isNotEmpty) result[style] = bytes;
      } on FileSystemException {
        /* Missing entries can be generated later. */
      }
    }
    return result;
  }
}
