import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:avatarx/battle/battle_ladder.dart';
import 'package:avatarx/battle/campaign_progress.dart';
import 'package:avatarx/battle/endless_progress.dart';
import 'package:avatarx/battle/realtime_battle_engine.dart';
import 'package:avatarx/battle/roster.dart';
import 'package:avatarx/battle/world_navigation.dart';
import 'package:avatarx/battle/world_regions.dart';
import 'package:avatarx/profile/local_world_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('v1 worlds preserve known rivals, identity and progression', () {
    final legacy = {
      'version': 1,
      'seed': 77,
      'xp': 350,
      'frontier': 41,
      'locationId': 12,
      'position': [100.0, 70.0],
      'discovered': [1, 12, 40],
      'stars': {'12': 3},
    };
    final p = EndlessProgress.fromJson(legacy);
    expect(p.position, const Offset(100, 70));
    expect(p.xp, 350);
    for (var id = 1; id <= 41; id++) {
      final old = battleStageFor('', [], id, seed: 77);
      expect(p.stage(id).opponentLevel, old.opponentLevel);
      expect(p.stage(id).opponent, old.opponent);
      expect(p.stage(id).theme, old.theme);
    }
    expect(EndlessProgress.fromJson(p.toJson()).toJson(), p.toJson());
  });

  test('site reward requires victory and objective and is paid once', () {
    final p = EndlessProgress(seed: 12);
    final id = List.generate(50, (i) => i + 2).firstWhere(
      (id) => WorldSite.forEncounter(p.seed, id).kind == WorldSiteKind.shrine,
    );
    final stage = p.stage(id).withObjective(StageObjective.parry);
    final noParry = StageResult(level: id, won: true, healthFraction: 1);
    expect(p.completeSite(noParry, stage), same(p));
    final win = StageResult(
      level: id,
      won: true,
      healthFraction: 1,
      parried: true,
    );
    final cleared = p.completeSite(win, stage);
    expect(cleared.completedSites, contains(id));
    expect(cleared.xp, stage.site!.bonusXp(stage.opponentLevel));
    expect(cleared.completeSite(win, stage), same(cleared));
    expect(cleared.explore(Offset.zero, {1}).completedSites, contains(id));
  });

  test(
    'guardian barrier is passable only after clearing; detour stays open',
    () {
      const seed = 19;
      final id = List.generate(80, (i) => i + 2).firstWhere(
        (id) => WorldSite.forEncounter(seed, id).kind == WorldSiteKind.passage,
      );
      Offset point(int id) => worldEncounterPoint(seed, id);
      final closed = WorldNavigation(seed, point);
      final open = WorldNavigation(seed, point, openedPassages: {id});
      expect(closed.walkable(point(id)), isFalse);
      expect(open.walkable(point(id)), isTrue);
      expect(closed.nearestWalkable(point(id)), isNotNull);
    },
  );

  test(
    'special contacts are sequential, unique and retain the resource lock',
    () {
      final engine =
          RealtimeBattleEngine(
              player: playerFighter('martial_hero'),
              enemy: enemyFighter('medieval_king', name: 'Enemy', level: 20),
              playerStyle: 'martial_hero',
              random: Random(2),
            )
            ..inRange = true
            ..playerEnergy = 10;
      final swing = engine.beginPlayerAttack(special: true)!;
      expect(engine.playerEnergy, 5);
      expect(
        engine.completePlayerAttack(swing, inReach: true, part: 2, parts: 3),
        isNull,
      );
      final first = engine.completePlayerAttack(
        swing,
        inReach: true,
        part: 1,
        parts: 3,
      )!;
      expect(first.damage, greaterThan(0));
      expect(
        engine.completePlayerAttack(swing, inReach: true, part: 1, parts: 3),
        isNull,
      );
      expect(
        engine.completePlayerAttack(swing, inReach: true, part: 2, parts: 3),
        isNotNull,
      );
      expect(
        engine.completePlayerAttack(swing, inReach: true, part: 3, parts: 3),
        isNotNull,
      );
      expect(
        engine.completePlayerAttack(swing, inReach: true, part: 3, parts: 3),
        isNull,
      );
      expect(engine.playerEnergy, 5);
    },
  );

  test(
    'visible site props block walking but their approach stays reachable',
    () {
      const seed = 19;
      Offset point(int id) => worldEncounterPoint(seed, id);
      final navigation = WorldNavigation(seed, point);
      for (final kind in [
        WorldSiteKind.camp,
        WorldSiteKind.shrine,
        WorldSiteKind.passage,
      ]) {
        final id = List.generate(
          80,
          (i) => i + 2,
        ).firstWhere((id) => WorldSite.forEncounter(seed, id).kind == kind);
        final site = WorldSite.forEncounter(seed, id);
        for (final footprint in site.footprints) {
          expect(navigation.walkable(point(id) + footprint.center), isFalse);
        }
        final approach = navigation.nearestWalkable(
          point(id) + const Offset(0, 80),
        );
        expect(approach, isNotNull);
        expect((approach! - point(id)).distance, lessThan(125));
        expect(
          navigation.route(approach + const Offset(0, 48), approach),
          isNotEmpty,
        );
      }
    },
  );

  test('cancelled contacts cannot deal delayed damage', () {
    final engine =
        RealtimeBattleEngine(
            player: playerFighter('knight'),
            enemy: enemyFighter('knight', name: 'Enemy'),
          )
          ..inRange = true
          ..playerEnergy = 5;
    final swing = engine.beginPlayerAttack(special: true)!;
    engine.cancelPlayerSequence();
    expect(engine.completePlayerAttack(swing, inReach: true), isNull);
    expect(engine.enemyHp, engine.enemy.maxHp);
  });

  test(
    'chunked save reuses unchanged chunks and recovers previous manifest',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'avatar-world-save-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = LocalWorldStore(directory: directory);
      final p = EndlessProgress(
        seed: 55,
        xp: 150,
        stars: {1: 3, 600: 2},
        discovered: {1, 600},
      );
      await store.write(p);
      final before =
          jsonDecode(
                await File('${directory.path}/current.json').readAsString(),
              )
              as Map;
      await store.write(p.explore(const Offset(120, 80), {1, 600}));
      final after =
          jsonDecode(
                await File('${directory.path}/current.json').readAsString(),
              )
              as Map;
      expect(after['chunks'], before['chunks']);
      await File('${directory.path}/current.json').writeAsString('interrupted');
      final recovered = await store.read();
      expect(recovered!.xp, 150);
      expect(recovered.stars, p.stars);
      await store.write(recovered.explore(const Offset(4, 8), {1, 600, 601}));
      expect((await store.read())!.discovered, contains(601));
    },
  );
}
