import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'combat_style.dart';

/// The fight HUD: health, energy, the hidden joystick and the action ring.
///
/// Kept out of the page because none of it knows the rules — every widget here
/// takes numbers and gives back gestures. That is also what makes the layout
/// safe to redraw every frame: the page rebuilds these, never the Unity view.

/// Palette. Deliberately few colours: in a fight the player has to read the
/// screen in peripheral vision, so hue carries meaning and nothing else does.
class BattleColors {
  const BattleColors._();

  static const player = Color(0xFF8BBEAD);
  static const enemy = Color(0xFFD76659);

  /// The draining "chip" that trails a health loss.
  static const chip = Color(0xFFFFE08A);

  static const energy = Color(0xFF57B7F0);
  static const stamina = Color(0xFFE8C45A);
  static const parry = Color(0xFF7FE7D8);

  /// The attack button while the chain window is open. Deliberately unlike
  /// anything else on the HUD — the player has about 400ms to notice it, so
  /// it cannot be a shade of a colour that already means something.
  static const chain = Color(0xFFB98BFF);
  static const warning = Color(0xFFFFC043);

  /// The colour of the word that opens a match. Blue rather than the enemy
  /// red the card used to borrow: red is the colour this HUD uses for damage
  /// and for the wind-up warning, and starting the fight in it spent the one
  /// colour the player most needs to read as "danger".
  static const battle = CombatStyle.gold;

  static const panel = Color(0xCC12131A);
  static const stroke = Color(0x33FFFFFF);
}

/// A health bar with a trailing chip.
///
/// The chip is the whole point. A bar that simply jumps down tells you a
/// number changed; a bar whose old value drains a beat later tells you HOW
/// MUCH changed, which is what you need mid-fight. Two tweens do it: the solid
/// bar snaps in 120ms, the chip behind it follows over 550ms.
class HealthBar extends StatelessWidget {
  const HealthBar({
    super.key,
    required this.name,
    required this.hp,
    required this.maxHp,
    required this.energy,
    required this.energyMax,
    required this.color,
    required this.mirrored,
    this.guarding = false,
    this.stamina,
    this.staminaBroken = false,
    this.portrait,
    this.portraitColour,
  });

  final String name;
  final int hp;
  final int maxHp;
  final int energy;
  final int energyMax;
  final Color color;

  /// Enemy bars fill from the right, so both drain towards the centre.
  final bool mirrored;

  final bool guarding;

  /// 0..1, or null for a fighter with no stamina to show (the enemy).
  final double? stamina;

  final bool staminaBroken;

  /// The fighter's picture, shown in a disc beside the bar. Null falls back
  /// to the initial, which is what the enemy gets — it has a name and a
  /// colour but no generated avatar.
  final Uint8List? portrait;
  final Color? portraitColour;

  @override
  Widget build(BuildContext context) {
    final fraction = (hp / maxHp).clamp(0.0, 1.0);
    final align = mirrored ? Alignment.centerRight : Alignment.centerLeft;

    final disc = FighterPortrait(
      bytes: portrait,
      initial: name.isEmpty ? '?' : name[0],
      colour: portraitColour ?? color,
      lowHealth: fraction <= .28,
    );

    final bars = Column(
      crossAxisAlignment: mirrored
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (guarding && !mirrored) ...[
              const Icon(Icons.shield, size: 13, color: BattleColors.energy),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                name.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        // A thick bar with a dark bed and a hairline edge: readable over both
        // the bright ground and the dark sky the fighters move between.
        Container(
          height: 19,
          decoration: BoxDecoration(
            color: const Color(0xE6000000),
            borderRadius: BorderRadius.circular(1),
            border: Border.all(color: const Color(0x887D8A91)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x99000000),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),
          padding: const EdgeInsets.all(2),
          child: Stack(
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 1, end: fraction),
                duration: const Duration(milliseconds: 550),
                curve: Curves.easeOutCubic,
                builder: (_, value, _) => Align(
                  alignment: align,
                  child: FractionallySizedBox(
                    widthFactor: value,
                    child: Container(color: BattleColors.chip),
                  ),
                ),
              ),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 1, end: fraction),
                duration: const Duration(milliseconds: 120),
                builder: (_, value, _) => Align(
                  alignment: align,
                  child: FractionallySizedBox(
                    widthFactor: value,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color.lerp(color, Colors.white, .32)!,
                            color,
                            Color.lerp(color, Colors.black, .35)!,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (stamina != null) ...[
          const SizedBox(height: 3),
          StaminaBar(fraction: stamina!, broken: staminaBroken),
        ],
        const SizedBox(height: 5),
        EnergyPips(filled: energy, total: energyMax, mirrored: mirrored),
      ],
    );

    // The disc sits on the outside of each bar, so the two portraits are at
    // the screen edges and the bars still drain towards the centre.
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: mirrored
          ? [Flexible(child: bars), const SizedBox(width: 8), disc]
          : [disc, const SizedBox(width: 8), Flexible(child: bars)],
    );
  }
}

