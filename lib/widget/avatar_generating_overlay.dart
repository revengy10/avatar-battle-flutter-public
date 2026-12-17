import 'package:flutter/material.dart';

import 'package:avatarx/common/v2_theme.dart';
import 'package:avatarx/l10n/app_localizations.dart';

class AvatarGeneratingOverlay extends StatefulWidget {
  final String? processingStage;

  /// Optional overrides for context-specific wording / timing.
  final String? title;
  final String? subtitle;
  final int estimateSeconds;

  const AvatarGeneratingOverlay({
    super.key,
    required this.processingStage,
    this.title,
    this.subtitle,
    this.estimateSeconds = 15,
  });

  @override
  State<AvatarGeneratingOverlay> createState() =>
      _AvatarGeneratingOverlayState();
}

class _AvatarGeneratingOverlayState extends State<AvatarGeneratingOverlay>
    with SingleTickerProviderStateMixin {
  late final int _estimateSeconds;
  late final AnimationController _controller;
  late final Animation<double> _progress;

  @override
  void initState() {
    super.initState();
    _estimateSeconds = widget.estimateSeconds;
    _controller = AnimationController(
      vsync: this,
      duration: Duration(seconds: _estimateSeconds),
    );
    // Fills to 0.95 — leaves a sliver so it never looks "done" before the
    // server responds.
    _progress = Tween<double>(
      begin: 0.0,
      end: 0.95,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return AnimatedBuilder(
      animation: _progress,
      builder: (context, _) {
        final value = _progress.value;
        final percent = (value * 100).round();
        final secondsLeft = ((1 - value) * _estimateSeconds).ceil().clamp(
          1,
          60,
        );
        return Material(
          type: MaterialType.transparency,
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  V2.gradientTop.withValues(alpha: 0.92),
                  V2.gradientBottom.withValues(alpha: 0.96),
                ],
              ),
            ),
            child: Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 28),
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1830),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: V2.cardBorder),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.title ?? l.generatingYourAvatar,
                      style: V2.heading(size: 18),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.subtitle ?? l.creatingYourLook,
                      style: V2.body(size: 14, color: Colors.white60),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      '$percent%',
                      style: V2.title(size: 36, color: V2.accent),
                    ),
                    const SizedBox(height: 16),
                    _ProgressBar(value: value),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l.analyzing,
                          style: V2.body(size: 13, color: Colors.white60),
                        ),
                        Text(
                          l.secondsLeft(secondsLeft),
                          style: V2.body(size: 13, color: Colors.white60),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProgressBar extends StatelessWidget {
  final double value;

  const _ProgressBar({required this.value});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 8,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          children: [
            Container(width: double.infinity, color: Colors.white12),
            FractionallySizedBox(
              widthFactor: value,
              child: Container(color: V2.accent),
            ),
          ],
        ),
      ),
    );
  }
}
