import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../onboarding_slide_data.dart';
import 'training_arena.dart';
import '../../battle/combat_style.dart';

/// One tutorial card: dots, a drawn frame of the fight screen, a title and a
/// sentence.
///
/// The frame is above the words on purpose — the picture says where the
/// control is, and the sentence only names what it does.
class OnboardingSlide extends StatelessWidget {
  const OnboardingSlide({
    super.key,
    required this.data,
    required this.pageCount,
    required this.currentPage,
    required this.onCompleted,
  });

  final OnboardingSlideData data;
  final int pageCount;
  final int currentPage;
  final VoidCallback onCompleted;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 16),
              _PageIndicator(count: pageCount, current: currentPage),
              const SizedBox(height: 28),
              TrainingArena(figure: data.figure, onCompleted: onCompleted),
              const SizedBox(height: 28),
              Text(
                data.title,
                style: GoogleFonts.poppins(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: CombatStyle.ivory,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                data.body,
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFFAFBBC2),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageIndicator extends StatelessWidget {
  const _PageIndicator({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(count, (i) {
        final active = i == current;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.only(right: 7),
          width: active ? 24 : 16,
          height: 4,
          decoration: BoxDecoration(
            color: active ? CombatStyle.gold : const Color(0x4DFFFFFF),
            borderRadius: BorderRadius.circular(1),
          ),
        );
      }),
    );
  }
}