/// The rung being fought, sat in the gap between the two health bars.
///
/// Small on purpose: the ladder is the reason the opponent keeps getting
/// harder, so the number has to be visible — but it is not something the
/// player acts on mid-exchange, and anything larger competes with the bars.
class LevelBadge extends StatelessWidget {
  const LevelBadge({super.key, required this.level, this.maxLevel});

  final int level;
  final int? maxLevel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [CombatStyle.steel, CombatStyle.ink],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        border: Border.all(color: CombatStyle.gold.withValues(alpha: .55)),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'SEVİYE',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                color: CombatStyle.gold,
                fontSize: 8,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$level',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 23,
                height: 1.1,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          if (maxLevel != null)
            Text(
              '/ $maxLevel',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.35),
                fontSize: 8,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }
}

/// A fighter's picture in a disc, for the corner of the HUD.
///
/// The avatar is a full-body sprite in a 3:4 frame. Keep the whole generated
/// character visible: zooming it inside this square cuts off the weapon and
/// lower body, which makes the portrait look incorrectly positioned.
///
/// [FilterQuality.none] is not a detail: any smoothing turns pixel art into
/// mush at this size, and the whole picture is pixel art.
class FighterPortrait extends StatelessWidget {
  const FighterPortrait({
    super.key,
    required this.initial,
    required this.colour,
    this.bytes,
    this.size = 44,
    this.lowHealth = false,
  });

  final Uint8List? bytes;
  final String initial;
  final Color colour;
  final double size;
  final bool lowHealth;

  @override
  Widget build(BuildContext context) {
    final data = bytes;
    Widget portrait = data == null
        ? Center(
            child: Text(
              initial.toUpperCase(),
              style: TextStyle(
                color: colour,
                fontSize: size * 0.42,
                fontWeight: FontWeight.w800,
              ),
            ),
          )
        : Image.memory(
            data,
            fit: BoxFit.contain,
            alignment: Alignment.center,
            filterQuality: FilterQuality.none,
            gaplessPlayback: true,
          );
    if (lowHealth) {
      portrait = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          .35,
          .35,
          .35,
          0,
          8,
          .35,
          .35,
          .35,
          0,
          0,
          .35,
          .35,
          .35,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]),
        child: portrait,
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        color: const Color(0xE6000000),
        border: Border.all(color: colour.withValues(alpha: 0.9), width: 2),
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 6, spreadRadius: 1),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          portrait,
          if (lowHealth) CustomPaint(painter: const _CrackedPortraitPainter()),
        ],
      ),
    );
  }
}

class _CrackedPortraitPainter extends CustomPainter {
  const _CrackedPortraitPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xDDFF3E46)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    final crack = Path()
      ..moveTo(size.width * .72, 0)
      ..lineTo(size.width * .60, size.height * .22)
      ..lineTo(size.width * .72, size.height * .35)
      ..lineTo(size.width * .54, size.height * .58)
      ..moveTo(size.width * .60, size.height * .22)
      ..lineTo(size.width * .42, size.height * .30);
    canvas.drawPath(crack, paint);
  }

  @override
  bool shouldRepaint(_CrackedPortraitPainter oldDelegate) => false;
}

