import 'dart:io';
import 'dart:ui' as ui;

import 'package:avatarx/battle/battle_hud.dart';
import 'package:avatarx/l10n/app_localizations.dart';
import 'package:avatarx/onboarding/onboarding_page.dart';
import 'package:avatarx/onboarding/onboarding_slide_data.dart';
import 'package:avatarx/onboarding/widgets/training_arena.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);
  final previewKey = GlobalKey();

  Widget practice(TutorialFigure figure, {VoidCallback? onCompleted}) =>
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: previewKey,
            child: SizedBox(
              width: 360,
              child: TrainingArena(figure: figure, onCompleted: onCompleted),
            ),
          ),
        ),
      );

  testWidgets('practice reacts to joystick movement and jump', (tester) async {
    var completed = false;
    await tester.pumpWidget(
      practice(TutorialFigure.move, onCompleted: () => completed = true),
    );
    expect(find.text('Move right'), findsOneWidget);
    expect(find.text('Move left'), findsOneWidget);
    expect(find.text('Swipe up to jump'), findsOneWidget);
    final start = tester.getCenter(find.byType(HiddenJoystick));
    expect(find.text('Move right'), findsOneWidget);
    expect(find.text('Move left'), findsOneWidget);
    expect(find.text('Swipe up to jump'), findsOneWidget);
    final finger = await tester.startGesture(start);
    await finger.moveBy(const Offset(30, 0));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('YOU ARE MOVING'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('movement-step-right')),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsOneWidget,
    );
    await finger.moveBy(const Offset(-60, 0));
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('movement-step-left')),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsOneWidget,
    );
    await finger.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(find.text('WELL DONE!'), findsOneWidget);
    expect(find.byKey(const ValueKey('training-success')), findsOneWidget);
    expect(find.byKey(const ValueKey('training-success')), findsOneWidget);
    await finger.up();
    await tester.pump(const Duration(milliseconds: 850));
    expect(completed, isTrue);
    expect(tester.takeException(), isNull);
    const previewPath = String.fromEnvironment('TRAINING_PREVIEW');
    if (previewPath.isNotEmpty) {
      await tester.runAsync(() async {
        final context = tester.element(find.byType(TrainingArena));
        for (final asset in [
          'nomad_idle',
          'nomad_jump',
          'adventurer_run',
          'king_idle',
        ]) {
          await precacheImage(
            AssetImage('assets/onboarding/fighters/$asset.png'),
            context,
          );
        }
        await precacheImage(
          const AssetImage('assets/arena/temple-night.png'),
          context,
        );
      });
      await tester.pump(const Duration(milliseconds: 50));
      final boundary =
          previewKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(previewPath).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
  });

  testWidgets('guard lesson rewards holding and releases correctly', (
    tester,
  ) async {
    var completed = false;
    await tester.pumpWidget(
      practice(TutorialFigure.guard, onCompleted: () => completed = true),
    );
    await tester.pump();
    for (var i = 0; i < 46; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('RED — GUARD!'), findsOneWidget);
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('training-guard'))),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('WELL DONE!'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 850));
    expect(completed, isTrue);
    await finger.up();
  });

  testWidgets('special lesson advances after a successful special', (
    tester,
  ) async {
    var completed = false;
    await tester.pumpWidget(
      practice(TutorialFigure.special, onCompleted: () => completed = true),
    );
    await tester.tap(find.byKey(const ValueKey('training-special')));
    await tester.pump();
    expect(find.text('WELL DONE!'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 850));
    expect(completed, isTrue);
  });

  testWidgets('attack lesson requires closing the distance and landing a hit', (
    tester,
  ) async {
    var completed = false;
    await tester.pumpWidget(
      practice(TutorialFigure.attack, onCompleted: () => completed = true),
    );
    final arenaBottom = tester
        .getBottomLeft(find.byKey(const ValueKey('training-arena')))
        .dy;
    for (final key in const [
      'range-step-miss',
      'range-step-enter',
      'range-step-hit',
    ]) {
      expect(
        tester.getTopLeft(find.byKey(ValueKey(key))).dy,
        greaterThan(arenaBottom),
      );
    }
    await tester.tap(find.byKey(const ValueKey('training-attack')));
    await tester.pump();
    expect(find.text('MISS — OUT OF RANGE. Now move closer.'), findsOneWidget);
    for (var i = 0; i < 11; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final stick = tester.getCenter(find.byType(HiddenJoystick));
    final finger = await tester.startGesture(stick);
    await finger.moveBy(const Offset(35, 0));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await finger.up();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const ValueKey('training-attack')));
    await tester.pump();
    expect(find.text('HIT!'), findsOneWidget);
    expect(find.text('WELL DONE!'), findsNothing);
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('WELL DONE!'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 850));
    expect(completed, isTrue);
  });

  testWidgets('levels lesson advances only after the rival is defeated', (
    tester,
  ) async {
    var completed = false;
    await tester.pumpWidget(
      practice(TutorialFigure.levels, onCompleted: () => completed = true),
    );
    expect(find.text('OBJECTIVE: Defeat your rival'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('training-special')));
    for (var i = 0; i < 11; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(completed, isFalse);
    await tester.tap(find.byKey(const ValueKey('training-special')));
    await tester.pump();
    expect(find.text('WELL DONE!'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 850));
    expect(completed, isTrue);
  });

  testWidgets('replayed onboarding returns to caller without profile setup', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const OnboardingPage(replay: true),
                ),
              ),
              child: const Text('Road'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Road'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ElevatedButton), findsNothing);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Road'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
