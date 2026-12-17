import 'package:flutter/material.dart';
import 'battle_ladder.dart';

/// Opaque authored backdrop hides platform-view creation and rotation.
class EncounterCover extends StatelessWidget {
  const EncounterCover({
    super.key,
    required this.theme,
    required this.title,
    required this.subtitle,
    this.onBack,
  });
  final ArenaTheme theme;
  final String title, subtitle;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) {
    final asset = switch (theme) {
      ArenaTheme.moonTemple => 'temple-night',
      ArenaTheme.cursedForest => 'cursed-forest',
      ArenaTheme.emberValley => 'ember-valley',
    };
    return ColoredBox(
      color: const Color(0xFF10171E),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset('assets/arena/$asset.png', fit: BoxFit.cover),
          const ColoredBox(color: Color(0xC910171E)),
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFD9BC79),
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                    ),
                    if (onBack != null)
                      TextButton(
                        onPressed: onBack,
                        child: const Text('HARİTAYA DÖN'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
