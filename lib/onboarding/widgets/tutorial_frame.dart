import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../battle/battle_hud.dart' show BattleColors;
import '../../battle/combat_style.dart';
import '../onboarding_slide_data.dart';

/// A small picture of the fight screen, with one control lit.
///
/// The HUD is drawn rather than filmed, so the highlighted controls stay
/// accurate as layouts change. The fighters themselves are real frames from
/// the Unity roster, keeping the lesson readable without replacing the game's
/// character art with abstract placeholders.
class TutorialFrame extends StatefulWidget {
  const TutorialFrame({super.key, required this.figure});

  final TutorialFigure figure;

  @override
  State<TutorialFrame> createState() => _TutorialFrameState();
}

class _TutorialFrameState extends State<TutorialFrame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  bool get _isMove => widget.figure == TutorialFigure.move;
  bool get _isLevels => widget.figure == TutorialFigure.levels;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) {
          final t = Curves.easeInOut.transform(_pulse.value);
          return Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0x668E805F)),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF1C2830), Color(0xFF0A1015)],
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: LayoutBuilder(
              builder: (context, c) {
                final w = c.maxWidth;
                final h = c.maxHeight;
                return Stack(
                  children: [
                    // Same stage as Unity; its painted floor is 68% down.
                    // Match it to the feet at 72%, above the control strip.
                    Positioned(
                      left: -w * 0.15,
                      right: -w * 0.15,
                      top: -h * 0.164,
                      height: h * 1.3,
                      child: Image.asset(
                        'assets/arena/temple-night.png',
                        fit: BoxFit.fill,
                        excludeFromSemantics: true,
                      ),
                    ),
                    const Positioned.fill(
                      child: CombatAtmosphere(overlay: true),
                    ),
                    // The floor, so the two fighters are standing on
                    // something rather than floating in a box.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: h * 0.28,
                      child: Container(
                        height: 1,
                        color: const Color(0x22FFFFFF),
                      ),
                    ),

                    _bars(w, h, t),
                    _fighters(w, h, t),
                    if (_isMove) _moveHint(w, h, t),
                    _buttons(w, h, t),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------ pieces

  /// Health bars and, between them, the level badge — the same arrangement
  /// the fight uses, so the frame reads as the screen it is describing.
  Widget _bars(double w, double h, double t) {
    return Positioned(
      top: h * 0.07,
      left: w * 0.05,
      right: w * 0.05,
      child: Row(
        children: [
          Expanded(child: _bar(BattleColors.player, 0.78, false)),
          SizedBox(
            width: w * 0.14,
            child: Center(child: _levelChip(t)),
          ),
          Expanded(child: _bar(BattleColors.enemy, 0.55, true)),
        ],
      ),
    );
  }

  Widget _bar(Color colour, double fill, bool mirrored) {
    return Column(
      crossAxisAlignment: mirrored
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: Align(
            alignment: mirrored ? Alignment.centerRight : Alignment.centerLeft,
            child: Stack(
              alignment: mirrored
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              children: [
                Container(height: 6, color: const Color(0x33FFFFFF)),
                FractionallySizedBox(
                  widthFactor: fill,
                  child: Container(height: 6, color: colour),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 3),
        // The stamina strip under the health bar, at a third the height —
        // it is what the guard and the whiffed swing spend.
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: Align(
            alignment: mirrored ? Alignment.centerRight : Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.6,
              child: Container(height: 3, color: BattleColors.stamina),
            ),
          ),
        ),
      ],
    );
  }

  Widget _levelChip(double t) {
    final lit = _isLevels;
    final colour = lit ? Colors.white : const Color(0x66FFFFFF);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        color: lit
            ? Color.lerp(Colors.transparent, Colors.white24, t)
            : Colors.transparent,
      ),
      child: FittedBox(
        child: Text(
          _isLevels ? '3 / 10' : '1 / 10',
          style: TextStyle(
            color: colour,
            fontSize: 11,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }

  /// Two real fighters from the Unity roster. Each lesson uses a different
  /// pairing and a pose that matches the action being explained.
  Widget _fighters(double w, double h, double t) {
    final pair = _fighterPairFor(widget.figure);
    // On the movement frame the gap breathes, which is the whole lesson.
    final drift = _isMove ? w * 0.03 * t : 0.0;
    return Positioned(
      left: 0,
      right: 0,
      bottom: h * 0.28,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Transform.translate(
            offset: Offset(drift, 0),
            child: _fighterSprite(h, pair.player, colour: BattleColors.player),
          ),
          SizedBox(width: w * (_isMove ? 0.12 : 0.07)),
          Transform.translate(
            offset: Offset(-drift, 0),
            child: _fighterSprite(
              h,
              pair.enemy,
              colour: BattleColors.enemy,
              flip: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _fighterSprite(
    double h,
    _SpriteFrame frame, {
    required Color colour,
    bool flip = false,
  }) {
    // Sprite cells are not comparable: some fighters fill their cell, while
    // others have large transparent margins or effects drawn far above their
    // feet. Scale the visible pixels instead, then crop those exact bounds.
    // This gives every fighter the same on-screen height and makes the bottom
    // of every crop the shared floor line.
    final visibleHeight = h * 0.27;
    final scale = visibleHeight / frame.contentHeight;
    final visibleWidth = frame.contentWidth * scale;
    final sheetWidth = frame.frameWidth * frame.frameCount * scale;
    final sheetHeight = frame.frameHeight * scale;
    final sourceX =
        (frame.frameIndex * frame.frameWidth + frame.contentLeft) * scale;
    final sourceY = frame.contentTop * scale;

    return Transform.flip(
      flipX: flip,
      child: SizedBox(
        width: visibleWidth,
        height: visibleHeight,
        child: Stack(
          alignment: Alignment.bottomCenter,
          clipBehavior: Clip.none,
          children: [
            Positioned(
              bottom: 0,
              child: Container(
                width: visibleWidth * 0.72,
                height: math.max(3, visibleHeight * 0.06),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(visibleHeight),
                  color: colour.withValues(alpha: 0.20),
                  boxShadow: [
                    BoxShadow(
                      color: colour.withValues(alpha: 0.18),
                      blurRadius: 10,
                      spreadRadius: 2,
                    ),
                  ],
                ),
              ),
            ),
            ClipRect(
              child: SizedBox(
                width: visibleWidth,
                height: visibleHeight,
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: sheetWidth,
                  maxWidth: sheetWidth,
                  minHeight: sheetHeight,
                  maxHeight: sheetHeight,
                  child: Transform.translate(
                    offset: Offset(-sourceX, -sourceY),
                    child: Image.asset(
                      frame.asset,
                      width: sheetWidth,
                      height: sheetHeight,
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.none,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  _FighterPair _fighterPairFor(TutorialFigure figure) {
    return switch (figure) {
      TutorialFigure.move => const _FighterPair(
        player: _SpriteFrame(
          asset: 'assets/onboarding/fighters/adventurer_run.png',
          frameWidth: 50,
          frameHeight: 37,
          frameCount: 6,
          frameIndex: 3,
          contentLeft: 17,
          contentTop: 8,
          contentWidth: 23,
          contentHeight: 28,
        ),
        enemy: _SpriteFrame(
          asset: 'assets/onboarding/fighters/warrior_idle.png',
          frameWidth: 64,
          frameHeight: 44,
          frameCount: 6,
          frameIndex: 1,
          contentLeft: 18,
          contentTop: 10,
          contentWidth: 18,
          contentHeight: 33,
        ),
      ),
      TutorialFigure.attack => const _FighterPair(
        player: _SpriteFrame(
          asset: 'assets/onboarding/fighters/knight_attack.png',
          frameWidth: 128,
          frameHeight: 128,
          frameCount: 5,
          frameIndex: 4,
          contentLeft: 37,
          contentTop: 54,
          contentWidth: 85,
          contentHeight: 74,
        ),
        enemy: _SpriteFrame(
          asset: 'assets/onboarding/fighters/bringer_hit.png',
          frameWidth: 140,
          frameHeight: 93,
          frameCount: 3,
          frameIndex: 1,
          contentLeft: 86,
          contentTop: 39,
          contentWidth: 41,
          contentHeight: 53,
        ),
      ),
      TutorialFigure.guard => const _FighterPair(
        player: _SpriteFrame(
          asset: 'assets/onboarding/fighters/knight_red_guard.png',
          frameWidth: 128,
          frameHeight: 128,
          frameCount: 1,
          frameIndex: 0,
          contentLeft: 17,
          contentTop: 68,
          contentWidth: 43,
          contentHeight: 60,
        ),
        enemy: _SpriteFrame(
          asset: 'assets/onboarding/fighters/fantasy_attack.png',
          frameWidth: 162,
          frameHeight: 162,
          frameCount: 7,
          frameIndex: 4,
          contentLeft: 61,
          contentTop: 49,
          contentWidth: 72,
          contentHeight: 52,
        ),
      ),
      TutorialFigure.special => const _FighterPair(
        player: _SpriteFrame(
          asset: 'assets/onboarding/fighters/wizard_special.png',
          frameWidth: 250,
          frameHeight: 250,
          frameCount: 8,
          frameIndex: 5,
          contentLeft: 88,
          contentTop: 35,
          contentWidth: 148,
          contentHeight: 139,
        ),
        enemy: _SpriteFrame(
          asset: 'assets/onboarding/fighters/king_hit.png',
          frameWidth: 160,
          frameHeight: 111,
          frameCount: 4,
          frameIndex: 1,
          contentLeft: 59,
          contentTop: 50,
          contentWidth: 44,
          contentHeight: 55,
        ),
      ),
      TutorialFigure.levels => const _FighterPair(
        player: _SpriteFrame(
          asset: 'assets/onboarding/fighters/hero_idle.png',
          frameWidth: 200,
          frameHeight: 200,
          frameCount: 8,
          frameIndex: 0,
          contentLeft: 76,
          contentTop: 70,
          contentWidth: 37,
          contentHeight: 52,
        ),
        enemy: _SpriteFrame(
          asset: 'assets/onboarding/fighters/king_idle.png',
          frameWidth: 160,
          frameHeight: 111,
          frameCount: 8,
          frameIndex: 0,
          contentLeft: 64,
          contentTop: 51,
          contentWidth: 31,
          contentHeight: 54,
        ),
      ),
    };
  }

  /// The left half of the screen is the stick: no drawn joystick exists in the
  /// fight, so the frame shows the area you press and which way it goes.
  Widget _moveHint(double w, double h, double t) {
    return Positioned(
      left: 0,
      top: 0,
      bottom: 0,
      width: w * 0.5,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.03 + 0.04 * t),
          border: Border(
            right: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
          ),
        ),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.chevron_left,
                size: h * 0.16,
                color: Colors.white.withValues(alpha: 0.35 + 0.45 * (1 - t)),
              ),
              Container(
                width: h * 0.20,
                height: h * 0.20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.55),
                    width: 2,
                  ),
                ),
                child: Center(
                  child: Container(
                    width: h * 0.08,
                    height: h * 0.08,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: h * 0.16,
                color: Colors.white.withValues(alpha: 0.35 + 0.45 * t),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buttons(double w, double h, double t) {
    return Positioned(
      right: w * 0.04,
      bottom: h * 0.02,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _button(
            h * 0.18,
            Icons.shield,
            BattleColors.energy,
            widget.figure == TutorialFigure.guard,
            t,
          ),
          SizedBox(width: w * 0.02),
          _button(
            h * 0.18,
            Icons.local_fire_department,
            BattleColors.warning,
            widget.figure == TutorialFigure.special,
            t,
            pips: 3,
            pipsFilled: widget.figure == TutorialFigure.special ? 3 : 1,
          ),
          SizedBox(width: w * 0.02),
          _button(
            h * 0.22,
            Icons.sports_mma,
            widget.figure == TutorialFigure.attack
                ? BattleColors.chain
                : BattleColors.player,
            widget.figure == TutorialFigure.attack,
            t,
          ),
        ],
      ),
    );
  }

  Widget _button(
    double size,
    IconData icon,
    Color accent,
    bool lit,
    double t, {
    int pips = 0,
    int pipsFilled = 0,
  }) {
    // Lit means "this is the one" — it keeps its colour and gains a ring that
    // breathes; everything else drops back so there is only ever one thing to
    // look at per frame.
    final colour = lit ? accent : accent.withValues(alpha: 0.30);
    final ring = lit ? 2.0 + 2.0 * t : 1.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colour.withValues(alpha: lit ? 0.22 : 0.06),
            border: Border.all(color: colour, width: ring),
            boxShadow: lit
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.35 * t),
                      blurRadius: 14 * t,
                      spreadRadius: 2 * t,
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: CombatGlyph(
              icon: icon,
              size: size * 0.5,
              color: Colors.white.withValues(alpha: lit ? 0.95 : 0.35),
            ),
          ),
        ),
        if (pips > 0) ...[
          const SizedBox(height: 3),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(pips, (i) {
              final filled = i < pipsFilled;
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 1),
                width: math.max(3, size * 0.10),
                height: math.max(3, size * 0.10),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: filled ? accent : accent.withValues(alpha: 0.20),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }
}

class _FighterPair {
  const _FighterPair({required this.player, required this.enemy});

  final _SpriteFrame player;
  final _SpriteFrame enemy;
}

class _SpriteFrame {
  const _SpriteFrame({
    required this.asset,
    required this.frameWidth,
    required this.frameHeight,
    required this.frameCount,
    required this.frameIndex,
    required this.contentLeft,
    required this.contentTop,
    required this.contentWidth,
    required this.contentHeight,
  });

  final String asset;
  final double frameWidth;
  final double frameHeight;
  final int frameCount;
  final int frameIndex;
  final double contentLeft;
  final double contentTop;
  final double contentWidth;
  final double contentHeight;
}
