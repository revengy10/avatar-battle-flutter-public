import 'dart:convert';
import 'dart:async';
import 'dart:developer';
import 'dart:ui' as ui;
import 'package:avatarx/data/services/api_client.dart';
import 'package:avatarx/data/services/auth_exceptions.dart';
import 'package:avatarx/repository/image_dimensions.dart';
import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:injectable/injectable.dart';
import 'package:avatarx/models/photo_response.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:avatarx/battle/chroma_key.dart';

export 'package:avatarx/data/services/auth_exceptions.dart';

@LazySingleton()
class PhotoRepository {
  final ApiClient _apiClient;
  final FlutterSecureStorage _storage;

  PhotoRepository(this._apiClient) : _storage = const FlutterSecureStorage();

  /// Full-body pixel-art canvas, with the original 3:4 aspect ratio.
  /// Keep enough resolution for facial likeness and clean equipment edges;
  /// the prompt controls pixel-art styling, not an undersized output canvas.
  static const int _spriteWidth = 768;
  static const int _spriteHeight = 1024;
  static const String _fastGenerationSamplesKey =
      'avatar_fast_generation_samples_768x1024_v4';
  static const int _maxFastGenerationSamples = 7;
  // Learn current end-to-end timings without mixing in the low-res samples.
  static const int _measuredBootstrapSeconds = 5;
  List<int> _fastSamples = [];
  Future<void>? _loadingFastSamples;
  Future<void> _pendingTimingWrite = Future<void>.value();

  Future<void> _loadFastSamples() => _loadingFastSamples ??= _readFastSamples();

