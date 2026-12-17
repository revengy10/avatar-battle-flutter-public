import 'dart:io';
import 'dart:ui' as ui;

import 'package:avatarx/battle/battle_road_page.dart';
import 'package:avatarx/battle/exploration_map.dart';
import 'package:avatarx/battle/endless_progress.dart';
import 'package:avatarx/home/home_cubit.dart';
import 'package:avatarx/profile/profile_repository.dart';
import 'package:avatarx/services/review/review_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeProfile extends Fake implements ProfileRepository {
  _FakeProfile(this.level) : stars = {};

  int level;
  Map<int, int> stars;
  int mastery = 0;

  @override
  Future<EndlessProgress> worldProgress() async =>
      EndlessProgress.migrate(seed: 1, legacyLevel: level, legacyStars: stars);

  @override
  Future<void> setWorldProgress(EndlessProgress progress) async {
    level = progress.frontier;
    stars = progress.stars;
  }

  @override
  Future<int> battleLevel() async => level;

  @override
  Future<void> setBattleLevel(int level) async => this.level = level;

  @override
  Future<Map<int, int>> battleStars() async => stars;

  @override
  Future<void> setBattleStars(Map<int, int> stars) async => this.stars = stars;

  @override
  Future<int> masteryXp(String fighter) async => mastery;

  @override
  Future<void> setMasteryXp(String fighter, int xp) async => mastery = xp;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('saved late-game level opens on its current road stage', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final captureKey = GlobalKey();
    const fontPath = String.fromEnvironment('BATTLE_ROAD_FONT');
    if (fontPath.isNotEmpty) {
      await tester.runAsync(() async {
        await (FontLoader(
              'RoadPreview',
            )..addFont(File(fontPath).readAsBytes().then(ByteData.sublistView)))
            .load();
      });
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: fontPath.isEmpty ? null : 'RoadPreview'),
        home: RepaintBoundary(
          key: captureKey,
          child: BattleRoadPage(
            fighter: 'medieval_king',
            roster: HomeCubit.availableStyles,
            avatarBytes: null,
            initialLevel: 10,
            profile: _FakeProfile(10),
            reviewService: ReviewService(const FlutterSecureStorage()),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.pump();
    expect(find.textContaining('OYUNCU SEVİYESİ 4'), findsOneWidget);
    expect(find.byKey(const ValueKey('nearby-rival-battle')), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byKey(const ValueKey('free-roam-control')), findsNothing);
    expect(find.byKey(const ValueKey('battle-stage-10')), findsOneWidget);
    expect(tester.takeException(), isNull);

    const previewPath = String.fromEnvironment('BATTLE_ROAD_PREVIEW_PATH');
    if (previewPath.isNotEmpty) {
      await tester.runAsync(() async {
        final context = tester.element(find.byType(BattleRoadPage));
        for (final image in tester.widgetList<Image>(find.byType(Image))) {
          await precacheImage(image.image, context);
        }
      });
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() async {
        final boundary =
            captureKey.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(previewPath).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
  });

  testWidgets(
    'initial territory does not force a battle or show a start button',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final profile = _FakeProfile(6);
      await tester.pumpWidget(
        MaterialApp(
          home: BattleRoadPage(
            fighter: 'medieval_king',
            roster: HomeCubit.availableStyles,
            avatarBytes: null,
            initialLevel: 6,
            profile: profile,
            reviewService: ReviewService(const FlutterSecureStorage()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('exploration-map')), findsOneWidget);
      await tester.tapAt(
        tester.getCenter(find.byKey(const ValueKey('battle-stage-6'))),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Yüksek risk'), findsNothing);
      expect(find.byKey(const ValueKey('nearby-rival-battle')), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(profile.level, 6);
      final map = tester.widget<ExplorationMap>(find.byType(ExplorationMap));
      map.onTerritoryChanged!(null);
      map.onTerritoryChanged!(6);
      await tester.pump();
      // Entering starts the existing encounter transition without a button.
      final state = tester.state<ExplorationMapState>(
        find.byType(ExplorationMap),
      );
      expect(state.moving, isFalse);
      expect(
        tester.widget<ExplorationMap>(find.byType(ExplorationMap)).active,
        isFalse,
      );
      expect(find.byType(AlertDialog), findsNothing);
      // Dispose during the transition; no native Unity view is needed here.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );
}
