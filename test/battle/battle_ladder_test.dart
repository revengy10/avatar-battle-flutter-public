import 'package:avatarx/battle/battle_ladder.dart';
import 'package:avatarx/battle/roster.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'same world survives avatar changes, reorderings and window boundaries',
    () {
      final a = battleRoadFor(
        'knight',
        ['knight'],
        seed: 123,
        start: 90,
        count: 50,
      );
      final b = battleRoadFor(
        'samurai',
        ['samurai', 'warrior'],
        seed: 123,
        start: 100,
        count: 20,
      );
      for (var i = 0; i < b.length; i++) {
        expect(a[i + 10].opponent, b[i].opponent);
        expect(a[i + 10].opponentLevel, b[i].opponentLevel);
        expect(a[i + 10].mapX, b[i].mapX);
        expect(a[i + 10].rank, b[i].rank);
      }
      expect(battleStageFor('knight', [], 100000).level, 100000);
      expect(battleStageFor('knight', [], -5).level, 1);
    },
  );
  test('seed changes encounters and positions; fire worm is always a boss', () {
    final a = battleRoadFor('knight', [], seed: 1, count: 500);
    final b = battleRoadFor('knight', [], seed: 2, count: 500);
    expect(a.map((s) => s.mapX).toList(), isNot(b.map((s) => s.mapX).toList()));
    expect(a.map((s) => s.mapX).toSet().length, greaterThan(10));
    expect(a.any((s) => s.rank == BattleStageRank.boss), isTrue);
    for (final s in a) {
      expect(s.mapX, inInclusiveRange(.2, .8));
      expect(s.opponentLevel, greaterThanOrEqualTo(1));
      if (s.opponent == 'fire_worm') expect(s.rank, BattleStageRank.boss);
    }
  });
  test('danger warns without locking access and rank affects actual stats', () {
    final stage = battleStageFor('knight', [], 100);
    expect(stage.canChallenge(1), isTrue);
    expect(stage.isDangerous(1), isTrue);
    expect(stage.canChallenge(stage.requiredPlayerLevel), isTrue);
    final normal = enemyFighter('knight', name: 'Rival', level: 50);
    final boss = enemyFighter(
      'knight',
      name: 'Boss',
      level: 50,
      strengthMultiplier: 1.2,
    );
    expect(boss.maxHp, greaterThan(normal.maxHp));
    expect(boss.attack, greaterThan(normal.attack));
  });
  test('nearby encounters mix approachable rivals and dangerous monsters', () {
    final region = battleRoadFor('knight', [], seed: 1, count: 18);
    expect(region.any((s) => s.opponentLevel <= 3), isTrue);
    expect(region.any((s) => s.opponentLevel >= 8), isTrue);
  });
}
