import 'package:flutter/material.dart';
import 'package:avatarx/models/photo_response.dart';

/// Reusable widget that displays an avatar image from a [PhotoResponse].
///
/// Supports network URLs, in-memory bytes, and shows appropriate
/// loading/error placeholders.
class AvatarImageWidget extends StatelessWidget {
  final PhotoResponse response;
  final BoxFit fit;

  const AvatarImageWidget({
    super.key,
    required this.response,
    this.fit = BoxFit.contain,
  });

  @override
  Widget build(BuildContext context) {
    if (response.hasImageUrl) {
      return Image.network(
        response.imageUrl!,
        fit: fit,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return Container(
            height: 250,
            color: Colors.grey.shade200,
            child: Center(
              child: CircularProgressIndicator(
                value: loadingProgress.expectedTotalBytes != null
                    ? loadingProgress.cumulativeBytesLoaded /
                          loadingProgress.expectedTotalBytes!
                    : null,
              ),
            ),
          );
        },
        errorBuilder: (context, error, stackTrace) => Container(
          height: 250,
          color: Colors.grey.shade200,
          child: Icon(Icons.image, size: 80, color: Colors.grey.shade400),
        ),
      );
    } else if (response.hasImageBytes) {
      return Image.memory(response.imageBytes!, fit: fit);
    } else {
      return Container(
        height: 250,
        color: Colors.grey.shade200,
        child: Icon(Icons.image, size: 80, color: Colors.grey.shade400),
      );
    }
  }
}

/// Avatar image wrapped in a card with rounded corners and shadow.
/// Used in result pages and talking avatar pages.
class AvatarImageCard extends StatelessWidget {
  final PhotoResponse response;
  final BoxFit fit;
  final double maxHeight;

  const AvatarImageCard({
    super.key,
    required this.response,
    this.fit = BoxFit.contain,
    this.maxHeight = 420,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha((0.12 * 255).toInt()),
              blurRadius: 24,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: AvatarImageWidget(response: response, fit: fit),
        ),
      ),
    );
  }
}
