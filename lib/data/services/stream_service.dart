import 'dart:async';
import 'dart:convert';

import 'package:avatarx/data/services/api_client.dart';
import 'package:avatarx/data/services/auth_exceptions.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:injectable/injectable.dart';
import 'package:path_provider/path_provider.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Service for managing WebSocket stream connections to the AvatarX backend.
/// Provides realtime AI avatar conversation via audio input → video segments.
@singleton
class StreamService {
  final FlutterSecureStorage _storage;
  final Dio _dio;

  WebSocketChannel? _channel;
  StreamController<Map<String, dynamic>>? _eventController;
  StreamSubscription? _subscription;

  StreamService(this._storage)
    : _dio = Dio(
        BaseOptions(
          baseUrl: ApiClient.baseUrl,
          connectTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 120),
        ),
      ) {
    _dio.interceptors.add(authExpiryInterceptor(_dio));
  }

  /// Stream of parsed WebSocket events from the server
  Stream<Map<String, dynamic>>? get events => _eventController?.stream;

  bool get isConnected => _channel != null;

  /// Connect to the stream WebSocket
  Future<void> connect(String sessionId) async {
    // Close any existing connection first
    await disconnect();

    final token = await _storage.read(key: 'access_token');
    if (token == null) throw AuthExpiredException();

    // Build WebSocket URL from base URL
    final baseUri = Uri.parse(ApiClient.baseUrl);
    final wsScheme = baseUri.scheme == 'https' ? 'wss' : 'ws';
    final wsUri = Uri(
      scheme: wsScheme,
      host: baseUri.host,
      port: baseUri.port,
      path: '/ws/avatarx/stream/$sessionId/',
      queryParameters: {'token': token},
    );

    _eventController = StreamController<Map<String, dynamic>>.broadcast();

    _channel = WebSocketChannel.connect(wsUri);

    try {
      // Wait for connection to be ready. A rejected token surfaces here as a
      // WebSocketChannelException (handshake response 401/403).
      await _channel!.ready;
    } catch (e) {
      if (_isAuthFailure(e)) {
        await disconnect();
        throw AuthExpiredException();
      }
      rethrow;
    }

    _subscription = _channel!.stream.listen(
      (message) {
        try {
          final event = jsonDecode(message as String) as Map<String, dynamic>;
          _eventController?.add(event);
        } catch (e) {
          _eventController?.addError(e);
        }
      },
      onError: (error) {
        if (_isAuthFailure(error)) {
          _eventController?.addError(AuthExpiredException());
          return;
        }
        _eventController?.addError(error);
      },
      onDone: () {
        _eventController?.close();
      },
    );
  }

  bool _isAuthFailure(Object error) {
    final msg = error.toString();
    return msg.contains('401') ||
        msg.contains('403') ||
        msg.toLowerCase().contains('unauthorized');
  }

  /// Send user audio to the stream for processing
  void sendAudio(
    String audioBase64, {
    String llmModel = 'gpt-4o',
    String systemPrompt =
        'You are a helpful assistant. Keep your responses less than 3 sentences.',
    String? voiceStyle,
    String? tone,
    String? sourceImage,
  }) {
    if (_channel == null) throw Exception('WebSocket not connected');

    final payload = <String, dynamic>{
      'type': 'start',
      'audio_base64': audioBase64,
      'llm_model': llmModel,
      'system_prompt': systemPrompt,
    };
    if (voiceStyle != null && voiceStyle.isNotEmpty) {
      payload['voice_style'] = voiceStyle;
    }
    if (tone != null && tone.isNotEmpty) payload['tone'] = tone;
    if (sourceImage != null && sourceImage.isNotEmpty) {
      payload['source_image'] = sourceImage;
    }

    _channel!.sink.add(jsonEncode(payload));
  }

  /// Send user text to the stream for processing
  void sendText(
    String text, {
    String llmModel = 'gpt-4o',
    String systemPrompt =
        'You are a helpful assistant. Keep your responses less than 3 sentences.',
    String? voiceStyle,
    String? tone,
    String? sourceImage,
  }) {
    if (_channel == null) throw Exception('WebSocket not connected');

    final payload = <String, dynamic>{
      'type': 'start',
      'user_text': text,
      'llm_model': llmModel,
      'system_prompt': systemPrompt,
    };
    if (voiceStyle != null && voiceStyle.isNotEmpty) {
      payload['voice_style'] = voiceStyle;
    }
    if (tone != null && tone.isNotEmpty) payload['tone'] = tone;
    if (sourceImage != null && sourceImage.isNotEmpty) {
      payload['source_image'] = sourceImage;
    }

    _channel!.sink.add(jsonEncode(payload));
  }

  /// Set the session avatar (source image) for MuseTalk lip-sync.
  /// Backend caches this for the WebSocket lifetime; subsequent start events
  /// don't need to include the image.
  void sendInit(String sourceImage) {
    if (_channel == null) throw Exception('WebSocket not connected');

    _channel!.sink.add(
      jsonEncode({'type': 'init', 'source_image': sourceImage}),
    );
  }

  /// Download a remote image URL and return it as a `data:image/...;base64,...`
  /// string suitable for sending as `source_image` on the stream start event.
  /// The Cog lip-sync container only accepts data URLs for the avatar frame.
  Future<String> downloadImageAsDataUrl(String imageUrl) async {
    final response = await _dio.get<List<int>>(
      imageUrl,
      options: Options(responseType: ResponseType.bytes),
    );
    final bytes = response.data ?? const <int>[];
    final mime = _guessImageMime(imageUrl);
    final encoded = base64Encode(bytes);
    return 'data:$mime;base64,$encoded';
  }

  String _guessImageMime(String url) {
    final lower = url.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }

  /// Download a video segment from the server.
  /// Returns the local file path of the downloaded MP4.
  Future<String> downloadSegment(String downloadUrl) async {
    final dir = await getTemporaryDirectory();
    final fileName = 'segment_${DateTime.now().millisecondsSinceEpoch}.mp4';
    final outputPath = '${dir.path}/$fileName';

    await _dio.download(
      downloadUrl,
      outputPath,
      options: Options(responseType: ResponseType.bytes),
    );

    return outputPath;
  }

  /// Disconnect the WebSocket session.
  ///
  /// Snapshots the live fields, nulls them immediately, then cleans up.
  /// `sink.close()` is fire-and-forget because a server-killed socket can
  /// leave the close handshake hanging — awaiting it would deadlock the
  /// next `connect()` call (which awaits `disconnect()` first).
  Future<void> disconnect() async {
    final subscription = _subscription;
    final channel = _channel;
    final eventController = _eventController;
    _subscription = null;
    _channel = null;
    _eventController = null;

    await subscription?.cancel();
    channel?.sink.close().ignore();
    await eventController?.close();
  }
}
