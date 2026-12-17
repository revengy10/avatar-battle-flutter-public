import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:injectable/injectable.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

class VideoResultState extends Equatable {
  final String? videoUrl;
  final String? localVideoPath;
  final bool isLoading;
  final bool? saveSuccess;
  final String? saveMessage;
  final bool isSharing;
  final bool isPreparingVideo;

  const VideoResultState({
    this.videoUrl,
    this.localVideoPath,
    this.isLoading = false,
    this.saveSuccess,
    this.saveMessage,
    this.isSharing = false,
    this.isPreparingVideo = false,
  });

  @override
  List<Object?> get props => [
    videoUrl,
    localVideoPath,
    isLoading,
    saveSuccess,
    saveMessage,
    isSharing,
    isPreparingVideo,
  ];

  VideoResultState copyWith({
    String? videoUrl,
    String? localVideoPath,
    bool? isLoading,
    bool? saveSuccess,
    String? saveMessage,
    bool? isSharing,
    bool? isPreparingVideo,
    bool clearMessages = false,
  }) {
    return VideoResultState(
      videoUrl: videoUrl ?? this.videoUrl,
      localVideoPath: localVideoPath ?? this.localVideoPath,
      isLoading: isLoading ?? this.isLoading,
      saveSuccess: clearMessages ? null : (saveSuccess ?? this.saveSuccess),
      saveMessage: clearMessages ? null : (saveMessage ?? this.saveMessage),
      isSharing: isSharing ?? this.isSharing,
      isPreparingVideo: isPreparingVideo ?? this.isPreparingVideo,
    );
  }
}

@injectable
class VideoResultCubit extends Cubit<VideoResultState> {
  static const _uuid = Uuid();
  final Dio _dio = Dio();

  VideoResultCubit() : super(const VideoResultState());

  void setVideoUrl(String url) {
    emit(state.copyWith(videoUrl: url));
  }

  /// Downloads video to a local temp file if it's a network URL.
  /// If already a local path, emits it directly.
  Future<void> prepareVideo(String videoUrl) async {
    emit(state.copyWith(videoUrl: videoUrl, isPreparingVideo: true));

    try {
      // Already a local file
      if (videoUrl.startsWith('/') || videoUrl.contains(':\\')) {
        emit(state.copyWith(localVideoPath: videoUrl, isPreparingVideo: false));
        return;
      }

      // Download to temp file
      final dir = await getTemporaryDirectory();
      final fileName = 'temp_video_${_uuid.v4()}.mp4';
      final localPath = '${dir.path}/$fileName';

      await _dio.download(videoUrl, localPath);

      emit(state.copyWith(localVideoPath: localPath, isPreparingVideo: false));
    } catch (e) {
      // Fallback: let the page try using the network URL directly
      emit(state.copyWith(localVideoPath: videoUrl, isPreparingVideo: false));
    }
  }

  Future<void> saveVideoToGallery() async {
    final videoPath = state.localVideoPath ?? state.videoUrl;
    if (videoPath == null) return;

    try {
      emit(state.copyWith(isLoading: true));

      await Gal.putVideo(videoPath);

      emit(
        state.copyWith(
          isLoading: false,
          saveSuccess: true,
          saveMessage: 'videoSavedToGallery',
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          isLoading: false,
          saveSuccess: false,
          saveMessage: 'failedToSaveVideo',
        ),
      );
    }
  }

  Future<void> shareVideo(String? shareText, String? shareSubject) async {
    final videoPath = state.localVideoPath ?? state.videoUrl;
    if (videoPath == null) return;

    String? downloadedFilePath;

    try {
      emit(state.copyWith(isSharing: true));

      String filePath;

      // If we have a local file, use it directly; otherwise download
      if (videoPath.startsWith('/') || videoPath.contains(':\\')) {
        filePath = videoPath;
      } else {
        final dir = await getTemporaryDirectory();
        filePath = '${dir.path}/shared_avatar_video_${_uuid.v4()}.mp4';
        await _dio.download(videoPath, filePath);
        downloadedFilePath = filePath;
      }

      final xFile = XFile(filePath, mimeType: 'video/mp4');

      // ignore: deprecated_member_use
      await Share.shareXFiles(
        [xFile],
        text:
            shareText ?? 'Check out my new avatar video created with AvatarX!',
        subject: shareSubject ?? 'My Avatar Video',
      );

      emit(state.copyWith(isSharing: false));
    } catch (e) {
      emit(
        state.copyWith(
          isSharing: false,
          saveSuccess: false,
          saveMessage: 'failedToSaveVideo',
        ),
      );
    } finally {
      if (downloadedFilePath != null) {
        try {
          File(downloadedFilePath).deleteSync();
        } catch (_) {}
      }
    }
  }

  void clearMessages() {
    emit(state.copyWith(clearMessages: true));
  }
}
