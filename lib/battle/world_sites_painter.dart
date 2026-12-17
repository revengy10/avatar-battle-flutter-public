import 'package:flutter/material.dart';
import 'world_regions.dart';

/// Six authored arrangements. Their centres are the navigation clearings;
/// scenery is deliberately outside the interactive fighter's silhouette.
class WorldSitesPainter extends CustomPainter {
  const WorldSitesPainter(
    this.seed,
    this.view,
    this.scale,
    this.points,
    this.completed,
  );
  final int seed;
  final Rect view;
  final double scale;
  final Map<int, Offset> points;
  final Set<int> completed;

  void _shadow(Canvas c, Rect r) => c.drawOval(
    r.shift(const Offset(5, 7)),
    Paint()..color = const Color(0x77071311),
  );

  @override
  void paint(Canvas canvas, Size size) {
    for (final entry in points.entries) {
      final site = WorldSite.forEncounter(seed, entry.key);
      if (!site.hasQuest) continue;
      final cleared = completed.contains(site.id);
      final p = (entry.value - view.topLeft) * scale;
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.scale(scale);
      final stone = Paint()..color = const Color(0xFF666D62);
      final highlight = Paint()..color = const Color(0xFF949582);
      if (site.kind == WorldSiteKind.camp) {
        for (final p in WorldSite.campLayouts[site.variant]) {
          _shadow(canvas, Rect.fromCenter(center: p, width: 55, height: 27));
          final roof = Path()
            ..moveTo(p.dx - 24, p.dy + 8)
            ..lineTo(p.dx, p.dy - 26)
            ..lineTo(p.dx + 25, p.dy + 8)
            ..close();
          canvas.drawPath(
            roof,
            Paint()
              ..color = cleared
                  ? const Color(0xFF526E5D)
                  : const Color(0xFF7C5544),
          );
          canvas.drawPath(
            Path()
              ..moveTo(p.dx, p.dy - 26)
              ..lineTo(p.dx + 25, p.dy + 8)
              ..lineTo(p.dx + 4, p.dy + 8)
              ..close(),
            Paint()..color = const Color(0xFF443E33),
          );
          canvas.drawLine(
            p + const Offset(-24, 8),
            p + const Offset(25, 8),
            Paint()
              ..color = const Color(0xFFAD9672)
              ..strokeWidth = 2,
          );
          canvas.drawRect(
            Rect.fromLTWH(p.dx - 5, p.dy - 2, 10, 11),
            Paint()..color = const Color(0xFF292D27),
          );
        }
      } else if (site.kind == WorldSiteKind.shrine) {
        for (final p in WorldSite.shrineLayouts[site.variant]) {
          _shadow(canvas, Rect.fromCenter(center: p, width: 31, height: 18));
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(p.dx - 12, p.dy - 32, 24, 35),
              const Radius.circular(3),
            ),
            stone,
          );
          canvas.drawRect(
            Rect.fromLTWH(p.dx - 13, p.dy - 34, 26, 6),
            highlight,
          );
          canvas.drawLine(
            p + const Offset(-6, -25),
            p + const Offset(-6, -2),
            Paint()
              ..color = const Color(0xFF899180)
              ..strokeWidth = 2,
          );
        }
        final altar = Rect.fromCenter(
          center: const Offset(0, 83),
          width: 43,
          height: 23,
        );
        _shadow(canvas, altar);
        canvas.drawRRect(
          RRect.fromRectAndRadius(altar, const Radius.circular(4)),
          stone,
        );
        canvas.drawRect(Rect.fromLTWH(-19, 72, 38, 5), highlight);
        canvas.drawCircle(
          const Offset(0, 72),
          4,
          Paint()
            ..color = cleared
                ? const Color(0xFF8CBFA4)
                : const Color(0xFFB7A679),
        );
      } else {
        final tilt = site.variant == 0 ? 1.0 : -1.0;
        for (final side in [-1.0, 1.0]) {
          final p = Offset(side * 80, side * tilt * 22);
          _shadow(canvas, Rect.fromCenter(center: p, width: 32, height: 20));
          canvas.drawRect(Rect.fromLTWH(p.dx - 10, p.dy - 40, 20, 43), stone);
          canvas.drawRect(
            Rect.fromLTWH(p.dx - 14, p.dy - 42, 28, 8),
            highlight,
          );
        }
        if (!cleared) {
          canvas.drawLine(
            Offset(-70, -tilt * 22),
            Offset(70, tilt * 22),
            Paint()
              ..color = const Color(0xFF84674A)
              ..strokeWidth = 6,
          );
          for (var i = -2; i <= 2; i++) {
            canvas.drawLine(
              Offset(i * 22.0, i * tilt * 6 - 10),
              Offset(i * 22.0, i * tilt * 6 + 10),
              Paint()
                ..color = const Color(0xFFB39C73)
                ..strokeWidth = 3,
            );
          }
        }
      }
      final label = TextPainter(
        text: TextSpan(
          text: cleared ? site.completedLabel : site.title,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: cleared ? const Color(0xFFADD1B7) : const Color(0xFFE3D0A1),
            shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(-label.width / 2, -111));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(WorldSitesPainter old) =>
      seed != old.seed ||
      view != old.view ||
      scale != old.scale ||
      completed != old.completed ||
      points != old.points;
}
