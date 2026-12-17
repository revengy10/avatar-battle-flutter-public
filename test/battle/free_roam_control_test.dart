import 'package:avatarx/battle/battle_ladder.dart';
import 'package:avatarx/battle/battle_hud.dart';
import 'package:avatarx/battle/exploration_map.dart';
import 'package:avatarx/battle/world_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('battle movement belongs to one finger and stops on release', (
    tester,
  ) async {
    final directions = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HiddenJoystick(onDirection: directions.add, onJump: () {}),
        ),
      ),
    );
    final first = await tester.startGesture(const Offset(100, 100), pointer: 1);
    await first.moveBy(const Offset(60, 0));
    expect(directions.last, greaterThan(0));
    final second = await tester.startGesture(
      const Offset(180, 120),
      pointer: 2,
    );
    await second.moveBy(const Offset(-60, 0));
    expect(directions.last, greaterThan(0));
    await first.up();
    expect(directions.last, 0);
    await second.moveBy(const Offset(60, 0));
    expect(directions.last, 0);
    await second.up();
    expect(tester.takeException(), isNull);
  });

  testWidgets('free navigation on both axes needs no joystick', (tester) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var checkpoint = Offset.zero;
    var movementUpdates = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExplorationMap(
            seed: 1,
            focusId: 1,
            focusToken: 0,
            fighter: 'knight',
            stageFor: (id) => battleStageFor('knight', const [], id, seed: 1),
            nodeBuilder: (_) => const SizedBox.shrink(),
            onCheckpoint: (position, _) => checkpoint = position,
            onMovementChanged: () => movementUpdates++,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('free-roam-control')), findsNothing);
    final map = tester.state<ExplorationMapState>(find.byType(ExplorationMap));
    map.stop();
    final start = checkpoint;

    final center = tester.getCenter(
      find.byKey(const ValueKey('exploration-map')),
    );
    final touch = await tester.startGesture(center + const Offset(100, 0));
    expect(map.moving, isTrue);
    final afterPress = movementUpdates;
    for (var i = 0; i < 30; i++) {
      await touch.moveBy(const Offset(0, .2));
    }
    expect(movementUpdates - afterPress, 0);

    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 35));
    }
    await touch.up();
    expect(map.moving, isFalse);
    expect(checkpoint.dx, greaterThan(start.dx + 30));
    final stopped = checkpoint;
    await tester.pump(const Duration(seconds: 1));
    map.stop();
    expect(checkpoint, stopped);
    final vertical = await tester.startGesture(center + const Offset(0, -100));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 35));
    }
    await vertical.up();
    expect(checkpoint.dy, lessThan(stopped.dy - 30));
    final beforePinch = checkpoint;
    final first = await tester.startGesture(
      center + const Offset(-50, 0),
      pointer: 3,
    );
    final second = await tester.startGesture(
      center + const Offset(50, 0),
      pointer: 4,
    );
    await first.moveBy(const Offset(-30, 0));
    await second.moveBy(const Offset(30, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(map.moving, isFalse);
    await first.up();
    await second.up();
    expect(checkpoint, beforePinch);
    final cancelled = await tester.startGesture(center + const Offset(100, 0));
    expect(map.moving, isTrue);
    await cancelled.cancel();
    expect(map.moving, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('territory updates never stop travel and clear on exit', (
    tester,
  ) async {
    final point = worldEncounterPoint(1, 1);
    final neighbor = worldEncounterPoint(1, 2);
    final direction = (neighbor - point) / (neighbor - point).distance;
    final entered = <int?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExplorationMap(
            seed: 1,
            focusId: 1,
            focusToken: 0,
            fighter: 'knight',
            initialPosition: point + direction * 180,
            stageFor: (id) => battleStageFor('knight', const [], id, seed: 1),
            nodeBuilder: (_) => const SizedBox.shrink(),
            onCheckpoint: (_, _) {},
            onMovementChanged: () {},
            onTerritoryChanged: entered.add,
          ),
        ),
      ),
    );
    final map = tester.state<ExplorationMapState>(find.byType(ExplorationMap));
    Future<void> walk(Offset target) async {
      await tester.runAsync(() => map.walkTo(target));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 35));
      }
    }

    await tester.runAsync(() => map.walkTo(point));
    for (var i = 0; i < 18; i++) {
      await tester.pump(const Duration(milliseconds: 35));
    }
    expect(entered, [null, 1]);
    expect(map.moving, isTrue);
    expect(map.isNear(1), isTrue);
    await walk(point);
    expect(entered, [null, 1]);
    await walk(point + direction * 180);
    expect(entered, [null, 1, null]);
    await walk(point);
    expect(entered, [null, 1, null, 1]);
    expect(tester.takeException(), isNull);
  });
}