/// Energy as discrete pips rather than a number.
///
/// "EN 3" makes you do arithmetic against the special's cost; five slots that
/// fill up let you see at a glance how close the special is.
class EnergyPips extends StatelessWidget {
  const EnergyPips({
    super.key,
    required this.filled,
    required this.total,
    this.mirrored = false,
    this.size = 7,
  });

  final int filled;
  final int total;
  final bool mirrored;
  final double size;

  @override
  Widget build(BuildContext context) {
    final pips = [
      for (var i = 0; i < total; i++)
        Container(
          width: size,
          height: size,
          margin: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: i < filled ? BattleColors.energy : const Color(0x33FFFFFF),
            boxShadow: i < filled
                ? const [
                    BoxShadow(
                      color: BattleColors.energy,
                      blurRadius: 5,
                      spreadRadius: -1,
                    ),
                  ]
                : null,
          ),
        ),
    ];

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: mirrored ? pips.reversed.toList() : pips,
    );
  }
}

/// The stamina bar: thinner than health, and directly under it.
///
/// Position carries the meaning. Health is what you lose; stamina is what you
/// spend, and in a fight where mashing attack is the obvious mistake the
/// player needs to see the second bar drain while the first one does not.
class StaminaBar extends StatelessWidget {
  const StaminaBar({
    super.key,
    required this.fraction,
    required this.broken,
    this.width,
  });

  final double fraction;

  /// Guard just broke: the bar flashes red rather than merely reading empty.
  final bool broken;

