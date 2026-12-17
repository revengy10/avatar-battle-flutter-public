import 'package:equatable/equatable.dart';

abstract class LoadingState extends Equatable {
  @override
  List<Object?> get props => [];
}

class LoadingInitial extends LoadingState {
  final double progress;

  LoadingInitial({this.progress = 0.0});

  @override
  List<Object?> get props => [progress];
}

class LoadingInProgress extends LoadingState {
  final double progress;
  final String? message;

  LoadingInProgress({required this.progress, this.message});

  @override
  List<Object?> get props => [progress, message];
}

class LoadingComplete extends LoadingState {
  final bool hasSeenOnboarding;

  LoadingComplete({this.hasSeenOnboarding = false});

  @override
  List<Object?> get props => [hasSeenOnboarding];
}

class LoadingError extends LoadingState {
  final String message;

  LoadingError(this.message);

  @override
  List<Object?> get props => [message];
}
