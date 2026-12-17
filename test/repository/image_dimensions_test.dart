import 'package:avatarx/repository/image_dimensions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('calculateLowResolutionImageDimensions', () {
    test('keeps square images square at 720p scale', () {
      final dimensions = calculateLowResolutionImageDimensions(
        sourceWidth: 1024,
        sourceHeight: 1024,
      );

      expect(dimensions.width, 720);
      expect(dimensions.height, 720);
    });

    test('fits landscape 16:9 images into 1280x720', () {
      final dimensions = calculateLowResolutionImageDimensions(
        sourceWidth: 1920,
        sourceHeight: 1080,
      );

      expect(dimensions.width, 1280);
      expect(dimensions.height, 720);
    });

    test('fits portrait 9:16 images into 720x1280', () {
      final dimensions = calculateLowResolutionImageDimensions(
        sourceWidth: 1080,
        sourceHeight: 1920,
      );

      expect(dimensions.width, 720);
      expect(dimensions.height, 1280);
    });

    test('preserves 4:3 images at a 720px short edge', () {
      final dimensions = calculateLowResolutionImageDimensions(
        sourceWidth: 4032,
        sourceHeight: 3024,
      );

      expect(dimensions.width, 960);
      expect(dimensions.height, 720);
    });

    test('maxEdge=512 caps portrait long edge at 512', () {
      final dimensions = calculateLowResolutionImageDimensions(
        sourceWidth: 1080,
        sourceHeight: 1920,
        maxEdge: 512,
      );

      expect(dimensions.height, 512);
      expect(dimensions.width, lessThanOrEqualTo(512));
    });

    test('maxEdge=512 caps landscape long edge at 512', () {
      final dimensions = calculateLowResolutionImageDimensions(
        sourceWidth: 1920,
        sourceHeight: 1080,
        maxEdge: 512,
      );

      expect(dimensions.width, 512);
      expect(dimensions.height, lessThanOrEqualTo(512));
    });

    test('maxEdge=512 keeps square images square at 512', () {
      final dimensions = calculateLowResolutionImageDimensions(
        sourceWidth: 1024,
        sourceHeight: 1024,
        maxEdge: 512,
      );

      expect(dimensions.width, 512);
      expect(dimensions.height, 512);
    });
  });
}