  final double? width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 7,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xE6000000),
          borderRadius: BorderRadius.circular(2),
          border: Border.all(color: BattleColors.stroke),
        ),
        child: Padding(
          padding: const EdgeInsets.all(1),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 1, end: fraction.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 90),
              builder: (_, value, _) => FractionallySizedBox(
                widthFactor: value,
                child: Container(
                  color: broken
                      ? BattleColors.enemy
                      : (fraction < 0.25
                            ? BattleColors.warning
                            : BattleColors.stamina),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A round action button that wears its own cooldown.
///
/// The ring is drawn rather than composed from a CircularProgressIndicator so
/// it can start at the top and sweep clockwise — a progress indicator's default
/// sweep reads as "loading", and this needs to read as "recharging".
class ActionButton extends StatefulWidget {
  const ActionButton({
    super.key,
    required this.icon,
    required this.ready,
    required this.enabled,
    required this.onPressed,
    this.onReleased,
    this.held = false,
    this.attention = false,
    this.hint,
    this.accent = Colors.white,
    this.diameter = 66,
    this.pips,
    this.pipsFilled = 0,
  });

  final IconData icon;

  /// 0 = just used, 1 = ready.
  final double ready;

  final bool enabled;
  final VoidCallback onPressed;

  /// Set for a hold button (the guard): fires when the thumb lifts.
  final VoidCallback? onReleased;

  /// Drawn as engaged. Held state comes from the engine, not from the pointer,
  /// so a guard the engine broke stops looking held even with a thumb still on
  /// the button.
  final bool held;

  /// Enemy wind-up is active: make the defensive answer impossible to miss.
  final bool attention;

  /// Short reason the button is dead, e.g. "yaklaş".
  final String? hint;

  final Color accent;
  final double diameter;

  /// Optional cost meter under the button (the special's energy).
  final int? pips;
  final int pipsFilled;

  @override
  State<ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<ActionButton> {
  bool _down = false;

  void _release() {
    if (!_down) return;
    setState(() => _down = false);
    widget.onReleased?.call();
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.enabled;
    final scale = _down || widget.held ? 0.92 : 1.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.hint != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              widget.hint!,
              style: const TextStyle(
                color: BattleColors.warning,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        Listener(
          onPointerDown: (_) {
            setState(() => _down = true);
            if (live) widget.onPressed();
          },
          // A hold button must never miss its release: a pointer cancelled by
          // the gesture arena would otherwise leave the guard up forever.
          onPointerUp: (_) => _release(),
          onPointerCancel: (_) => _release(),
          child: AnimatedScale(
            scale: widget.attention && !widget.held ? 1.1 : scale,
            duration: const Duration(milliseconds: 70),
            child: SizedBox(
              width: widget.diameter,
              height: widget.diameter,
              child: CustomPaint(
                painter: _CooldownRingPainter(
                  progress: widget.ready.clamp(0.0, 1.0),
                  accent: widget.accent,
                  live: live,
                  held: widget.held,
                  attention: widget.attention,
                ),
                child: Center(
                  child: CombatGlyph(
                    icon: widget.icon,
                    size: widget.diameter * 0.42,
                    color: live
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.30),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (widget.pips != null) ...[
          const SizedBox(height: 6),
          EnergyPips(filled: widget.pipsFilled, total: widget.pips!, size: 6),
        ],
      ],
    );
  }
}

class _CooldownRingPainter extends CustomPainter {
  _CooldownRingPainter({
    required this.progress,
    required this.accent,
    required this.live,
    this.held = false,
    this.attention = false,
  });

  final double progress;
  final Color accent;
  final bool live;
  final bool held;
  final bool attention;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.width / 2 - 3;

    if (attention) {
      canvas.drawCircle(
        centre,
        radius + 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = accent.withValues(alpha: .85)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
    }

    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.35, -.5),
          colors: held
              ? [accent.withValues(alpha: .55), CombatStyle.ink]
              : [
                  live ? const Color(0xEE39424B) : const Color(0xCC20242A),
                  const Color(0xED080C10),
                ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawCircle(
      centre,
      radius - 6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7
        ..color = const Color(0x556B7881),
    );
    for (var i = 0; i < 8; i++) {
      final angle = i * math.pi / 4;
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        centre + direction * (radius - 2),
        centre + direction * (radius - 5),
        Paint()
          ..strokeWidth = 1
          ..color = CombatStyle.gold.withValues(alpha: live ? .55 : .15),
      );
    }

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0x706F756F);
    canvas.drawCircle(centre, radius, track);

    if (progress <= 0) return;

    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.butt
      ..color = live ? accent : accent.withValues(alpha: 0.35);

    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_CooldownRingPainter old) =>
      old.progress != progress ||
      old.live != live ||
      old.accent != accent ||
      old.held != held ||
      old.attention != attention;
}

/// A joystick that is not there until a thumb lands on it.
///
/// A fixed stick makes the player look down to find it. This one appears
/// wherever the thumb touches inside its area, which is the half of the screen
/// the left hand owns, and disappears on release. Pushing up past a threshold
/// jumps — one thumb, one place, both movements.
class HiddenJoystick extends StatefulWidget {
  const HiddenJoystick({
    super.key,
    required this.onDirection,
    required this.onJump,
    this.radius = 58,
    this.deadZone = 0.18,
    this.jumpThreshold = 0.55,
  });

  /// -1..1, already dead-zoned and quantised by the caller's standards.
  final ValueChanged<double> onDirection;

  final VoidCallback onJump;

  final double radius;

  /// Below this fraction of the radius the stick reads as centred.
  final double deadZone;

  /// Push up past this fraction of the radius to jump.
  final double jumpThreshold;

  @override
  State<HiddenJoystick> createState() => _HiddenJoystickState();
}

class _HiddenJoystickState extends State<HiddenJoystick> {
  Offset? _origin;
  Offset _knob = Offset.zero;

  /// One jump per gesture: without this, holding the thumb up would fire a
  /// jump on every pointer-move event.
  bool _jumpedThisGesture = false;

  double _lastSent = 0;
  int? _movementPointer;

  void _emit(double raw) {
    // Quantised to 0.1 so a trembling thumb does not send a message a frame.
    final value = (raw * 10).roundToDouble() / 10;
    if (value == _lastSent) return;
    _lastSent = value;
    widget.onDirection(value);
  }

  void _start(Offset local) {
    setState(() {
      _origin = local;
      _knob = Offset.zero;
      _jumpedThisGesture = false;
    });
  }

  void _move(Offset local) {
    final origin = _origin;
    if (origin == null) return;

    var delta = local - origin;
    if (delta.distance > widget.radius) {
      delta = delta / delta.distance * widget.radius;
    }
    setState(() => _knob = delta);

    final nx = delta.dx / widget.radius;
    _emit(nx.abs() < widget.deadZone ? 0 : nx);

    final ny = delta.dy / widget.radius;
    if (!_jumpedThisGesture && ny <= -widget.jumpThreshold) {
      _jumpedThisGesture = true;
      widget.onJump();
    }
    // Coming back below the threshold re-arms the jump, so repeated flicks
    // work without lifting the thumb.
    if (ny > -widget.jumpThreshold * 0.5) _jumpedThisGesture = false;
  }

  void _end() {
    setState(() {
      _origin = null;
      _knob = Offset.zero;
    });
    _emit(0);
  }

  @override
  Widget build(BuildContext context) {
    final origin = _origin;

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (_movementPointer != null) return;
        _movementPointer = e.pointer;
        _emit(0);
        _start(e.localPosition);
      },
      onPointerMove: (e) {
        if (e.pointer == _movementPointer) _move(e.localPosition);
      },
      onPointerUp: (e) {
        if (e.pointer == _movementPointer) {
          _movementPointer = null;
          _end();
        }
      },
      onPointerCancel: (e) {
        if (e.pointer == _movementPointer) {
          _movementPointer = null;
          _end();
        }
      },
      child: Stack(
        children: [
          const Positioned.fill(child: SizedBox()),
          if (origin != null) ...[
            Positioned(
              left: origin.dx - widget.radius,
              top: origin.dy - widget.radius,
              child: Container(
                width: widget.radius * 2,
                height: widget.radius * 2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0x1AFFFFFF),
                  border: Border.all(color: const Color(0x33FFFFFF)),
                ),
              ),
            ),
            Positioned(
              left: origin.dx + _knob.dx - 24,
              top: origin.dy + _knob.dy - 24,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0x66FFFFFF),
                  border: Border.all(color: const Color(0x99FFFFFF), width: 2),
                ),
                child: const Icon(
                  Icons.open_with,
                  size: 18,
                  color: Colors.white70,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The red edge that says a blow is coming.
///
/// Drawn as a border-hugging gradient rather than a full-screen tint so it
/// never washes out the fighters — the warning has to be readable in the
/// corner of the eye without hiding the thing you are reacting to.
class WarningVignette extends StatelessWidget {
  const WarningVignette({
    super.key,
    required this.active,
    this.heavy = false,
    this.special = false,
    this.danger = false,
  });

  final bool active;

  /// The swing being wound up is the heavy one. Same tell, turned up: it has
  /// to be tellable apart at a glance, because the answer is different —
  /// a normal blow can be walked out of, a heavy one is worth spending the
  /// guard on.
  final bool heavy;
  final bool special;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colour = special
        ? BattleColors.chain
        : danger || heavy
        ? BattleColors.enemy
        : BattleColors.warning;

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: active ? 1 : 0,
        duration: Duration(milliseconds: active ? 90 : 260),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: danger ? 0.76 : (heavy ? 0.86 : 0.95),
              colors: [
                Colors.transparent,
                Colors.transparent,
                colour.withValues(alpha: danger ? 0.85 : (heavy ? 0.7 : 0.5)),
              ],
              stops: danger
                  ? const [0.0, 0.40, 1.0]
                  : heavy
                  ? const [0.0, 0.50, 1.0]
                  : const [0.0, 0.62, 1.0],
            ),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// A single full-screen colour wash, used for the moment of impact.
///
/// Deliberately not a particle or a sprite: those live in Unity, and anything
/// this layer draws has to sit on top of a platform view without asking Unity
/// for anything. A flash is the one effect that reads at a glance and costs a
/// single widget.
class ImpactFlash extends StatelessWidget {
  const ImpactFlash({super.key, required this.colour, required this.strength});

  final Color colour;

  /// 0..1, driven down by the page's ticker.
  final double strength;

  @override
  Widget build(BuildContext context) {
    if (strength <= 0) return const SizedBox.shrink();
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colour.withValues(alpha: 0.42 * strength.clamp(0.0, 1.0)),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// A short, loud line — "DODGE", "BLOCK", "-24" — that fades on its own.
class CallOut extends StatelessWidget {
  const CallOut({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 140),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween(begin: 1.25, end: 1.0).animate(animation),
            child: child,
          ),
        ),
        child: text.isEmpty
            ? const SizedBox.shrink(key: ValueKey('empty'))
            : Container(
                key: ValueKey(text),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .58),
                  border: Border.symmetric(
                    horizontal: BorderSide(color: color.withValues(alpha: .7)),
                  ),
                ),
                child: Text(
                  text,
                  style: TextStyle(
                    color: color,
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2.5,
                    shadows: const [
                      Shadow(
                        color: Colors.black,
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

/// The one-second "FIGHT" card that opens a match.
///
/// It is doing more than decoration. The Unity scene is already live when this
/// page mounts — the fighters are standing there, the enemy AI is ready to walk
/// — so without a beat at the start the fight begins while the player is still
/// finding their thumbs. A second of held attention also covers the moment the
/// generated face drops onto the head, which would otherwise be a visible pop.
///
/// Built as one controller with overlapping [Interval]s rather than a chain of
/// awaited delays: everything is derived from a single 0..1 value, so the
/// timing can be read at a glance and nothing can drift out of step.
class FightIntro extends StatefulWidget {
  const FightIntro({
    super.key,
    required this.onDone,
    this.text = 'FIGHT',
    this.accent = BattleColors.battle,
    this.roundText = 'ROUND 1',
    this.subtitle = '',
    this.boss = false,
  });

  final VoidCallback onDone;
  final String text;

  /// Outline, glow and slash colour.
  final Color accent;
  final String roundText;
  final String subtitle;
  final bool boss;

  @override
  State<FightIntro> createState() => _FightIntroState();
}

class _FightIntroState extends State<FightIntro>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    duration: const Duration(milliseconds: 1650),
    vsync: this,
  );

  // The word arrives fast and overshoots, sits still, then punches out. The
  // overshoot is what makes it feel struck rather than faded in.
  late final Animation<double> _enter = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.43, 0.70, curve: Curves.easeOutBack),
  );
  late final Animation<double> _exit = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.86, 1.0, curve: Curves.easeIn),
  );
  late final Animation<double> _slash = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.40, 0.72, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _backdrop = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.82, 1.0, curve: Curves.easeOut),
  );

  /// Where the word is fully in and the hold begins.
  static const double _holdAt = 0.82;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    // animateTo scales the controller's duration by the distance covered, so
    // this is the first 720ms of the same one-second timeline; forward() plays
    // the rest.
    await _controller.animateTo(_holdAt);
    if (!mounted) return;
    await _controller.forward();
    if (mounted) widget.onDone();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          // Enter scales down from oversized; exit scales up and fades. Held
          // in one number so the word never jumps between the two phases.
          final scale = (2.6 - 1.6 * _enter.value) + 0.45 * _exit.value;
          final opacity = (_enter.value * (1 - _exit.value)).clamp(0.0, 1.0);
          final roundIn = Curves.easeOutBack.transform(
            (_controller.value / .18).clamp(0.0, 1.0),
          );
          final roundOut = ((.42 - _controller.value) / .12).clamp(0.0, 1.0);
          // easeOutBack intentionally overshoots 1.0. Keep that overshoot for
          // scale, but never pass it to Opacity: debug builds assert and flash
          // Flutter's red error screen between stages.
          final roundOpacity = (roundIn * roundOut).clamp(0.0, 1.0);

          return Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: Colors.black.withValues(
                  alpha: 0.55 * (1 - _backdrop.value),
                ),
              ),
              // Two bars crossing the screen in opposite directions: cheap,
              // reads as impact, and gives the eye something moving while the
              // word is still on its way in.
              _Slash(
                progress: _slash.value,
                fromLeft: true,
                top: 0.30,
                colour: widget.accent,
              ),
              _Slash(
                progress: _slash.value,
                fromLeft: false,
                top: 0.62,
                colour: widget.accent,
              ),
              // A ring thrown out from the middle as the word lands. The
              // slashes read as speed; this reads as impact, and between
              // them the card stops being a title and starts being an event.
              _Shockwave(progress: _slash.value, colour: widget.accent),
              Center(
                child: Opacity(
                  opacity: roundOpacity,
                  child: Transform.scale(
                    scale: .75 + roundIn * .25,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.roundText,
                          style: TextStyle(
                            color: widget.boss
                                ? BattleColors.enemy
                                : CombatStyle.gold,
                            fontSize: 38,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 7,
                          ),
                        ),
                        if (widget.subtitle.isNotEmpty)
                          Text(
                            widget.subtitle,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 2,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Center(
                child: Opacity(
                  opacity: opacity,
                  child: Transform.scale(
                    scale: scale,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Outlined behind, filled in front: the word stays
                        // legible over whatever the fighters are doing.
                        Text(
                          widget.text,
                          style: TextStyle(
                            fontSize: 56,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 8,
                            foreground: Paint()
                              ..style = PaintingStyle.stroke
                              ..strokeWidth = 2
                              ..color = widget.accent,
                          ),
                        ),
                        Text(
                          widget.text,
                          // Not const any more: the glow colour comes from
                          // the widget now, so the style is built per frame.
                          style: TextStyle(
                            fontSize: 56,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 8,
                            color: CombatStyle.ivory,
                            fontStyle: FontStyle.italic,
                            shadows: [
                              Shadow(
                                color: widget.accent.withValues(alpha: .4),
                                blurRadius: 16,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Slash extends StatelessWidget {
  const _Slash({
    required this.progress,
    required this.fromLeft,
    required this.top,
    this.colour = BattleColors.enemy,
  });

  final double progress;
  final bool fromLeft;
  final Color colour;

  /// Vertical position as a fraction of the screen.
  final double top;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    // Travels a full screen-width past the far edge, so it clears rather than
    // parking somewhere visible.
    final travel = (fromLeft ? -1 : 1) * width * (1 - progress) * 2;

    return Align(
      alignment: Alignment(0, top * 2 - 1),
      child: Transform.translate(
        offset: Offset(travel, 0),
        child: Transform.rotate(
          angle: fromLeft ? -0.06 : 0.06,
          child: Opacity(
            opacity: (1 - progress).clamp(0.0, 1.0) * 0.9,
            child: Container(
              height: 3,
              width: width * 1.2,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    colour.withValues(alpha: 0.9),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A ring thrown outwards from the centre of the screen.
///
/// Drawn as a plain circular border rather than painted: at one ring per card
/// there is nothing here a CustomPainter would buy, and a Container animates
/// off the same value the rest of the card already has.
class _Shockwave extends StatelessWidget {
  const _Shockwave({required this.progress, required this.colour});

  final double progress;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    if (progress <= 0 || progress >= 1) return const SizedBox.shrink();

    final reach = MediaQuery.sizeOf(context).shortestSide;
    final diameter = reach * (0.15 + 1.6 * progress);

    return Center(
      child: Opacity(
        opacity: (1 - progress) * 0.55,
        child: Container(
          width: diameter,
          height: diameter,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: colour, width: 3),
          ),
        ),
      ),
    );
  }
}

/// The card that closes a match.
///
/// Deliberately not shown the instant the last point of health goes: the
/// fighters have a death animation and cutting to a menu over the top of it
/// throws away the one moment the fight has been building to. The page holds
/// this back until the clip has played, and then this takes over — the word
/// lands like a blow, a ring goes out from it, and only afterwards do the
/// buttons arrive, so the player reads the result before they are asked to
/// decide anything.
class OutcomeCard extends StatefulWidget {
  const OutcomeCard({
    super.key,
    required this.victory,
    required this.onRematch,
    required this.onLeave,
    this.onMap,
    this.rematchLabel = 'REMATCH',
    this.subtitle,
    this.perfect = false,
    this.rewardXp = 0,
  });

  final bool victory;
  final VoidCallback onRematch;
  final VoidCallback onLeave;
  final VoidCallback? onMap;

  /// What the primary button says. A win moves up the ladder, so there it
  /// reads NEXT LEVEL rather than REMATCH — the button does a different
  /// thing and has to say so.
  final String rematchLabel;

  /// One line under the verdict: which rung was just cleared, or which one
  /// is being retried.
  final String? subtitle;
  final bool perfect;
  final int rewardXp;

  @override
  State<OutcomeCard> createState() => _OutcomeCardState();
}

class _OutcomeCardState extends State<OutcomeCard>
    with TickerProviderStateMixin {
  late final AnimationController _in = AnimationController(
    duration: const Duration(milliseconds: 950),
    vsync: this,
  )..forward();

  /// A slow breath under the word once it has landed. Without it the card is
  /// a still image, and a still image after a fight reads as a freeze rather
  /// than an ending.
  late final AnimationController _pulse = AnimationController(
    duration: const Duration(milliseconds: 1700),
    vsync: this,
  )..repeat(reverse: true);

  late final Animation<double> _word = CurvedAnimation(
    parent: _in,
    curve: const Interval(0.05, 0.5, curve: Curves.easeOutBack),
  );
  late final Animation<double> _ring = CurvedAnimation(
    parent: _in,
    curve: const Interval(0.05, 0.7, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _tail = CurvedAnimation(
    parent: _in,
    curve: const Interval(0.55, 1.0, curve: Curves.easeOut),
  );

  @override
  void dispose() {
    _in.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colour = widget.victory ? BattleColors.warning : BattleColors.enemy;
    final word = widget.victory ? 'VICTORY' : 'DEATH';
    final line = widget.victory
        ? widget.perfect
              ? 'PERFECT VICTORY'
              : 'ENEMY DOWN'
        : 'YOU HAVE FALLEN';

    return AnimatedBuilder(
      animation: Listenable.merge([_in, _pulse]),
      builder: (context, _) {
        final breath = 1 + 0.025 * _pulse.value;
        final scale = (3.0 - 2.0 * _word.value) * breath;

        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: Colors.black.withValues(alpha: 0.84 * _ring.value),
            ),
            const Positioned.fill(child: CombatAtmosphere(overlay: true)),
            _Shockwave(progress: _ring.value, colour: colour),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Opacity(
                    opacity: _word.value.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: scale,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Text(
                            word,
                            style: TextStyle(
                              fontSize: 52,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 10,
                              foreground: Paint()
                                ..style = PaintingStyle.stroke
                                ..strokeWidth = 2
                                ..color = colour,
                            ),
                          ),
                          Text(
                            word,
                            style: TextStyle(
                              fontSize: 52,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 10,
                              color: CombatStyle.ivory,
                              shadows: [
                                Shadow(
                                  color: colour.withValues(alpha: .4),
                                  blurRadius: 20,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 26),
                  Opacity(
                    opacity: _tail.value,
                    child: Column(
                      children: [
                        Text(
                          line,
                          style: TextStyle(
                            color: colour.withValues(alpha: 0.85),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 5,
                          ),
                        ),
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            widget.subtitle!,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.68),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 3,
                            ),
                          ),
                        ],
                        if (widget.victory && widget.rewardXp > 0)
                          TweenAnimationBuilder<double>(
                            tween: Tween(
                              begin: 0,
                              end: widget.rewardXp.toDouble(),
                            ),
                            duration: Duration(
                              milliseconds:
                                  MediaQuery.disableAnimationsOf(context)
                                  ? 0
                                  : 850,
                            ),
                            builder: (context, value, child) => Text(
                              '+${value.round()} XP',
                              style: const TextStyle(
                                color: Color(0xFFD9BC79),
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        const SizedBox(height: 18),
                        // Slides up as it arrives, so the eye is pulled to
                        // the word first and the buttons second.
                        Transform.translate(
                          offset: Offset(0, 16 * (1 - _tail.value)),
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                style: CombatStyle.primaryButton(),
                                onPressed: widget.onRematch,
                                icon: Icon(
                                  widget.victory
                                      ? Icons.arrow_forward
                                      : Icons.refresh,
                                ),
                                label: Text(widget.rematchLabel),
                              ),
                              if (widget.onMap != null)
                                TextButton(
                                  onPressed: widget.onMap,
                                  child: const Text('HARİTAYA DÖN'),
                                ),
                              TextButton(
                                onPressed: widget.onLeave,
                                child: const Text('KARAKTER SEÇİMİ'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
