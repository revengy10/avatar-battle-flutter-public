import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'world_coordinates.dart';
import 'world_navigation.dart';
import 'battle_preferences.dart';

// All samples use world coordinates, so chunk borders and revisits agree.
const _hash = worldHash;
const _noise = worldNoise;
const _height = worldHeight;
const _river = worldRiver;

class WorldTerrain extends StatefulWidget {
  const WorldTerrain({
    super.key,
    required this.seed,
    required this.view,
    required this.scale,
    required this.pointFor,
    this.legacyEncounterLimit = 0,
    this.completedSites = const {},
  });
  final int seed;
  final int legacyEncounterLimit;
  final Set<int> completedSites;
  final Rect view;
  final double scale;
  final Offset Function(int) pointFor;
  @override
  State<WorldTerrain> createState() => _WorldTerrainState();
}

class _WorldTerrainState extends State<WorldTerrain>
    with SingleTickerProviderStateMixin {
  ui.Image? _atlas, _oak, _outcrops, _surface;

  @override
  void initState() {
    super.initState();
    BattlePreferences.instance.addListener(_syncMotion);
    _loadArt('forest_tiles', (image) => _atlas = image);
    _loadArt('valley-surface', (image) => _surface = image);
    _loadArt('valley-outcrops', (image) => _outcrops = image);
    _loadArt('old-oak', (image) => _oak = image);
  }

  Future<void> _loadArt(String name, ValueChanged<ui.Image> save) async {
    try {
      final bytes = await rootBundle.load('assets/world/$name.png');
      final codec = await ui.instantiateImageCodec(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      try {
        final frame = await codec.getNextFrame();
        if (!mounted) {
          frame.image.dispose();
          return;
        }
        setState(() => save(frame.image));
      } finally {
        codec.dispose();
      }
    } catch (error) {
      // Keep the procedural ground usable if an asset cannot be loaded.
      debugPrint('World terrain atlas could not load: $error');
    }
  }

  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 60),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  void _syncMotion() {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context) ||
        BattlePreferences.instance.reducedMotion) {
      _time.stop();
    } else if (!_time.isAnimating) {
      _time.repeat();
    }
  }

  @override
  void dispose() {
    BattlePreferences.instance.removeListener(_syncMotion);
    _time.dispose();
    _atlas?.dispose();
    _oak?.dispose();
    _outcrops?.dispose();
    _surface?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const tile = 256.0;
    // Bound terrain samples by their projected screen size when zoomed out.
    final sampleStep = widget.scale < .75 ? 10 : (widget.scale < 1 ? 7 : 5);
    final view = widget.view;
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        for (
          var y = (view.top / tile).floor();
          y <= (view.bottom / tile).floor();
          y++
        )
          for (
            var x = (view.left / tile).floor();
            x <= (view.right / tile).floor();
            x++
          )
            Positioned(
              key: ValueKey('${widget.seed}:$x:$y:$sampleStep'),
              left: (x * tile - view.left) * widget.scale,
              top: (y * tile - view.top) * widget.scale,
              width: tile * widget.scale + .5,
              height: tile * widget.scale + .5,
              child: RepaintBoundary(
                child: CustomPaint(
                  isComplex: true,
                  painter: _Ground(
                    widget.seed,
                    x,
                    y,
                    _atlas,
                    _oak,
                    _outcrops,
                    _surface,
                    widget.pointFor,
                    widget.legacyEncounterLimit,
                    widget.completedSites,
                    sampleStep,
                  ),
                ),
              ),
            ),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _Atmosphere(widget.seed, view, widget.scale, _time),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// Three incised valleys per watershed. The middle channel follows the actual
// river. Dry side valleys share its meander and run through walkable saddles.
const _valleySpacing = 1900 / 3;
const _floors = [Color(0xff496448), Color(0xff948462), Color(0xff794e40)];
const _ledges = [Color(0xff768476), Color(0xffc6b898), Color(0xff525462)];

double _channelCoordinate(double wx, double wy, int seed) =>
    (wx - worldRiver(wy, 0, seed)) / _valleySpacing;

String valleyNameAt(Offset position, int seed) {
  final band = _channelCoordinate(position.dx, position.dy, seed).round();
  return const ['Yosun Vadisi', 'Aktaş Boğazı', 'Kor Geçidi'][(band + seed) %
      3];
}

double _wall(double lateral, int valley, double wy, int seed) {
  final shoulder = switch (valley % 3) {
    0 => .20,
    1 => .29,
    _ => .12,
  };
  final amount = ((lateral.abs() - shoulder) / (.5 - shoulder)).clamp(0.0, 1.0);
  // Both sides share the same pass height at their common watershed.
  final ridge = lateral < 0 ? valley - 1 : valley;
  final saddle = .72 + .28 * sin(wy / 178 + ridge + seed % 17);
  return amount * amount * (3 - 2 * amount) * saddle;
}

class _Ground extends CustomPainter {
  const _Ground(
    this.seed,
    this.x,
    this.y,
    this.atlas,
    this.oak,
    this.outcrops,
    this.surface,
    this.pointFor,
    this.legacyEncounterLimit,
    this.completedSites,
    this.sampleStep,
  );
  final int sampleStep;
  final int legacyEncounterLimit;
  final Set<int> completedSites;
  final int seed, x, y;
  final ui.Image? atlas, oak, outcrops, surface;
  final Offset Function(int) pointFor;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / 256, size.height / 256);
    final paint = Paint()..isAntiAlias = false;
    final navigation = WorldNavigation(
      seed,
      pointFor,
      legacyEncounterLimit: legacyEncounterLimit,
      openedPassages: completedSites,
    );
    final clearings = <Offset>[
      for (
        var cy = ((y * 256 - 220) / 440).floor();
        cy <= ((y * 256 + 476) / 440).ceil();
        cy++
      )
        for (
          var cx = ((x * 256 - 220) / 440).floor();
          cx <= ((x * 256 + 476) / 440).ceil();
          cx++
        )
          pointFor(encounterAt(cx, cy)),
    ];
    bool inClearing(double wx, double wy) {
      for (final point in clearings) {
        final dx = (wx - point.dx) / 105;
        final dy = (wy - point.dy - 10) / 120;
        if (dx * dx + dy * dy < 1) return true;
      }
      return false;
    }

    // Fine terrain grain with directional hill shading; no icon-like mountains.
    for (var py = 0; py < 256; py += sampleStep) {
      final rowY = y * 256.0 + py;
      final axis = worldRiver(rowY, 0, seed);
      final lightAxis = worldRiver(rowY - 8, 0, seed);
      for (var px = 0; px < 256; px += sampleStep) {
        final wx = x * 256.0 + px, wy = y * 256.0 + py;
        final h = _height(wx, wy, seed);
        final slope = h - _height(wx - 9, wy - 9, seed);
        final band = ((wx - 630) / 1900).round();
        final waterDistance = (wx - (axis + band * 1900)).abs();
        Color color;
        if (waterDistance < 34) {
          color = Color.lerp(
            const Color(0xFF193641),
            const Color(0xFF41747A),
            pow(waterDistance / 34, 2).toDouble(),
          )!;
        } else if (waterDistance < 48) {
          color = Color.lerp(
            const Color(0xFF75806D),
            const Color(0xFF273F32),
            (waterDistance - 34) / 14,
          )!;
        } else {
          color = h > .61
              ? Color.lerp(
                  const Color(0xFF414841),
                  const Color(0xFF879080),
                  ((h - .61) * 3).clamp(0, 1),
                )!
              : Color.lerp(
                  const Color(0xFF132B27),
                  const Color(0xFF425640),
                  h,
                )!;
        }
        if (waterDistance >= 48 && inClearing(wx, wy)) {
          color = Color.lerp(color, const Color(0xFF75664A), .48)!;
        }
        if (waterDistance >= 48) {
          final coordinate = (wx - axis) / _valleySpacing;
          final valley = coordinate.round();
          final lateral = coordinate - valley;
          final relief = _wall(lateral, valley, wy, seed);
          final litCoordinate = (wx - 12 - lightAxis) / _valleySpacing;
          final litValley = litCoordinate.round();
          final lighting =
              relief -
              _wall(litCoordinate - litValley, litValley, wy - 8, seed);
          final type = (valley + seed) % 3;
          final other = (valley + lateral.sign.toInt() + seed) % 3;
          final blend = ((lateral.abs() - .38) / .24).clamp(0.0, .5);
          final floor = Color.lerp(_floors[type], _floors[other], blend)!;
          final crest = Color.lerp(_ledges[type], _ledges[other], blend)!;
          final strata = sin((relief * 11 + h * 2.8) * pi);
          color = Color.lerp(color, Color.lerp(floor, crest, relief), .73)!;
          final facet = (lighting * 3.4 + relief * strata * .095).clamp(
            -.48,
            .46,
          );
          color = Color.lerp(
            color,
            facet > 0 ? const Color(0xffeadfc1) : const Color(0xff14202a),
            facet.abs(),
          )!;
        }
        final grain = (_noise(wx / 19, wy / 19, seed + 11) - .5) * .045;
        final shade = (slope * 6 + grain).clamp(-.24, .24);
        paint.color = Color.lerp(
          color,
          shade > 0 ? const Color(0xFFBBC4A1) : Colors.black,
          shade.abs(),
        )!;
        canvas.drawRect(
          Rect.fromLTWH(
            px.toDouble(),
            py.toDouble(),
            sampleStep + .5,
            sampleStep + .5,
          ),
          paint,
        );
        if (waterDistance > 48 &&
            worldHash(wx.toInt(), wy.toInt(), seed + 43) > .88) {
          // Sparse world-anchored grass grain avoids a repeated atlas grid.
          canvas.drawLine(
            Offset(px + 1.0, py + 3.0),
            Offset(px + 2.0, py + 1.0),
            Paint()
              ..color = const Color(0x355E7951)
              ..strokeWidth = .7,
          );
        }
      }
    }
    final strata = surface;
    if (strata != null) {
      // Reverse alternate repeats. The imagery remains world-locked when
      // scrolling and crosses chunk boundaries at exactly the same sample.
      final matrix = Matrix4.identity()
        ..translateByDouble(-x * 256.0, -y * 256.0, 0, 1)
        ..scaleByDouble(620 / strata.width, 620 / strata.height, 1, 1);
      final soil = Path()..fillType = PathFillType.evenOdd;
      soil.addRect(const Rect.fromLTWH(0, 0, 256, 256));
      final band = ((x * 256 + 128 - 630) / 1900).round();
      final shore = <Offset>[];
      for (int row = -1; row <= 17; row++) {
        final wy = y * 256.0 + row * 16;
        shore.add(Offset(_river(wy, band, seed) - x * 256, row * 16.0));
      }
      soil.addPolygon([
        for (final p in shore) p - const Offset(34, 0),
        for (final p in shore.reversed) p + const Offset(34, 0),
      ], true);
      for (final detail in [false, true]) {
        final transform = matrix.clone();
        if (detail) {
          transform.rotateZ(.71);
          transform.scaleByDouble(.57, .57, 1, 1);
          transform.translateByDouble(193, 71, 0, 1);
        }
        final shader = ui.ImageShader(
          strata,
          TileMode.mirror,
          TileMode.mirror,
          transform.storage,
          filterQuality: FilterQuality.low,
        );
        canvas.drawPath(
          soil,
          Paint()
            ..color = Color.fromRGBO(255, 255, 255, detail ? .40 : .73)
            ..shader = shader
            ..blendMode = BlendMode.softLight,
        );
        shader.dispose();
      }
    }
    paint.isAntiAlias = true;
    // Bank lips coincide with the 48-unit collision boundary. A bridge is
    // painted above them wherever a shared road crosses the river.
    for (
      var band = ((x * 256 - 1000) / 1900).floor();
      band <= ((x * 256 + 1200) / 1900).ceil();
      band++
    ) {
      for (final side in [-1.0, 1.0]) {
        final bank = Path();
        for (var sample = -1; sample <= 17; sample++) {
          final wy = y * 256.0 + sample * 16;
          final wx = _river(wy, band, seed) + side * 48;
          final local = Offset(wx - x * 256, wy - y * 256);
          if (sample == -1) {
            bank.moveTo(local.dx, local.dy);
          } else {
            bank.lineTo(local.dx, local.dy);
          }
        }
        canvas.drawPath(
          bank,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..color = const Color(0xA00C231F),
        );
        canvas.drawPath(
          bank,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = const Color(0xAA9C9B77),
        );
      }
    }
    final tileBounds = Rect.fromLTWH(
      x * 256.0,
      y * 256.0,
      256,
      256,
    ).inflate(32);
    // Connected footpaths use the same segments as collision and routing.
    // Draw in world space so the same path agrees across chunk boundaries.
    for (
      var cy = ((y * 256) / 440).floor() - 2;
      cy <= ((y * 256 + 256) / 440).ceil() + 1;
      cy++
    ) {
      for (
        var cx = ((x * 256) / 440).floor() - 2;
        cx <= ((x * 256 + 256) / 440).ceil() + 1;
        cx++
      ) {
        final a = pointFor(encounterAt(cx, cy));
        for (final b in navigation.connectionsFrom(cx, cy)) {
          if (!tileBounds.overlaps(Rect.fromPoints(a, b).inflate(1))) continue;
          final origin = Offset(x * 256.0, y * 256.0);
          final length = (b - a).distance;
          if (length < 1) continue;
          final direction = (b - a) / length;
          final cross = Offset(-direction.dy, direction.dx);
          // A broken verge stays within the navigable road. Sample in world
          // space so banks and wheel tracks meet across terrain tile seams.
          final verge = Path(), tread = Path();
          final farEdge = <Offset>[];
          final segments = (length / 14).ceil();
          for (var j = 0; j <= segments; j++) {
            final q = Offset.lerp(a, b, j / segments)!;
            final local = q - origin;
            final grain = _noise(q.dx / 33, q.dy / 33, seed + 19);
            final near = local + cross * (18 + grain * 7);
            farEdge.add(local - cross * (25 - grain * 6));
            final track = local + cross * ((grain - .5) * 10);
            if (j == 0) {
              verge.moveTo(near.dx, near.dy);
              tread.moveTo(track.dx, track.dy);
            } else {
              verge.lineTo(near.dx, near.dy);
              tread.lineTo(track.dx, track.dy);
            }
          }
          for (final q in farEdge.reversed) {
            verge.lineTo(q.dx, q.dy);
          }
          canvas.drawPath(
            verge..close(),
            Paint()..color = const Color(0x686E634A),
          );
          canvas.drawPath(
            tread,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = 8
              ..color = const Color(0x537F745A),
          );
          final samples = ((b - a).distance / 8).ceil();
          for (var step = 0; step <= samples; step++) {
            final t = step / samples;
            final p = a + (b - a) * t;
            final river =
                (p.dx - _river(p.dy, ((p.dx - 630) / 1900).round(), seed))
                    .abs();
            final local = p - origin;
            if (river < 54) {
              canvas.drawLine(
                local - cross * 21,
                local + cross * 21,
                Paint()
                  ..color = const Color(0xFFB49A6A)
                  ..strokeWidth = 6,
              );
              for (final side in [-1.0, 1.0]) {
                final rail = local + cross * (side * 21);
                canvas.drawLine(
                  rail - direction * 5,
                  rail + direction * 5,
                  Paint()
                    ..color = const Color(0xFF483F2D)
                    ..strokeWidth = 3,
                );
              }
            } else if (_hash(cx * 83 + step, cy, seed + 79) > .65) {
              final pebble =
                  local + cross * ((_hash(cx, step, seed + 80) - .5) * 27);
              canvas.drawOval(
                Rect.fromCenter(center: pebble, width: 3, height: 1.8),
                Paint()..color = const Color(0x50716B52),
              );
            }
          }
        }
      }
    }
    // Sparse authored rocks sit beneath the tree layer, away from the water.
    if (atlas != null) {
      for (var gy = -1; gy < 5; gy++) {
        for (var gx = -1; gx < 5; gx++) {
          final cx = x * 4 + gx, cy = y * 4 + gy;
          if (_hash(cx, cy, seed + 61) < .86) continue;
          final wx = cx * 64.0 + _hash(cx, cy, seed + 62) * 28;
          final wy = cy * 64.0 + _hash(cx, cy, seed + 63) * 28;
          if (inClearing(wx, wy)) continue;
          if (navigation.onRoad(Offset(wx, wy), radius: 42)) continue;
          if ((wx - _river(wy, ((wx - 630) / 1900).round(), seed)).abs() < 48) {
            continue;
          }
          canvas.drawImageRect(
            atlas!,
            const Rect.fromLTWH(216, 270, 36, 18),
            Rect.fromLTWH(wx - x * 256 - 18, wy - y * 256 - 14, 36, 18),
            Paint()
              ..filterQuality = FilterQuality.none
              ..colorFilter = const ColorFilter.mode(
                Color(0xFFBCC6BE),
                BlendMode.modulate,
              ),
          );
        }
      }
    }
    // Authored canopy clusters; procedural silhouettes remain a load fallback.
    for (var gy = -1; gy < 12; gy++) {
      for (var gx = -1; gx < 9; gx++) {
        final cx = x * 8 + gx, cy = y * 8 + gy;
        final wx = cx * 32.0 + _hash(cx, cy, seed + 5) * 20;
        final wy = cy * 32.0 + _hash(cx, cy, seed + 9) * 20;
        if (!navigation.hasTree(cx, cy)) continue;
        final p = Offset(wx - x * 256, wy - y * 256);
        final valley = _channelCoordinate(wx, wy, seed);
        final geology = (valley.round() + seed) % 3;
        final sheet = outcrops;
        final chance = _hash(cx, cy, seed + 207);
        if (sheet != null && chance < const [.24, .80, .92][geology]) {
          final cell = sheet.width / 3;
          final width = 40 + _hash(cx, cy, seed + 198) * 32;
          final height = width * sheet.height / cell;
          canvas.drawImageRect(
            sheet,
            Rect.fromLTWH(cell * geology, 0, cell, sheet.height.toDouble()),
            Rect.fromLTWH(p.dx - width / 2, p.dy - height * .80, width, height),
            Paint()..filterQuality = FilterQuality.low,
          );
          continue;
        }
        final oldOak = oak;
        if (oldOak != null && _hash(cx, cy, seed + 121) < .33) {
          final width = 43 + _hash(cx, cy, seed + 122) * 11;
          final height = width * oldOak.height / oldOak.width;
          canvas.drawImageRect(
            oldOak,
            Rect.fromLTWH(
              0,
              0,
              oldOak.width.toDouble(),
              oldOak.height.toDouble(),
            ),
            Rect.fromLTWH(p.dx - width / 2, p.dy - height, width, height),
            Paint()..filterQuality = FilterQuality.low,
          );
          continue;
        }
        if (atlas != null) {
          // Bottom-anchored trees are painted north-to-south for depth.
          // Include off-chunk anchors below so tall crowns never get cut at
          // a chunk seam. Keep the original atlas, without bitmap processing.
          final treeScale = .8 + _hash(cx, cy, seed + 32) * .25;
          final width = 36 * treeScale, height = 72 * treeScale;
          canvas.drawImageRect(
            atlas!,
            const Rect.fromLTWH(144, 54, 36, 72),
            Rect.fromLTWH(p.dx - width / 2, p.dy - height, width, height),
            Paint()
              ..filterQuality = FilterQuality.none
              ..colorFilter = const ColorFilter.mode(
                Color(0xFFD0D6CD),
                BlendMode.modulate,
              ),
          );
          continue;
        }
        final radius = 9 + _hash(cx, cy, seed) * 13;
        final crown = Path();
        // Irregular branching silhouette rather than repeated circular icons.
        for (var j = 0; j < 24; j++) {
          final angle = j * pi / 12;
          final reach = radius * (.65 + .35 * _hash(cx * 31 + j, cy, seed));
          final vertex = p + Offset(cos(angle) * reach, sin(angle) * reach);
          if (j == 0) {
            crown.moveTo(vertex.dx, vertex.dy);
          } else {
            crown.lineTo(vertex.dx, vertex.dy);
          }
        }
        crown.close();
        canvas.drawPath(
          crown.shift(const Offset(4, 7)),
          paint
            ..color = const Color(0x35050909)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
        );
        paint.maskFilter = null;
        paint.color = Colors.white;
        paint.shader = const RadialGradient(
          center: Alignment(-.4, -.5),
          colors: [Color(0xFF4D6550), Color(0xFF21392F), Color(0xFF192C26)],
        ).createShader(Rect.fromCircle(center: p, radius: radius));
        canvas.drawPath(crown, paint);
        paint.shader = null;
        // Low-contrast broken ridges read as leaves, not outlined badges.
        for (var j = 0; j < 7; j++) {
          final offset = Offset(
            (_hash(cx * 7 + j, cy, seed + 2) - .5) * radius,
            (_hash(cx, cy * 7 + j, seed + 4) - .5) * radius,
          );
          canvas.drawLine(
            p + offset,
            p + offset + const Offset(3, -2),
            paint
              ..color = const Color(0x304D6B51)
              ..strokeWidth = 1.2,
          );
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Ground old) =>
      seed != old.seed ||
      x != old.x ||
      y != old.y ||
      atlas != old.atlas ||
      oak != old.oak ||
      outcrops != old.outcrops ||
      surface != old.surface ||
      sampleStep != old.sampleStep ||
      legacyEncounterLimit != old.legacyEncounterLimit ||
      completedSites != old.completedSites;
}

class _Atmosphere extends CustomPainter {
  _Atmosphere(this.seed, this.view, this.scale, this.time)
    : super(repaint: time);
  final int seed;
  final Rect view;
  final double scale;
  final Animation<double> time;
  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value * 2 * pi;
    final paint = Paint();
    // Slow, seamless fog banks. The 60-second cycle closes without a jump.
    for (
      var row = (view.top / 450).floor() - 1;
      row <= (view.bottom / 450).ceil();
      row++
    ) {
      for (
        var col = (view.left / 600).floor() - 1;
        col <= (view.right / 600).ceil();
        col++
      ) {
        final phase = _hash(col, row, seed) * 6.28;
        final p = Offset(
          (col * 600 + sin(t + phase) * 65 - view.left) * scale,
          (row * 450 + cos(t + phase) * 28 - view.top) * scale,
        );
        final bounds = Rect.fromCenter(
          center: p,
          width: 650 * scale,
          height: 190 * scale,
        );
        paint.shader = const RadialGradient(
          colors: [Color(0x185F8984), Color(0x005F8984)],
        ).createShader(bounds);
        canvas.drawOval(bounds, paint);
      }
    }
    paint.shader = null;
    paint.color = const Color(0x446EA0AC);
    paint.strokeWidth = 1;
    for (
      var band = ((view.left - 950) / 1900).floor();
      band <= ((view.right + 300) / 1900).ceil();
      band++
    ) {
      for (
        var i = (view.top / 55).floor() - 1;
        i <= (view.bottom / 55).ceil();
        i++
      ) {
        final wy = i * 55.0 + sin(t + i) * 8;
        final wx = _river(wy, band, seed);
        final p = Offset((wx - view.left) * scale, (wy - view.top) * scale);
        canvas.drawLine(
          p - Offset(6 * scale, 0),
          p + Offset(5 * scale, 0),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Atmosphere old) =>
      seed != old.seed || view != old.view || scale != old.scale;
}
