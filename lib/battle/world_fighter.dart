import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Reuses the authored Unity run sheets; never warps the generated portrait.
class WorldFighter extends StatefulWidget {
  const WorldFighter({
    super.key,
    required this.fighter,
    required this.frame,
    required this.facingLeft,
  });
  final String fighter;
  final int frame;
  final bool facingLeft;
  @override
  State<WorldFighter> createState() => _WorldFighterState();
}

class _WorldFighterState extends State<WorldFighter> {
  ui.Image? _image;
  Rect? _crop;
  int _count = 8;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(WorldFighter old) {
    super.didUpdateWidget(old);
    if (old.fighter != widget.fighter) _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final key = widget.fighter;
    final count = switch (key) {
      'knight' => 7,
      'adventurer' => 6,
      'samurai' => 16,
      _ => 8,
    };
    try {
      final bytes = await rootBundle.load('assets/world/fighters/$key.png');
      final codec = await ui.instantiateImageCodec(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      final ui.Image image;
      try {
        image = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final width = image.width ~/ count;
      var left = width, right = 0, top = image.height, bottom = 0;
      if (rgba != null) {
        for (var y = 0; y < image.height; y++) {
          for (var x = 0; x < image.width; x++) {
            if (rgba.getUint8((y * image.width + x) * 4 + 3) < 32) continue;
            final localX = x % width;
            if (localX < left) left = localX;
            if (localX > right) right = localX;
            if (y < top) top = y;
            if (y > bottom) bottom = y;
          }
        }
      }
      if (!mounted || generation != _generation) {
        image.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = image;
        _count = count;
        _crop = right >= left
            ? Rect.fromLTRB(
                left.toDouble(),
                top.toDouble(),
                right + 1.0,
                bottom + 1.0,
              )
            : Rect.fromLTWH(0, 0, width.toDouble(), image.height.toDouble());
      });
    } catch (_) {
      /* A missing sheet leaves the location marker visible. */
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _FighterPainter(
      _image,
      _crop,
      widget.frame % _count,
      _count,
      widget.facingLeft != (widget.fighter == 'bringer_of_death'),
    ),
  );
}

class _FighterPainter extends CustomPainter {
  _FighterPainter(this.image, this.crop, this.frame, this.count, this.flip);
  final ui.Image? image;
  final Rect? crop;
  final int frame, count;
  final bool flip;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height - 3),
        width: 30,
        height: 9,
      ),
      Paint()..color = Colors.black45,
    );
    if (image == null || crop == null) {
      canvas.drawCircle(
        Offset(size.width / 2, size.height - 7),
        7,
        Paint()..color = const Color(0xFFD9BC79),
      );
      return;
    }
    final scale = (size.height - 5) / crop!.height;
    final width = crop!.width * scale;
    canvas.save();
    if (flip) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    canvas.drawImageRect(
      image!,
      crop!.shift(Offset(frame * image!.width / count, 0)),
      Rect.fromLTWH((size.width - width) / 2, 0, width, size.height - 5),
      Paint()..filterQuality = FilterQuality.none,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FighterPainter old) =>
      old.image != image || old.frame != frame || old.flip != flip;
}
