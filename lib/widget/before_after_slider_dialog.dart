import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:avatarx/home/home_cubit.dart';
import 'package:avatarx/bloc/bloc_state.dart';

class BeforeAfterSliderDialog extends StatelessWidget {
  final String styleAssetPath;

  const BeforeAfterSliderDialog({super.key, required this.styleAssetPath});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<HomeCubit, HomePageState>(
      builder: (context, state) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(20),
          child: GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: AspectRatio(
              aspectRatio: 1.0,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withAlpha((0.3 * 255).toInt()),
                          blurRadius: 20,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Stack(
                        children: [
                          // Before image (bottom layer)
                          Positioned.fill(
                            child: Image.asset(
                              'assets/homepage/styles/Before.png',
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  Container(
                                    color: Colors.grey.shade200,
                                    child: Icon(
                                      Icons.image,
                                      color: Colors.grey.shade400,
                                      size: 50,
                                    ),
                                  ),
                            ),
                          ),
                          // After image (top layer, clipped by slider position)
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width:
                                constraints.maxWidth *
                                state.sliderPosition.clamp(0.0, 1.0),
                            child: ClipRect(
                              child: OverflowBox(
                                maxWidth: constraints.maxWidth,
                                alignment: Alignment.centerLeft,
                                child: SizedBox(
                                  width: constraints.maxWidth,
                                  height: constraints.maxHeight,
                                  child: Image.asset(
                                    styleAssetPath,
                                    fit: BoxFit.cover,
                                    errorBuilder:
                                        (context, error, stackTrace) =>
                                            Container(
                                              color: Colors.grey.shade300,
                                              child: Icon(
                                                Icons.image,
                                                color: Colors.grey.shade500,
                                                size: 50,
                                              ),
                                            ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Slider line
                          Positioned(
                            left:
                                (constraints.maxWidth * state.sliderPosition) -
                                1.5,
                            top: 0,
                            bottom: 0,
                            child: Container(
                              width: 3,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withAlpha(
                                      (0.3 * 255).toInt(),
                                    ),
                                    blurRadius: 4,
                                    offset: const Offset(0, 0),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // Slider handle
                          Positioned(
                            left: (constraints.maxWidth * state.sliderPosition),
                            top: constraints.maxHeight / 2 - 12,
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: Colors.white.withAlpha(
                                  (0.8 * 255).toInt(),
                                ),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.grey.shade300,
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withAlpha(
                                      (0.1 * 255).toInt(),
                                    ),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Icon(
                                Icons.drag_indicator,
                                size: 12,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ),
                          // Gesture detector for slider interaction
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onPanUpdate: (details) {
                                final dx = details.localPosition.dx;
                                final newPos = (dx / constraints.maxWidth)
                                    .clamp(0.0, 1.0);
                                context.read<HomeCubit>().updateSliderPosition(
                                  newPos,
                                );
                              },
                              onTapDown: (details) {
                                final dx = details.localPosition.dx;
                                final newPos = (dx / constraints.maxWidth)
                                    .clamp(0.0, 1.0);
                                context.read<HomeCubit>().updateSliderPosition(
                                  newPos,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
