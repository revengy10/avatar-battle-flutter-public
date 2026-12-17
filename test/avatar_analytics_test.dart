import 'dart:typed_data';

import 'package:avatarx/create_avatar/style_batch_cubit.dart';
import 'package:avatarx/home/home_cubit.dart';
import 'package:avatarx/models/photo_response.dart';
import 'package:avatarx/repository/image_dimensions.dart';
import 'package:avatarx/repository/photo_repository.dart';
import 'package:avatarx/services/analytics/avatar_analytics.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

/// Captures every event the code logs so we can assert on names/params without
/// touching Firebase.
class _RecordingAnalytics implements AvatarAnalytics {
  final List<(String, Map<String, Object>?)> events = [];

  List<String> get names => [for (final e in events) e.$1];

  @override
  void log(String name, [Map<String, Object>? parameters]) {
    events.add((name, parameters));
  }
}

/// Fake repository: returns bytes on success, throws on [fail]. Only
/// [generateFastPreview] is exercised by these tests.
class _FakeRepo implements PhotoRepository {
  _FakeRepo({this.fail = false});
  final bool fail;

  @override
  Future<int?> fastGenerationEstimateSeconds() async => null;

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
    // A DioException drives HomeCubit's network-failure branch, which logs the
    // failure event without touching FirebaseCrashlytics (uninitialized here).
    if (fail) throw DioException(requestOptions: RequestOptions(path: '/fast'));
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<PhotoResponse> uploadPhoto(
    XFile image, {
    Function(String stage)? onProgressUpdate,
    String? selectedStyle,
    String? instruction,
    ImageDimensions? outputSize,
  }) => throw UnimplementedError();

  @override
  Future<String?> saveGeneratedAvatar(
    Uint8List bytes, {
    required String name,
  }) => throw UnimplementedError();
}

void main() {
  // Several plugins used further down the widget tree touch platform channels;
  // the binding makes those fail cleanly instead of throwing before the test
  // body runs.
  TestWidgetsFlutterBinding.ensureInitialized();

  HomeCubit buildCubit(_RecordingAnalytics analytics, {bool fail = false}) {
    final cubit = HomeCubit(_FakeRepo(fail: fail), ImagePicker(), analytics);
    cubit.setCapturedPhoto(XFile('dummy.png'));
    return cubit;
  }

  test('successful fast preview logs started -> completed', () async {
    final analytics = _RecordingAnalytics();
    final cubit = buildCubit(analytics);

    await cubit.selectStyle('knight');
    await pumpEventQueue();

    expect(analytics.names, [
      'avatar_generation_started',
      'avatar_generation_completed',
    ]);
  });

  test('failed fast preview logs started -> failed', () async {
    final analytics = _RecordingAnalytics();
    final cubit = buildCubit(analytics, fail: true);

    await cubit.selectStyle('knight');
    await pumpEventQueue();

    expect(analytics.names, [
      'avatar_generation_started',
      'avatar_generation_failed',
    ]);
  });

  test('generation events carry the style parameter', () async {
    final analytics = _RecordingAnalytics();
    final cubit = buildCubit(analytics);

    await cubit.selectStyle('knight');
    await pumpEventQueue();

    final started = analytics.events.firstWhere(
      (e) => e.$1 == 'avatar_generation_started',
    );
    expect(started.$2, isNotNull);
    expect(started.$2!.containsKey('style'), isTrue);
  });

  group('StyleBatchCubit (the live "Create Avatar Styles" flow)', () {
    test('exposes the first result before the batch has finished', () {
      final state = StyleBatchState(
        isGenerating: true,
        done: {
          HomeCubit.availableStyles.first: Uint8List.fromList([1, 2, 3]),
        },
      );

      expect(state.firstReadyStyle, HomeCubit.availableStyles.first);
      expect(state.isGenerating, isTrue);
    });

    test('exposes the most recently completed result in completion order', () {
      final first = HomeCubit.availableStyles.first;
      final second = HomeCubit.availableStyles[1];
      final state = StyleBatchState(
        isGenerating: true,
        done: {
          first: Uint8List.fromList([1]),
          second: Uint8List.fromList([2]),
        },
      );

      expect(state.latestReadyStyle, second);
    });

    test(
      'logs started, one completed per style, then batch_completed',
      () async {
        final analytics = _RecordingAnalytics();
        final cubit = StyleBatchCubit(_FakeRepo(), analytics);

        await cubit.generateAll(
          XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'dummy.png'),
        );

        expect(analytics.names.first, 'avatar_generation_started');
        expect(
          analytics.names
              .where((n) => n == 'avatar_generation_completed')
              .length,
          HomeCubit.availableStyles.length,
        );
        expect(analytics.names.last, 'avatar_batch_completed');
      },
    );

    test('logs a failure event when a style fails', () async {
      final analytics = _RecordingAnalytics();
      final cubit = StyleBatchCubit(_FakeRepo(fail: true), analytics);

      await cubit.generateAll(
        XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'dummy.png'),
      );

      expect(analytics.names.contains('avatar_generation_failed'), isTrue);
      expect(analytics.names.last, 'avatar_batch_completed');
    });
  });
}
