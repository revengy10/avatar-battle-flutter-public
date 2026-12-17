import 'dart:io';
import 'dart:ui' as ui;

import 'package:avatarx/battle/battle_hud.dart';
import 'package:avatarx/battle/combat_style.dart';
import 'package:avatarx/onboarding/onboarding_slide_data.dart';
import 'package:avatarx/onboarding/widgets/tutorial_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('level caption remains one line in the battle badge', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 56,
            child: LevelBadge(level: 10, maxLevel: 10),
          ),
        ),
      ),
    );
    expect(tester.widget<Text>(find.text('SEVİYE')).maxLines, 1);
    expect(tester.getSize(find.text('SEVİYE')).height, lessThan(12));
    expect(tester.takeException(), isNull);
  });

  testWidgets('atmosphere passes taps through and guard releases on cancel', (
    tester,
  ) async {
    var pressed = 0;
    var released = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Center(
              child: ActionButton(
                icon: Icons.shield,
                ready: 1,
                enabled: true,
                onPressed: () => pressed++,
                onReleased: () => released++,
              ),
            ),
            const Positioned.fill(child: CombatAtmosphere(overlay: true)),
          ],
        ),
      ),
    );
    final pointer = await tester.startGesture(
      tester.getCenter(find.byType(ActionButton)),
    );
    expect(pressed, 1);
    await pointer.cancel();
    expect(released, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long fighter names fit narrow health bars', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 210,
            child: HealthBar(
              name: 'THE LEGENDARY BRINGER OF DEATH',
              hp: 70,
              maxHp: 100,
              energy: 2,
              energyMax: 3,
              color: BattleColors.enemy,
              mirrored: true,
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('fight intro presents round before fight', (tester) async {
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: FightIntro(
          roundText: 'ROUND 2',
          subtitle: 'BOSS',
          onDone: () => completed = true,
        ),
      ),
    );
    expect(find.text('ROUND 2'), findsOneWidget);
    expect(find.text('BOSS'), findsOneWidget);
    expect(find.text('FIGHT'), findsNWidgets(2));
    // easeOutBack is above 1.0 here. The scale may overshoot, Opacity may not.
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 1250));
    await tester.pump(const Duration(milliseconds: 400));
    expect(completed, isTrue);
  });

  test('miss callout uses Turkish ASCII spelling', () {
    expect(CombatStyle.missCallout, 'ISKA');
  });

  testWidgets('flawless win uses perfect victory feedback', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OutcomeCard(
          victory: true,
          perfect: true,
          onRematch: () {},
          onLeave: () {},
        ),
      ),
    );
    expect(find.text('PERFECT VICTORY'), findsOneWidget);
  });

  testWidgets('painted tutorial loads with normalized fighters', (
    tester,
  ) async {
    const fontPath = String.fromEnvironment('AVATARBATTLE_PREVIEW_FONT');
    if (fontPath.isNotEmpty) {
      await tester.runAsync(() async {
        final loader = FontLoader('PreviewRoboto')
          ..addFont(File(fontPath).readAsBytes().then(ByteData.sublistView));
        await loader.load();
      });
    }
    final captureKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'PreviewRoboto'),
        home: Center(
          child: RepaintBoundary(
            key: captureKey,
            child: const SizedBox(
              width: 640,
              child: TutorialFrame(figure: TutorialFigure.guard),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      final context = tester.element(find.byType(TutorialFrame));
      for (final widget in tester.widgetList<Image>(find.byType(Image))) {
        await precacheImage(widget.image, context);
      }
    });
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(Image), findsNWidgets(3));
    expect(tester.takeException(), isNull);
    const preview = String.fromEnvironment('AVATARBATTLE_PREVIEW_PATH');
    if (preview.isNotEmpty) {
      await tester.runAsync(() async {
        final boundary =
            captureKey.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(preview).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
}
