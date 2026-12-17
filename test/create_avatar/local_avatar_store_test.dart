import 'dart:io';
import 'dart:typed_data';
import 'package:avatarx/create_avatar/local_avatar_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a new store restores completed fighters and ignores interrupted writes',
    () async {
      final root = await Directory.systemTemp.createTemp('avatar-save-test');
      addTearDown(() => root.delete(recursive: true));
      final store = LocalAvatarStore(directory: root);
      expect(await store.read(), isEmpty);
      await store.save('knight', Uint8List.fromList([1, 2, 3]));
      await File('${root.path}/knight.tmp').writeAsBytes([4]);
      final restored = await LocalAvatarStore(directory: root).read();
      expect(restored.keys, ['knight']);
      expect(restored['knight'], [1, 2, 3]);
      await store.save('knight', Uint8List.fromList([5, 6]));
      expect((await store.read())['knight'], [5, 6]);
      await store.save('not-a-fighter', Uint8List.fromList([7]));
      expect((await store.read()).length, 1);
    },
  );
}