  Future<void> _readFastSamples() async {
    try {
      final raw = await _storage
          .read(key: _fastGenerationSamplesKey)
          .timeout(const Duration(seconds: 1));
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _fastSamples = decoded
            .whereType<num>()
            .map((n) => n.toInt())
            .where((n) => n > 0)
            .toList();
        if (_fastSamples.length > _maxFastGenerationSamples) {
          _fastSamples = _fastSamples.sublist(
            _fastSamples.length - _maxFastGenerationSamples,
          );
        }
      }
    } catch (_) {
      // Optional timing history must never hold generation behind Keychain.
    }
  }

  /// Median of recent successful, user-visible generation times. A median is
  /// stable when one provider request gets stuck in a queue, unlike a mean.
  Future<int?> fastGenerationEstimateSeconds() async {
    try {
      await _loadFastSamples();
      final samples = List<int>.of(_fastSamples)..sort();
      if (samples.isEmpty) return _measuredBootstrapSeconds;
      final middle = samples.length ~/ 2;
      final medianMs = samples.length.isOdd
          ? samples[middle]
          : ((samples[middle - 1] + samples[middle]) / 2).round();
      return (medianMs / 1000).ceil().clamp(1, 600);
    } catch (_) {
      return _measuredBootstrapSeconds;
    }
  }

  Future<void> _recordFastGenerationDuration(Duration duration) async {
    await _loadFastSamples();
    _fastSamples.add(duration.inMilliseconds);
    if (_fastSamples.length > _maxFastGenerationSamples) {
      _fastSamples.removeAt(0);
    }
    final value = jsonEncode(_fastSamples);
    // Serialize persistence in the background; showing an avatar never waits.
    _pendingTimingWrite = _pendingTimingWrite
        .then(
          (_) => _storage.write(key: _fastGenerationSamplesKey, value: value),
        )
        .catchError((Object error) {
          log('FAST timing persistence failed: $error');
        });
  }

  Future<PhotoResponse> uploadPhoto(
    XFile image, {
    Function(String stage)? onProgressUpdate,
    String? selectedStyle,
    String? instruction,
    ImageDimensions? outputSize,
  }) async {
    final fileBytes = await image.readAsBytes();
    final imageSize = await _decodeImageSize(fileBytes);
    final lowResolutionSize =
        outputSize ??
        calculateLowResolutionImageDimensions(
          sourceWidth: imageSize.width,
          sourceHeight: imageSize.height,
        );

    log('Uploading photo to custom backend...');
    log(
      'Detected input image size: ${imageSize.width}x${imageSize.height}; '
      'requesting ${lowResolutionSize.width}x${lowResolutionSize.height}.',
    );

    try {
      onProgressUpdate?.call('processing');

      // Prepare payload for Custom Backend
      final requestBody = <String, dynamic>{
        "workflow": "AvatarX",
        "avatarx-lora": selectedStyle ?? "American_Cartoon",
        "img_width": lowResolutionSize.width.toString(),
        "img_height": lowResolutionSize.height.toString(),
        "image": base64Encode(fileBytes),
      };
      if (instruction != null && instruction.isNotEmpty) {
        requestBody["avatarx-instruction"] = instruction;
      }

      onProgressUpdate?.call('generating');

      // Backend handles waiting for generation now (up to 300s)
      final token = await _storage.read(key: 'access_token');
      final response = await _apiClient.client.post(
        '/api/avatar-battle/generate-avatar/',
        data: requestBody,
        options: Options(
          headers: token != null ? {'Authorization': 'Bearer $token'} : null,
          sendTimeout: const Duration(minutes: 1),
          receiveTimeout: const Duration(
            minutes: 5,
          ), // Long timeout for generation
        ),
      );

      if (response.statusCode == 200) {
        onProgressUpdate?.call('almostReady');

        final data = response.data['image'];
        // Map backend Avatar response to PhotoResponse
        return PhotoResponse(
          uid: data['id'].toString(), // Avatar ID
          image: null,
          outputPath: data['url'],
        );
      } else {
        throw Exception('Server error: ${response.statusCode}');
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        log('Upload failed: 401 Unauthorized');
        throw AuthExpiredException();
      }
      log('Upload/Generation failed: $e');
      rethrow;
    } catch (e) {
      log('Upload/Generation failed: $e');
      rethrow;
    }
  }

  Future<Uint8List> generateFastPreview(
    XFile image, {
    required String style,
    String? instruction,
    CancelToken? cancelToken,
    ImageDimensions? outputSize,
    bool frameSubject = false,
    // Reuse unchanged source bytes across the style batch; no recompression.
    String? preparedImageBase64,
  }) async {
    final encodedImage =
        preparedImageBase64 ?? base64Encode(await image.readAsBytes());

    // The caller may ask for a different framing (the battle face does), but
    // the sprite aspect is the default because it is what the gallery shows.
    final width = outputSize?.width ?? _spriteWidth;
    final height = outputSize?.height ?? _spriteHeight;

    final fields = <String, dynamic>{
      'avatarx_lora': style,
      // Strings, not integers: the cog container answers 422 for numeric
      // img_width / img_height.
      'img_width': '$width',
      'img_height': '$height',
      if (instruction != null && instruction.isNotEmpty)
        'avatarx_instruction': instruction,
    };

    log('FAST REQ lora="$style" size=${width}x$height');

    final token = await _storage.read(key: 'access_token');
    final options = Options(
      headers: token != null ? {'Authorization': 'Bearer $token'} : null,
      sendTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 60),
    );
    final stopwatch = Stopwatch()..start();

    try {
      // Avatar Battle accepts JSON; multipart belongs to the AvatarX endpoint.
      final response = await _apiClient.client.post(
        '/api/avatar-battle/generate-avatar-fast/',
        data: {...fields, 'image': encodedImage},
        cancelToken: cancelToken,
        options: options,
      );

      log(
        'FAST RES elapsed=${stopwatch.elapsedMilliseconds}ms '
        'server=${response.headers.value('server-timing') ?? 'unavailable'}',
      );

      if (response.statusCode != 200) {
        throw Exception('Server error: ${response.statusCode}');
      }

      final outputImage = response.data['output_image'] as String?;
      if (outputImage == null || outputImage.isEmpty) {
        throw Exception('Missing output_image in fast preview response');
      }
      // The generator returns the whole fighter now, so cutting the backdrop
      // is all that happens here. The head-onto-sprite composite that used to
      // follow it is gone: it positioned a generated head by hand and got it
      // wrong (see HomeCubit.warriorPromptFor).
      //
      // [frameSubject] is off by default on purpose. The battle poses are
      // generated as a set and the scene lines them up against each other, so
      // cropping each one to its own subject would shift them apart frame by
      // frame. Only the pictures shown on their own ask for it.
      final processingTimer = Stopwatch()..start();
      final result = await compute(
        frameSubject ? cutAndFrameSubject : cutChromaKey,
        base64Decode(outputImage),
      );
      processingTimer.stop();
      log('FAST LOCAL processing=${processingTimer.elapsedMilliseconds}ms');
      stopwatch.stop();
      unawaited(_recordFastGenerationDuration(stopwatch.elapsed));
      log('FAST READY elapsed=${stopwatch.elapsedMilliseconds}ms');
      return result;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw AuthExpiredException();
      }
      rethrow;
    }
  }

  /// Persists an already-generated avatar (fast-preview bytes the user chose to
  /// keep) to their Collections. Returns the saved avatar's display URL.
  Future<String?> saveGeneratedAvatar(
    Uint8List bytes, {
    required String name,
  }) async {
    final token = await _storage.read(key: 'access_token');
    try {
      final response = await _apiClient.client.post(
        '/api/avatar-battle/avatars/',
        data: {'image': base64Encode(bytes), 'name': name},
        options: Options(
          headers: token != null ? {'Authorization': 'Bearer $token'} : null,
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
      if (response.statusCode == 201 || response.statusCode == 200) {
        return response.data is Map ? response.data['url'] as String? : null;
      }
      throw Exception('Server error: ${response.statusCode}');
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw AuthExpiredException();
      }
      rethrow;
    }
  }

  Future<ImageDimensions> _decodeImageSize(Uint8List imageBytes) async {
    final codec = await ui.instantiateImageCodec(imageBytes);
    try {
      final frame = await codec.getNextFrame();
      final decodedImage = frame.image;
      try {
        return ImageDimensions(
          width: decodedImage.width,
          height: decodedImage.height,
        );
      } finally {
        decodedImage.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
}
