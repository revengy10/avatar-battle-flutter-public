import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:avatarx/l10n/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'loading_cubit.dart';
import '../create_avatar/local_avatar_store.dart';
import '../create_avatar/create_avatar_page.dart';
import '../home/home_cubit.dart';
import 'loading_state.dart';
import '../di/injection.dart';
import '../onboarding/onboarding_page.dart';
import '../create_avatar/camera_capture_page.dart';

class LoadingPage extends StatelessWidget {
  static const String name = 'splash';
  static const String path = '/splash';

  const LoadingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<LoadingCubit>()..initialize(),
      child: BlocListener<LoadingCubit, LoadingState>(
        listener: (context, state) async {
          if (state is LoadingComplete) {
            // Premium OR already-registered (signed-in) users skip onboarding
            // and go straight to the camera. Only brand-new anonymous users
            // start the onboarding → camera → generate → paywall funnel.
            if (state.hasSeenOnboarding) {
              try {
                final avatars = await LocalAvatarStore().read();
                if (!context.mounted) return;
                if (avatars.isNotEmpty) {
                  context.read<HomeCubit>().openResult(
                    avatars.keys.first,
                    avatars.values.first,
                  );
                  context.goNamed(CreateAvatarPage.name, extra: avatars);
                  return;
                }
              } catch (_) {
                /* Storage unavailable: keep capture accessible. */
              }
              if (context.mounted) context.go(CameraCapturePage.path);
            } else {
              context.go(OnboardingPage.path);
            }
          } else if (state is LoadingError) {
            // On error, treat as a new (non-premium) user.
            context.go(OnboardingPage.path);
          }
        },
        child: const LoadingPageView(),
      ),
    );
  }
}

class LoadingPageView extends StatelessWidget {
  const LoadingPageView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF007AFF), Color(0xFF5856D6)],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(40),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Spacer(),
                // App icon/logo - centered
                Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(30),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha((0.2 * 255).toInt()),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(30),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Image.asset(
                        'assets/images/ic_launcher.png',
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                // App name only
                Text(
                  AppLocalizations.of(context)!.appName,
                  style: TextStyle(
                    fontSize: 42,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    letterSpacing: -1,
                  ),
                ),
                const Spacer(),
                // Progress bar - driven by state
                BlocBuilder<LoadingCubit, LoadingState>(
                  builder: (context, state) {
                    double progress = 0.0;

                    if (state is LoadingInProgress) {
                      progress = state.progress;
                    } else if (state is LoadingComplete) {
                      progress = 1.0;
                    }

                    return ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        height: 6,
                        child: LinearProgressIndicator(
                          value: progress,
                          backgroundColor: Colors.white.withAlpha(
                            (0.3 * 255).toInt(),
                          ),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
