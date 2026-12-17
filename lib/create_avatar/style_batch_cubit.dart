import 'dart:convert';
import 'local_avatar_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:injectable/injectable.dart';
import 'package:avatarx/home/home_cubit.dart';
import 'package:avatarx/repository/photo_repository.dart';
import 'package:avatarx/services/analytics/avatar_analytics.dart';

class StyleBatchState extends Equatable {
  final bool isGenerating;

  /// style key -> generated fast-preview bytes.
  final Map<String, Uint8List> done;

  /// style keys that failed to generate.
  final Set<String> failed;
  final int? estimateSeconds;

  const StyleBatchState({
    this.isGenerating = false,
    this.done = const {},
    this.failed = const {},
    this.estimateSeconds,
  });

  int get total => HomeCubit.availableStyles.length;

  int get completed => done.length + failed.length;

  /// First generated fighter in roster order. This becomes available while
  /// the rest of the sequential batch is still running.
  String? get firstReadyStyle =>
      HomeCubit.availableStyles.where(done.containsKey).firstOrNull;

  /// Most recently completed fighter. [done] preserves insertion order, so
  /// this follows completion order rather than roster order and lets the UI
  /// put each new result on screen as soon as it arrives.
  String? get latestReadyStyle => done.isEmpty ? null : done.keys.last;

  /// Bytes for any style key the UI might show.
  ///
  /// Kept as its own name even though it is now just [done]: the create
  /// screen reads it in half a dozen places, and the pair with
  /// [displayStyles] is what makes "what the grid shows" one idea rather
  /// than two.
  Map<String, Uint8List> get displayBytes => done;

  /// Every fighter with an image ready to show, in roster order.
  List<String> get displayStyles => [
    ...HomeCubit.availableStyles.where(done.containsKey),
  ];

  StyleBatchState copyWith({
    bool? isGenerating,
    Map<String, Uint8List>? done,
    Set<String>? failed,
    int? estimateSeconds,
  }) => StyleBatchState(
    isGenerating: isGenerating ?? this.isGenerating,
    done: done ?? this.done,
    failed: failed ?? this.failed,
    estimateSeconds: estimateSeconds ?? this.estimateSeconds,
  );

  @override
  List<Object?> get props => [isGenerating, done, failed, estimateSeconds];
}

/// Builds the whole fighter grid from a single photo, emitting progress as
/// each fighter arrives.
///
/// One request per fighter, and each returns a finished full-body pixel-art
/// character wearing that archetype's gear. Nothing is assembled locally: the
/// head-onto-sprite composite this used to do is gone, because positioning a
/// generated head on authored art by hand is what shipped broken.
@injectable
class StyleBatchCubit extends Cubit<StyleBatchState> {
  final PhotoRepository _repository;
  final AvatarAnalytics _analytics;
  CancelToken? _cancelToken;

  @override
  Future<void> close() {
    _cancelToken?.cancel('Generation screen closed');
    return super.close();
  }

  StyleBatchCubit(this._repository, this._analytics)
    : super(const StyleBatchState());

  void restore(Map<String, Uint8List> avatars) {
    emit(StyleBatchState(done: Map.of(avatars)));
  }

  Future<void> generateAll(XFile photo) => _generate(photo, retry: false);

  Future<void> regenerateOne(XFile photo, String style) {
    if (!HomeCubit.availableStyles.contains(style)) return Future.value();
    return _generate(photo, retry: true, onlyStyle: style);
  }

  Future<void> retryFailed(XFile photo) => _generate(photo, retry: true);

  void _log(String event, Map<String, Object> values) {
    try {
      _analytics.log(event, values);
    } catch (_) {
      /* Telemetry must not interrupt generation. */
    }
  }

  Future<int?> _estimate(int? fallback) async {
    try {
      return await _repository.fastGenerationEstimateSeconds().timeout(
            const Duration(seconds: 2),
          ) ??
          fallback;
    } catch (_) {
      return fallback;
    }
  }

  Future<void> _generate(
    XFile photo, {
    required bool retry,
    String? onlyStyle,
  }) async {
    if (state.isGenerating) return;
    final fighters = onlyStyle != null
        ? [onlyStyle]
        : retry
        ? HomeCubit.availableStyles.where(state.failed.contains).toList()
        : HomeCubit.availableStyles;
    if (fighters.isEmpty) return;
    final done = retry
        ? Map<String, Uint8List>.of(state.done)
        : <String, Uint8List>{};
    final failed = retry ? Set<String>.of(state.failed) : <String>{};
    failed.removeAll(fighters);
    var estimateSeconds = state.estimateSeconds;
    emit(
      StyleBatchState(
        isGenerating: true,
        done: Map.of(done),
        failed: Set.of(failed),
        estimateSeconds: estimateSeconds,
      ),
    );
    estimateSeconds = await _estimate(estimateSeconds);
    if (isClosed) return;
    _cancelToken = CancelToken();
    emit(
      StyleBatchState(
        isGenerating: true,
        done: Map.of(done),
        failed: Set.of(failed),
        estimateSeconds: estimateSeconds,
      ),
    );
    String? preparedImageBase64;

    _log('avatar_generation_started', {'style_count': fighters.length});

    // ONE request per fighter, and each one comes back finished.
    //
    // The shape before this was a single head generation plus a local
    // composite per fighter — cheaper, but it placed the head on the body
    // ourselves, and that placement is exactly what shipped broken. The
    // generator draws the whole character now, so the cost is one request per
    // roster entry (three, against a 60/hour throttle) and nothing has to be
    // positioned by us.
    //
    // Sequential rather than parallel: emitting one finished fighter at a
    // time is what fills the grid progressively instead of leaving it empty
    // and then filling it all at once.
    for (final fighter in fighters) {
      if (isClosed) return;
      try {
        preparedImageBase64 ??= await compute(
          base64Encode,
          await photo.readAsBytes(),
        );
        if (isClosed) return;
        done[fighter] = await _repository.generateFastPreview(
          photo,
          style: HomeCubit.baseStyleFor(fighter),
          instruction: HomeCubit.warriorPromptFor(fighter),
          frameSubject: true,
          cancelToken: _cancelToken,
          preparedImageBase64: preparedImageBase64,
        );
        try {
          await LocalAvatarStore().save(fighter, done[fighter]!);
        } catch (_) {
          _log('avatar_local_save_failed', {'style': fighter});
        }
        _log('avatar_generation_completed', {'style': fighter});
      } catch (error) {
        failed.add(fighter);
        _log('avatar_generation_failed', {
          'style': fighter,
          'error_type': error.runtimeType.toString(),
          if (error is DioException) 'status': error.response?.statusCode ?? 0,
        });
      }
      if (isClosed) return;
      emit(
        StyleBatchState(
          isGenerating: true,
          done: Map.of(done),
          failed: Set.of(failed),
          estimateSeconds: estimateSeconds,
        ),
      );
      estimateSeconds = await _estimate(estimateSeconds);
      if (isClosed) return;
    }

    _log('avatar_batch_completed', {
      'done': done.length,
      'failed': failed.length,
    });

    emit(
      StyleBatchState(
        isGenerating: false,
        done: Map.of(done),
        failed: Set.of(failed),
        estimateSeconds: estimateSeconds,
      ),
    );
  }
}
