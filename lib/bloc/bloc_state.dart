import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:image_picker/image_picker.dart';
import 'package:avatarx/models/photo_response.dart';
import 'package:avatarx/podo/avatar.dart';

class BlocState extends Equatable {
  @override
  List<Object?> get props => [];
}

class HomePageState extends BlocState {
  final XFile? photo;
  final PhotoResponse? response;
  final bool loading;
  final bool error;
  final String? processingStage;
  final String? errorMessage;
  final String selectedStyle;
  final double sliderPosition;
  final String? instruction;
  final List<String> selectedAdjustments;
  final Uint8List? fastPreviewBytes;
  final String? fastPreviewStyle;
  final bool fastLoading;

  /// True once the user has picked a style to view its full result (drives the
  /// Create flow's final result screen, fed by fast-preview bytes).
  final bool resultShown;

  /// True while persisting the current avatar to Collections.
  final bool savingCollection;

  HomePageState({
    this.photo,
    this.response,
    this.loading = false,
    this.error = false,
    this.processingStage,
    this.errorMessage,
    // Must be a key from HomeCubit.availableStyles — this used to default to
    // 'Clay_Toy', a style that no longer exists.
    this.selectedStyle = 'knight',
    this.sliderPosition = 0.5,
    this.instruction,
    this.selectedAdjustments = const [],
    this.fastPreviewBytes,
    this.fastPreviewStyle,
    this.fastLoading = false,
    this.resultShown = false,
    this.savingCollection = false,
  });

  @override
  List<Object?> get props => [
    photo,
    loading,
    response,
    error,
    processingStage,
    errorMessage,
    selectedStyle,
    sliderPosition,
    instruction,
    selectedAdjustments,
    fastPreviewBytes,
    fastPreviewStyle,
    fastLoading,
    resultShown,
    savingCollection,
  ];

  HomePageState copyWith({
    XFile? photo,
    PhotoResponse? response,
    bool? loading,
    bool? error,
    String? processingStage,
    String? errorMessage,
    String? selectedStyle,
    double? sliderPosition,
    String? instruction,
    List<String>? selectedAdjustments,
    Uint8List? fastPreviewBytes,
    String? fastPreviewStyle,
    bool? fastLoading,
    bool? resultShown,
    bool? savingCollection,
    bool clearPhoto = false,
    bool clearResponse = false,
    bool clearInstruction = false,
    bool clearSelectedAdjustments = false,
    bool clearFastPreview = false,
  }) => HomePageState(
    photo: clearPhoto ? null : (photo ?? this.photo),
    response: clearResponse ? null : (response ?? this.response),
    loading: loading ?? this.loading,
    error: error ?? this.error,
    processingStage: processingStage,
    errorMessage: errorMessage,
    selectedStyle: selectedStyle ?? this.selectedStyle,
    sliderPosition: sliderPosition ?? this.sliderPosition,
    instruction: clearInstruction ? null : (instruction ?? this.instruction),
    selectedAdjustments: clearSelectedAdjustments
        ? const []
        : (selectedAdjustments ?? this.selectedAdjustments),
    fastPreviewBytes: clearFastPreview
        ? null
        : (fastPreviewBytes ?? this.fastPreviewBytes),
    fastPreviewStyle: clearFastPreview
        ? null
        : (fastPreviewStyle ?? this.fastPreviewStyle),
    fastLoading: fastLoading ?? this.fastLoading,
    resultShown: resultShown ?? this.resultShown,
    savingCollection: savingCollection ?? this.savingCollection,
  );
}

/// State for the save-to-gallery / share actions on a generated avatar. The
/// video recording and generation fields were removed along with the video
/// features.
class ResponsePageState extends BlocState {
  final bool isFetched;
  final PhotoResponse? response;
  final bool isLoading;
  final bool? saveSuccess;
  final String? saveMessage;
  final bool isSharing;
  final bool? shareSuccess;
  final String? shareMessage;

  ResponsePageState({
    required this.isFetched,
    required this.response,
    this.isLoading = false,
    this.saveSuccess,
    this.saveMessage,
    this.isSharing = false,
    this.shareSuccess,
    this.shareMessage,
  });

  @override
  List<Object?> get props => [
    isFetched,
    response,
    isLoading,
    saveSuccess,
    saveMessage,
    isSharing,
    shareSuccess,
    shareMessage,
  ];

  ResponsePageState copyWith({
    bool? isFetched,
    PhotoResponse? response,
    bool? isLoading,
    bool? saveSuccess,
    String? saveMessage,
    bool? isSharing,
    bool? shareSuccess,
    String? shareMessage,
    bool clearSaveMessage = false,
    bool clearShareMessage = false,
    bool clearSaveSuccess = false,
    bool clearShareSuccess = false,
  }) {
    return ResponsePageState(
      isFetched: isFetched ?? this.isFetched,
      response: response ?? this.response,
      isLoading: isLoading ?? this.isLoading,
      saveSuccess: clearSaveSuccess ? null : (saveSuccess ?? this.saveSuccess),
      saveMessage: clearSaveMessage ? null : (saveMessage ?? this.saveMessage),
      isSharing: isSharing ?? this.isSharing,
      shareSuccess: clearShareSuccess
          ? null
          : (shareSuccess ?? this.shareSuccess),
      shareMessage: clearShareMessage
          ? null
          : (shareMessage ?? this.shareMessage),
    );
  }
}

class ProfileState extends BlocState {
  final bool isLoading;
  final List<Avatar>? avatars;
  final String? errorMessage;

  ProfileState({required this.isLoading, this.avatars, this.errorMessage});

  @override
  List<Object?> get props => [isLoading, avatars, errorMessage];
}
