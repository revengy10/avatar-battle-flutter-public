import 'dart:math' as math;

class ImageDimensions {
  final int width;
  final int height;

  const ImageDimensions({required this.width, required this.height});
}

const _maxLandscapeWidth = 1280;
const _maxLandscapeHeight = 720;
const _maxPortraitWidth = 720;
const _maxPortraitHeight = 1280;
const _dimensionStep = 8;

ImageDimensions calculateLowResolutionImageDimensions({
  required int sourceWidth,
  required int sourceHeight,
  int? maxEdge,
}) {
  if (sourceWidth <= 0 || sourceHeight <= 0) {
    final fallback = maxEdge ?? 720;
    return ImageDimensions(width: fallback, height: fallback);
  }

  final int maxWidth;
  final int maxHeight;
  if (maxEdge != null) {
    maxWidth = maxEdge;
    maxHeight = maxEdge;
  } else {
    final isLandscape = sourceWidth >= sourceHeight;
    maxWidth = isLandscape ? _maxLandscapeWidth : _maxPortraitWidth;
    maxHeight = isLandscape ? _maxLandscapeHeight : _maxPortraitHeight;
  }
  final scale = math.min(maxWidth / sourceWidth, maxHeight / sourceHeight);

  return ImageDimensions(
    width: _roundToStep(sourceWidth * scale),
    height: _roundToStep(sourceHeight * scale),
  );
}

int _roundToStep(double value) {
  return math.max(
    _dimensionStep,
    (value / _dimensionStep).round() * _dimensionStep,
  );
}
