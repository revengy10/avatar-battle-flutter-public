import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:flutter/material.dart';

import 'style_backdrop.dart';

/// Input for [flattenOnBackdrop]; `compute` takes a single argument.
class FlattenRequest {
  final Uint8List sprite;
  final String style;
  const FlattenRequest(this.sprite, this.style);
}

/// Bakes the archetype backdrop behind the transparent sprite.
///
/// Saving the sprite as-is would land a transparent PNG in the gallery, which
/// most viewers show on black. The saved image should look like what the user
/// saw on screen, so the same gradient is painted underneath.
Uint8List flattenOnBackdrop(FlattenRequest request) {
  final sprite = img.decodeImage(request.sprite);
  if (sprite == null) return request.sprite;

  final colors =
      styleBackdrops[request.style] ??
      const [Color(0xFF232733), Color(0xFF4A5162)];
  final top = colors.first;
  final bottom = colors.last;

  final canvas = img.Image(
    width: sprite.width,
    height: sprite.height,
    numChannels: 4,
  );

  final lastRow = (canvas.height - 1).clamp(1, canvas.height);
  for (var y = 0; y < canvas.height; y++) {
    final t = y / lastRow;
    final r = ((top.r + (bottom.r - top.r) * t) * 255).round();
    final g = ((top.g + (bottom.g - top.g) * t) * 255).round();
    final b = ((top.b + (bottom.b - top.b) * t) * 255).round();
    for (var x = 0; x < canvas.width; x++) {
      canvas.setPixelRgba(x, y, r, g, b, 255);
    }
  }

  img.compositeImage(canvas, sprite);
  return Uint8List.fromList(img.encodePng(canvas));
}
