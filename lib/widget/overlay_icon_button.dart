import 'package:flutter/material.dart';

/// Semi-transparent overlay icon button used on image/video cards
/// for download, share, etc.
class OverlayIconButton extends StatelessWidget {
  final IconData icon;
  final bool isLoading;
  final VoidCallback onPressed;

  const OverlayIconButton({
    super.key,
    required this.icon,
    required this.isLoading,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: isLoading ? null : onPressed,
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: Colors.white.withAlpha((0.85 * 255).toInt()),
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha((0.08 * 255).toInt()),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Center(
          child: isLoading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(icon, size: 22, color: Colors.black87),
        ),
      ),
    );
  }
}
