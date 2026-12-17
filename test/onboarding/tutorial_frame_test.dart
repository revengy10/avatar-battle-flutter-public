import 'package:avatarx/onboarding/onboarding_slide_data.dart';
import 'package:avatarx/onboarding/widgets/tutorial_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final figure in TutorialFigure.values) {
    testWidgets('$figure renders its fighter sprites', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(width: 640, child: TutorialFrame(figure: figure)),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(Image), findsNWidgets(3)); // Two fighters + arena.
      expect(
        find.image(const AssetImage('assets/arena/temple-night.png')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
