import 'dart:developer' as developer;

import 'package:avatarx/auth/install_identity.dart';
import 'package:avatarx/data/services/auth_service.dart';
import 'package:avatarx/profile/profile_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';
import 'loading_state.dart';

@injectable
class LoadingCubit extends Cubit<LoadingState> {
  LoadingCubit(
    this._profileRepository,
    this._authService,
    this._installIdentity,
  ) : super(LoadingInitial());

  final ProfileRepository _profileRepository;
  final AuthService _authService;
  final InstallIdentity _installIdentity;

  Future<void> initialize() async {
    final startTime = DateTime.now();
    const minLoadingDuration = Duration(
      milliseconds: 800,
    ); // Minimum for smooth UX

    try {
      emit(LoadingInProgress(progress: 0.0));

      // There is no sign-in screen: the account is claimed with the install id
      // and secret minted on first launch. Failures are non-fatal — the app
      // still opens, only the backend-backed features (saving to Collections)
      // stay unavailable until a later attempt.
      final hasSession = await _profileRepository.isSignedIn();
      debugPrint('>>> DEVICE LOGIN: hasSession=$hasSession');

      if (!hasSession) {
        try {
          await _authService.loginWithDevice(
            await _installIdentity.installId(),
            await _installIdentity.secret(),
          );
          debugPrint('>>> DEVICE LOGIN: success');
        } catch (e) {
          debugPrint('>>> DEVICE LOGIN FAILED: $e');
        }
      }

      emit(LoadingInProgress(progress: 0.5));

      // Launch destination. Since the device login above always leaves a token
      // behind, "is there a session?" can no longer tell a first-time user from
      // a returning one — onboarding is gated on its own flag instead.
      final hasSeenOnboarding = await _profileRepository.hasSeenOnboarding();

      emit(LoadingInProgress(progress: 0.9));

      developer.log(
        'Launch routing: hasSeenOnboarding=$hasSeenOnboarding',
        name: 'LoadingCubit',
      );

      // Ensure minimum loading time for smooth animation
      final elapsed = DateTime.now().difference(startTime);
      if (elapsed < minLoadingDuration) {
        await Future.delayed(minLoadingDuration - elapsed);
      }

      emit(LoadingInProgress(progress: 1.0));
      await Future.delayed(const Duration(milliseconds: 200));

      emit(LoadingComplete(hasSeenOnboarding: hasSeenOnboarding));
    } catch (e) {
      emit(LoadingInProgress(progress: 1.0));
      await Future.delayed(const Duration(milliseconds: 200));
      emit(LoadingComplete());
    }
  }
}
