import 'dart:math';

import 'package:avatarx/battle/battle_engine.dart' show BattleAction;
import 'package:avatarx/battle/realtime_battle_engine.dart';
import 'package:avatarx/battle/roster.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  RealtimeBattleEngine engineFor(String style, {int seed = 1}) {
    return RealtimeBattleEngine(
        player: playerFighter('knight'),
        enemy: enemyFighter('warrior', name: 'Rival'),
        playerStyle: style,
        random: Random(seed),
      )
      ..playerEnergy = kRtSpecialCost
      ..inRange = true;
  }

  test('every playable style maps to a distinct named ability', () {
    const styles = [
      'knight',
      'martial_hero',
      'fantasy_warrior',
      'medieval_king',
      'evil_wizard',
      'warrior',
      'adventurer',
      'bringer_of_death',
      'huntress',
      'samurai',
    ];

    expect(styles.map(abilityForStyle).toSet(), hasLength(styles.length));
    expect(
      styles.map((style) => abilityForStyle(style).label).toSet(),
      hasLength(styles.length),
    );
  });

  test('only a successful defense charges the next committed special', () {
    for (final style in [
      'knight',
      'martial_hero',
      'fantasy_warrior',
      'medieval_king',
      'evil_wizard',
      'warrior',
      'adventurer',
      'bringer_of_death',
      'huntress',
      'samurai',
    ]) {
      final engine = engineFor(style);
      expect(engine.raiseGuard(), isTrue);
      expect(engine.guardCharge, isFalse);
      engine.tick(240);
      expect(engine.enemyAttack()!.blocked, isTrue);
      expect(engine.guardCharge, isTrue);
      engine.releaseGuard();
      final swing = engine.beginPlayerAttack(special: true)!;
      expect(swing.empowered, isTrue);
      expect(engine.guardCharge, isFalse);
      final hit = engine.completePlayerAttack(swing, inReach: true);
      expect(hit, isNotNull, reason: style);
      expect(engine.completePlayerAttack(swing, inReach: true), isNull);
    }
  });

  test(
    'a parried blow primes the arcane energy steal once on actual contact',
    () {
      final engine = engineFor('evil_wizard')..enemyEnergy = 2;
      engine.raiseGuard();
      expect(engine.enemyAttack()!.parried, isTrue);
      final swing = engine.beginPlayerAttack(special: true)!;
      final energy = engine.playerEnergy;
      engine.completePlayerAttack(swing, inReach: false);
      expect(engine.enemyEnergy, 1);
      expect(engine.playerEnergy, energy + 1);
      engine.completePlayerAttack(swing, inReach: false);
      expect(engine.enemyEnergy, 1);
    },
  );

  test('ranged and movement abilities can start outside melee range', () {
    for (final style in [
      'fantasy_warrior',
      'evil_wizard',
      'adventurer',
      'huntress',
    ]) {
      final engine = engineFor(style)..inRange = false;
      expect(engine.refusalFor(BattleAction.special), isNull, reason: style);
      expect(engine.playerAttack(special: true), isNotNull, reason: style);
    }

    final knight = engineFor('knight')..inRange = false;
    expect(knight.refusalFor(BattleAction.special), RtRefusal.outOfRange);
  });

  test('soul harvest restores health from special damage', () {
    final engine = engineFor('bringer_of_death')..playerHp = 40;

    final hit = engine.playerAttack(special: true);

    expect(hit, isNotNull);
    expect(engine.playerHp, greaterThan(40));
  });

  test('iai strike is always critical', () {
    final hit = engineFor('samurai', seed: 99).playerAttack(special: true);

    expect(hit, isNotNull);
    expect(hit!.crit, isTrue);
  });

  test('royal cleave is heavier than shield bash with identical stats', () {
    final bash = engineFor('knight', seed: 7).playerAttack(special: true);
    final cleave = engineFor(
      'medieval_king',
      seed: 7,
    ).playerAttack(special: true);

    expect(bash, isNotNull);
    expect(cleave, isNotNull);
    expect(cleave!.damage, greaterThan(bash!.damage));
  });

  test('an unacknowledged special cannot leak into the next attack', () {
    final engine = engineFor('samurai');
    final special = engine.beginPlayerAttack(special: true);

    expect(special, isNotNull);
    expect(engine.refusalFor(BattleAction.attack), RtRefusal.recovering);

    engine.cancelPendingSpecial();
    engine.tick(kAttackCooldownMs);

    expect(engine.beginPlayerAttack(), isNotNull);
  });
}
