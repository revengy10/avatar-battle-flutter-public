import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shared presentation only. No combat state or input lives in this layer.
class CombatStyle {
  static const String missCallout = 'ISKA';
  CombatStyle._();

  static const ink = Color(0xFF090D12);
  static const steel = Color(0xFF1C2730);
  static const gold = Color(0xFFD6B777);
  static const ivory = Color(0xFFF1E7D3);

  static Color masteryAccent(int level) => switch (level) {
    >= 10 => const Color(0xFFFF5B61),
    >= 8 => gold,
    >= 5 => const Color(0xFFC18CFF),
    >= 3 => const Color(0xFF79C9FF),
    _ => const Color(0xFF66D48B),
  };

  static ButtonStyle primaryButton() => ElevatedButton.styleFrom(
    backgroundColor: gold,
    foregroundColor: ink,
    disabledBackgroundColor: steel,
    disabledForegroundColor: Colors.white38,
    minimumSize: const Size(48, 52),
    elevation: 0,
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
    shape: const BeveledRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(8)),
      side: BorderSide(color: Color(0xFFF2D9A8)),
    ),
    textStyle: const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w900,
      letterSpacing: 1.5,
    ),
  );
}

/// Low-cost atmospheric layer. Its own repaint boundary prevents the ambient
/// animation from rebuilding the page or the embedded Unity platform view.
class CombatAtmosphere extends StatefulWidget {
  const CombatAtmosphere({super.key, this.overlay = false});
  final bool overlay;

  @override
  State<CombatAtmosphere> createState() => _CombatAtmosphereState();
}

class _CombatAtmosphereState extends State<CombatAtmosphere>
    with SingleTickerProviderStateMixin {
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _time.stop();
    } else {
      _time.repeat();
    }
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _AtmospherePainter(_time, overlay: widget.overlay),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

class _AtmospherePainter extends CustomPainter {
  _AtmospherePainter(this.time, {required this.overlay}) : super(repaint: time);
  final Animation<double> time;
  final bool overlay;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final p = Paint();
    if (!overlay) {
      canvas.drawRect(
        rect,
        p
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF23303A), Color(0xFF10171D), CombatStyle.ink],
            stops: [0, 0.42, 1],
          ).createShader(rect),
      );
      // Stone ribs in perspective, kept dim behind text and character art.
      p.shader = null;
      for (var i = 0; i < 7; i++) {
        final x = size.width * (i / 6);
        canvas.drawLine(
          Offset(x, 0),
          Offset(size.width * .5 + (x - size.width * .5) * 1.8, size.height),
          p
            ..color = const Color(0x0AD6B777)
            ..strokeWidth = 1,
        );
      }
      canvas.drawCircle(
        Offset(size.width * .78, size.height * .20),
        size.width * .5,
        p
          ..shader =
              const RadialGradient(
                colors: [Color(0x14D6B777), Color(0x00D6B777)],
              ).createShader(
                Rect.fromCircle(
                  center: Offset(size.width * .78, size.height * .20),
                  radius: size.width * .5,
                ),
              ),
      );
    }
    // Borders darken while the centre stays clear for the combat silhouettes.
    canvas.drawRect(
      rect,
      p
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: overlay ? .60 : .1),
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: overlay ? .42 : .55),
          ],
          stops: const [0, .25, .63, 1],
        ).createShader(rect),
    );
    p.shader = null;
    for (var i = 0; i < (overlay ? 12 : 24); i++) {
      final phase = (time.value + i * .137) % 1;
      final x =
          ((i * .618) % 1) * size.width +
          math.sin(phase * math.pi * 2 + i) * 12;
      final y = size.height * (1 - phase);
      final alpha = math.sin(phase * math.pi) * (overlay ? .20 : .34);
      canvas.drawLine(
        Offset(x, y),
        Offset(x + 1, y + 2 + i % 3),
        p
          ..color = CombatStyle.gold.withValues(alpha: alpha)
          ..strokeWidth = i.isEven ? 1 : 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_AtmospherePainter old) =>
      old.overlay != overlay || old.time != time;
}

/// Purpose-drawn combat insignia in place of general app toolbar icons.
class CombatGlyph extends StatelessWidget {
  const CombatGlyph({
    super.key,
    required this.icon,
    required this.color,
    required this.size,
  });
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _GlyphPainter(icon, color)),
  );
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.icon, this.color);
  final IconData icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 32, size.height / 32);
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round;
    if (icon == Icons.shield || icon == Icons.shield_moon) {
      final shield = Path()
        ..moveTo(16, 2)
        ..lineTo(28, 7)
        ..lineTo(26, 21)
        ..quadraticBezierTo(23, 27, 16, 31)
        ..quadraticBezierTo(9, 27, 6, 21)
        ..lineTo(4, 7)
        ..close();
      canvas.drawPath(shield, p..style = PaintingStyle.stroke);
      canvas.drawLine(const Offset(16, 6), const Offset(16, 26), p);
      canvas.drawLine(const Offset(9, 13), const Offset(23, 13), p);
    } else if (icon == Icons.local_fire_department) {
      final flame = Path()
        ..moveTo(17, 1)
        ..cubicTo(20, 12, 28, 11, 27, 22)
        ..cubicTo(26, 34, 5, 34, 5, 21)
        ..quadraticBezierTo(5, 16, 10, 12)
        ..lineTo(12, 19)
        ..quadraticBezierTo(18, 12, 17, 1)
        ..close();
      canvas.drawPath(flame, p..style = PaintingStyle.stroke);
      canvas.drawPath(
        Path()
          ..moveTo(16, 17)
          ..lineTo(21, 25)
          ..lineTo(16, 30)
          ..lineTo(12, 25)
          ..close(),
        p..style = PaintingStyle.fill,
      );
    } else {
      for (final mirrored in [false, true]) {
        canvas.save();
        if (mirrored) {
          canvas.translate(32, 0);
          canvas.scale(-1, 1);
        }
        canvas.drawPath(
          Path()
            ..moveTo(6, 3)
            ..lineTo(12, 6)
            ..lineTo(26, 24)
            ..lineTo(23, 27)
            ..lineTo(8, 10)
            ..close(),
          p..style = PaintingStyle.stroke,
        );
        canvas.drawLine(
          const Offset(19, 27),
          const Offset(28, 20),
          p..strokeWidth = 2,
        );
        canvas.drawLine(const Offset(24, 26), const Offset(29, 31), p);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.icon != icon || old.color != color;
}
