import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../create_avatar/camera_capture_page.dart';
import '../profile/profile_repository.dart';
import '../di/injection.dart';
import '../l10n/app_localizations.dart';
import 'onboarding_cubit.dart';
import 'onboarding_slide_data.dart';
import 'onboarding_state.dart';
import 'widgets/onboarding_slide.dart';
import '../battle/combat_style.dart';

class OnboardingPage extends StatelessWidget {
  static const String name = 'onboarding';
  static const String path = '/onboarding';

  const OnboardingPage({super.key, this.replay = false});

  final bool replay;

  @override
  Widget build(BuildContext context) => BlocProvider<OnboardingCubit>(
    create: (_) => OnboardingCubit(),
    child: _OnboardingView(replay: replay),
  );
}

class _OnboardingView extends StatefulWidget {
  const _OnboardingView({required this.replay});
  final bool replay;

  @override
  State<_OnboardingView> createState() => _OnboardingViewState();
}

class _OnboardingViewState extends State<_OnboardingView> {
  final PageController _pageController = PageController();

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  /// Onboarding is shown once per install; the flag lives in secure storage so
  /// a reinstall replays it. Lands on Collections rather than the camera —
  /// the camera is pushed from the nav bar's + button, and going there
  /// directly would leave the user on a screen with no way back.
  Future<void> _goToApp() async {
    if (widget.replay) {
      Navigator.of(context).pop();
      return;
    }
    await getIt<ProfileRepository>().markOnboardingSeen();
    if (!mounted) return;
    context.go(CameraCapturePage.path);
  }

  void _onLessonCompleted(int current, int total) {
    if (current >= total - 1) {
      _goToApp();
      return;
    }
    _pageController.nextPage(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final slides = buildOnboardingSlides(l);

    return BlocBuilder<OnboardingCubit, OnboardingState>(
      builder: (context, state) {
        return Scaffold(
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [CombatStyle.steel, CombatStyle.ink],
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                const Positioned.fill(child: CombatAtmosphere()),
                SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      Expanded(
                        child: PageView.builder(
                          physics: const NeverScrollableScrollPhysics(),
                          controller: _pageController,
                          itemCount: slides.length,
                          onPageChanged: (i) =>
                              context.read<OnboardingCubit>().setPage(i),
                          itemBuilder: (_, i) => TickerMode(
                            enabled: state.currentPage == i,
                            child: OnboardingSlide(
                              data: slides[i],
                              pageCount: slides.length,
                              currentPage: state.currentPage,
                              onCompleted: () {
                                if (state.currentPage == i) {
                                  _onLessonCompleted(i, slides.length);
                                }
                              },
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
                if (widget.replay)
                  Positioned(
                    top: MediaQuery.paddingOf(context).top,
                    right: 12,
                    child: IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: CombatStyle.ivory),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
