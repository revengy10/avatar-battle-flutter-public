import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// V2 dark indigo/purple theme tokens, shared across the redesigned screens
/// (sign-in / onboarding / paywall established this language inline; this file
/// centralizes it for the main app screens).
class V2 {
  V2._();

  // Colors
  static const Color accent = Color(0xFF974EFF);
  static const Color gradientTop = Color(0xFF2A2542);
  static const Color gradientBottom = Color(0xFF1A1628);
  static const Color nearBlack = Color(0xFF111111);
  static const Color cardBorder = Color(0xFF40424B);
  static const Color subtleText = Color(0xFFE7E7E7);
  static const Color danger = Color(0xFFFF3B30);

  /// Flat near-black background for the main nav screens (matches Figma).
  static const Color screenBg = Color(0xFF101419);

  static Color cardFill = Colors.white.withAlpha((0.05 * 255).toInt());

  // Background gradient (vertical)
  static const LinearGradient bgGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [gradientTop, gradientBottom],
  );

  // Typography helpers
  static TextStyle title({double size = 32, Color color = Colors.white}) =>
      GoogleFonts.poppins(
        fontSize: size,
        fontWeight: FontWeight.w600,
        color: color,
        height: 1.2,
      );

  static TextStyle heading({double size = 20, Color color = Colors.white}) =>
      GoogleFonts.poppins(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: color,
      );

  static TextStyle body({double size = 16, Color color = subtleText}) =>
      GoogleFonts.poppins(
        fontSize: size,
        fontWeight: FontWeight.w400,
        color: color,
        height: 1.4,
      );

  static TextStyle button({double size = 18, Color color = Colors.white}) =>
      GoogleFonts.poppins(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: color,
      );

  /// Standard primary purple button style (radius 16, height handled by caller).
  static ButtonStyle primaryButtonStyle() => ElevatedButton.styleFrom(
    backgroundColor: accent,
    foregroundColor: Colors.white,
    disabledBackgroundColor: accent.withAlpha((0.5 * 255).toInt()),
    elevation: 0,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
  );

  /// Card decoration (white 5% fill, gray/purple border).
  static BoxDecoration card({bool selected = false, double radius = 16}) =>
      BoxDecoration(
        color: cardFill,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: selected ? accent : cardBorder, width: 1.5),
      );
}

/// Top-right close (X) overlay button used on full-screen V2 pages.
class V2CloseButton extends StatelessWidget {
  final VoidCallback onTap;
  const V2CloseButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.close, color: Colors.white, size: 24),
            ),
          ),
        ),
      ),
    );
  }
}
