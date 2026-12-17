import 'package:avatarx/battle/roster.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'player and enemy power grows without chapter resets or a level cap',
    () {
      for (final key in archetypeStats.keys) {
        for (final level in [1, 9, 10, 20, 29, 30, 99, 999]) {
          final player = playerFighter(key, level: level);
          final next = playerFighter(key, level: level + 1);
          final enemy = enemyFighter(key, name: 'Rival', level: level);
          final nextEnemy = enemyFighter(key, name: 'Rival', level: level + 1);
          expect(next.maxHp, greaterThan(player.maxHp));
          expect(next.attack, greaterThan(player.attack));
          expect(nextEnemy.maxHp, greaterThan(enemy.maxHp));
          expect(nextEnemy.attack, greaterThan(enemy.attack));
          expect(nextEnemy.defense, greaterThanOrEqualTo(enemy.defense));
        }
      }
    },
  );
  test(
    'base player stats are unchanged and level one enemy is approachable',
    () {
      final base = archetypeStats['knight']!;
      expect(playerFighter('knight').maxHp, base.maxHp);
      expect(playerFighter('knight').attack, base.attack);
      expect(enemyFighter('knight', name: 'Rival').maxHp, lessThan(base.maxHp));
      expect(playerFighter('knight', level: -4).maxHp, base.maxHp);
    },
  );
  test('defence, speed and aggression are bounded at high levels', () {
    final normal = enemyFighter('knight', name: 'Rival', level: 21);
    final high = enemyFighter('knight', name: 'Rival', level: 10000);
    expect(high.defense, normal.defense);
    expect(high.speed, normal.speed);
    expect(levelAggression(1), 0);
    expect(levelAggression(-1), 0);
    expect(levelAggression(10000), 1);
    expect(levelAggression(11), greaterThan(levelAggression(10)));
  });
}
