import 'dart:ui';

import 'package:avatarx/repository/file_service.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';
import 'package:gal/gal.dart';
import 'package:avatarx/models/photo_response.dart';

import '../bloc/bloc_state.dart';

/// Owns the save-to-gallery and share actions for whichever avatar is on
/// screen. Video recording and LivePortrait animation used to live here too;
/// both went away with the video features.
@injectable
class ResponseCubit extends Cubit<ResponsePageState> {
  final FileService _fileService;

  ResponseCubit(this._fileService)
    : super(ResponsePageState(isFetched: false, response: null));

  void setResponse(PhotoResponse response) {
    emit(ResponsePageState(isFetched: true, response: response));
  }

  Future<void> saveImageToGallery() async {
    final currentState = state;
    if (currentState.response == null) return;

    try {
      emit(
        currentState.copyWith(
          isLoading: true,
          clearShareMessage: true,
          clearShareSuccess: true,
        ),
      );

      final filePath = await _fileService.createGalleryImageFile(
        currentState.response!,
      );

      await Gal.putImage(filePath);

      await _fileService.deleteFile(filePath);

      emit(
        currentState.copyWith(
          isLoading: false,
          saveSuccess: true,
          saveMessage: 'imageSavedToGallery',
          clearShareMessage: true,
          clearShareSuccess: true,
        ),
      );
    } catch (e) {
      emit(
        currentState.copyWith(
          isLoading: false,
          saveSuccess: false,
          saveMessage: 'failedToSaveImage',
          clearShareMessage: true,
          clearShareSuccess: true,
        ),
      );
    }
  }

  Future<void> shareImage(
    String? shareText,
    String? shareSubject, {
    Rect? sharePositionOrigin,
  }) async {
    final currentState = state;
    if (currentState.response == null) return;

    try {
      emit(
        currentState.copyWith(
          isSharing: true,
          clearSaveMessage: true,
          clearSaveSuccess: true,
        ),
      );

      final shareSuccessful = await _fileService.shareFile(
        currentState.response!,
        shareText,
        shareSubject,
        sharePositionOrigin: sharePositionOrigin,
      );

      emit(
        currentState.copyWith(
          isSharing: false,
          shareSuccess: shareSuccessful,
          shareMessage: null,
          clearSaveMessage: true,
          clearSaveSuccess: true,
        ),
      );
    } catch (e) {
      emit(
        currentState.copyWith(
          isSharing: false,
          shareSuccess: false,
          shareMessage: 'shareImageFailed',
          clearSaveMessage: true,
          clearSaveSuccess: true,
        ),
      );
    }
  }

  void clearSaveMessages() {
    emit(state.copyWith(clearSaveMessage: true, clearSaveSuccess: true));
  }

  void clearShareMessages() {
    emit(state.copyWith(clearShareMessage: true, clearShareSuccess: true));
  }
}
