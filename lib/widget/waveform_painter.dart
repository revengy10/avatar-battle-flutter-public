import 'package:flutter/material.dart';

/// Symmetric center-aligned waveform that mimics the Figma chatbot design.
///
/// Low-amplitude positions render as small dots; high-amplitude positions as
/// vertical bars mirrored above/below the center line. The drawing is anchored
/// to the right edge — the newest sample appears on the right and the older
/// samples scroll out on the left, giving a real-time recording feel.
class WaveformPainter extends CustomPainter {
  final List<double> samples;
  final Color color;

  const WaveformPainter({required this.samples, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const slotWidth = 6.0; // bar/dot column width (incl. gap)
    const barWidth = 2.0;
    const dotRadius = 1.0;
    const dotThreshold = 0.12; // below this amplitude, draw a dot instead
    const minBarHalf = 2.0;

    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth;
    final dotPaint = Paint()..color = color;

    final centerY = size.height / 2;
    final totalSlots = (size.width / slotWidth).floor();
    if (totalSlots <= 0) return;

    // Anchor newest sample to the right edge; pad the left with zeros
    // (which render as dots) until enough real samples are available.
    final visible = List<double>.filled(totalSlots, 0.0);
    if (samples.isNotEmpty) {
      final take = samples.length > totalSlots ? totalSlots : samples.length;
      final src = samples.sublist(samples.length - take);
      for (int i = 0; i < take; i++) {
        visible[totalSlots - take + i] = src[i];
      }
    }

    for (int i = 0; i < totalSlots; i++) {
      final amp = visible[i];
      final x = i * slotWidth + slotWidth / 2;
      if (amp < dotThreshold) {
        canvas.drawCircle(Offset(x, centerY), dotRadius, dotPaint);
      } else {
        final halfH = (amp * centerY).clamp(minBarHalf, centerY);
        canvas.drawLine(
          Offset(x, centerY - halfH),
          Offset(x, centerY + halfH),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant WaveformPainter old) =>
      old.samples.length != samples.length ||
      (samples.isNotEmpty &&
          old.samples.isNotEmpty &&
          old.samples.last != samples.last);
}

class DashedLinePainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double dashLength;
  final double gapLength;

  const DashedLinePainter({
    required this.color,
    this.strokeWidth = 1,
    this.dashLength = 4,
    this.gapLength = 3,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    double startX = 0;
    while (startX < size.width) {
      final endX = startX + dashLength;
      canvas.drawLine(
        Offset(startX, size.height / 2),
        Offset(endX.clamp(0, size.width), size.height / 2),
        paint,
      );
      startX = endX + gapLength;
    }
  }

  @override
  bool shouldRepaint(covariant DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}
