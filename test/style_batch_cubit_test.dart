import 'dart:typed_data';
import 'package:avatarx/create_avatar/style_batch_cubit.dart';
import 'package:avatarx/home/home_cubit.dart';
import 'package:avatarx/repository/photo_repository.dart';
import 'package:avatarx/repository/image_dimensions.dart';
import 'package:avatarx/services/analytics/avatar_analytics.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

class _Photos extends Fake implements PhotoRepository {
  int calls = 0;
  bool failSecond = true;
  @override
  Future<int?> fastGenerationEstimateSeconds() async =>
      throw StateError('storage unavailable');
  @override
  Future<Uint8List> generateFastPreview(
    XFile image, {
    required String style,
    String? instruction,
    CancelToken? cancelToken,
    ImageDimensions? outputSize,
    bool frameSubject = false,
    String? preparedImageBase64,
  }) async {
    calls++;
    if (failSecond && calls == 2) throw StateError('one failed request');
    return Uint8List.fromList([calls]);
  }
}

class _BrokenAnalytics extends AvatarAnalytics {
  @override
  void log(String name, [Map<String, Object>? parameters]) =>
      throw StateError('analytics unavailable');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'one request failure and telemetry failure do not stop remaining fighters; retry preserves successes',
    () async {
      final repository = _Photos();
      final cubit = StyleBatchCubit(repository, _BrokenAnalytics());
      final photo = XFile.fromData(Uint8List.fromList([1, 2, 3]));
      await cubit.generateAll(photo);
      expect(cubit.state.isGenerating, isFalse);
      expect(cubit.state.done.length, HomeCubit.availableStyles.length - 1);
      expect(cubit.state.failed, {HomeCubit.availableStyles[1]});
      final first = cubit.state.done[HomeCubit.availableStyles.first];
      repository.failSecond = false;
      await cubit.retryFailed(photo);
      expect(repository.calls, HomeCubit.availableStyles.length + 1);
      expect(cubit.state.failed, isEmpty);
      expect(cubit.state.done.length, HomeCubit.availableStyles.length);
      expect(cubit.state.done[HomeCubit.availableStyles.first], same(first));
      expect(cubit.state.isGenerating, isFalse);
      final before = Map<String, Uint8List>.of(cubit.state.done);
      final callsBefore = repository.calls;
      final selected = HomeCubit.availableStyles.last;
      await cubit.regenerateOne(photo, selected);
      expect(repository.calls, callsBefore + 1);
      for (final style in HomeCubit.availableStyles) {
        if (style != selected) {
          expect(cubit.state.done[style], same(before[style]));
        }
      }
      expect(cubit.state.done[selected], isNot(same(before[selected])));
      await cubit.close();
    },
  );
}
