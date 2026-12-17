import 'package:avatarx/l10n/app_localizations.dart';

/// Which control the frame draws. The tutorial is about the fight, so each
/// slide is a picture of the HUD with one control lit rather than a stock
/// illustration — see `widgets/tutorial_frame.dart`.
enum TutorialFigure { move, attack, guard, special, levels }

/// One tutorial card: a drawn frame, a title and a sentence or two.
///
/// This used to describe the AvatarX product tour — three remote videos and
/// an SVG icon per slide, about photo styles, animation and talking avatars.
/// None of that is what the app opens into any more, so the tour explains the
/// fight instead, and the slides carry no network assets: the tutorial has to
/// work on a cold install before anything has been fetched.
class OnboardingSlideData {
  const OnboardingSlideData({
    required this.title,
    required this.body,
    required this.figure,
  });

  final String title;
  final String body;
  final TutorialFigure figure;
}

List<OnboardingSlideData> buildOnboardingSlides(AppLocalizations l) => [
  OnboardingSlideData(
    title: l.onboardingMoveTitle,
    body: l.onboardingMoveBody,
    figure: TutorialFigure.move,
  ),
  OnboardingSlideData(
    title: l.onboardingAttackTitle,
    body: l.onboardingAttackBody,
    figure: TutorialFigure.attack,
  ),
  OnboardingSlideData(
    title: l.onboardingGuardTitle,
    body: l.onboardingGuardBody,
    figure: TutorialFigure.guard,
  ),
  OnboardingSlideData(
    title: l.onboardingSpecialTitle,
    body: l.onboardingSpecialBody,
    figure: TutorialFigure.special,
  ),
  OnboardingSlideData(
    title: l.onboardingLevelsTitle,
    body: l.onboardingLevelsBody,
    figure: TutorialFigure.levels,
  ),
];
