import 'dart:math';

import 'package:avatarx/battle/battle_engine.dart' show BattleAction;
import 'package:avatarx/battle/realtime_battle_engine.dart';
import 'package:avatarx/battle/roster.dart';
import 'package:flutter_test/flutter_test.dart';

/// The chain is pure timing, and timing is the kind of rule that breaks
/// silently: nothing throws when a window opens at the wrong moment, the
/// fight just stops rewarding the thing it was supposed to reward. The engine
/// takes its own clock through [RealtimeBattleEngine.tick], so a test can walk
/// a fight millisecond by millisecond without Flutter, Unity or a timer.
void main() {
  RealtimeBattleEngine engineAt(int seed) => RealtimeBattleEngine(
    player: playerFighter('knight'),
    enemy: enemyFighter('warrior', name: 'Rival'),
    random: Random(seed),
  )..inRange = true;

  /// Advance the fight in the slices a 60fps ticker would deliver.
  void advance(RealtimeBattleEngine engine, int ms) {
    var left = ms;
    while (left > 0) {
      final slice = left < 16 ? left : 16;
      engine.tick(slice);
      left -= slice;
    }
  }

  group('chain window', () {
    test('is shut while the opening swing is still committing', () {
      final engine = engineAt(1)..playerAttack();

      advance(engine, kChainOpensMs - 32);

      expect(engine.chainReady, isFalse);
      expect(
        engine.refusalFor(BattleAction.attack),
        RtRefusal.cooldown,
        reason:
            'a fast double tap must not catch the follow-up — that is the '
            'mashing the stamina bar exists to punish',
      );
    });

    test('opens partway through the swing and the follow-up chains', () {
      final engine = engineAt(2)..playerAttack();

      advance(engine, kChainOpensMs + 16);
      expect(engine.chainReady, isTrue);

      final follow = engine.playerAttack();
      expect(follow, isNotNull);
      expect(follow!.chained, isTrue);
    });

    test('shuts again once the window has passed', () {
      final engine = engineAt(3)..playerAttack();

      advance(engine, kChainClosesMs + 32);

      expect(engine.chainReady, isFalse);
      expect(engine.refusalFor(BattleAction.attack), RtRefusal.cooldown);
    });

    test('second contact offers a third link; finisher closes the chain', () {
      final engine = engineAt(4)..playerAttack();
      advance(engine, kChainOpensMs + 16);
      engine.playerAttack();

      advance(engine, kChainOpensMs + 16);
      expect(engine.chainReady, isTrue);
      final finisher = engine.beginPlayerAttack();
      expect(finisher!.comboStep, 3);
      engine.completePlayerAttack(finisher, inReach: true);
      advance(engine, kChainOpensMs + 16);
      expect(engine.chainReady, isFalse);
    });

    test('costs a longer opening than an ordinary swing', () {
      final opener = engineAt(5)..playerAttack();
      advance(opener, kAttackRecoveryMs + 16);
      expect(opener.isRecovering, isFalse);

      final chain = engineAt(5)..playerAttack();
      advance(chain, kChainOpensMs + 16);
      chain.playerAttack();
      advance(chain, kChainOpensMs + 16);
      chain.playerAttack();
      advance(chain, kAttackRecoveryMs + 16);

      expect(
        chain.isRecovering,
        isTrue,
        reason:
            'finishing the chain has to leave the player open for longer, '
            'or chaining is strictly better than not and mashing returns',
      );
    });

    test('a special neither chains nor opens a window', () {
      final engine = engineAt(6);
      engine.playerEnergy = kRtSpecialCost;

      final hit = engine.playerAttack(special: true);
      expect(hit, isNotNull);
      expect(hit!.chained, isFalse);

      advance(engine, kChainOpensMs + 16);
      expect(engine.chainReady, isFalse);
    });

    test('being hit breaks the chain', () {
      final engine = engineAt(7)..playerAttack();

      // Far enough for the enemy to be out of the stagger the opening blow
      // put it in — it has to be able to swing for this to test anything —
      // and still inside the window.
      advance(engine, kHitStunMs + 32);
      expect(engine.chainReady, isTrue);

      expect(engine.enemyAttack(), isNotNull);

      expect(
        engine.chainReady,
        isFalse,
        reason: 'a combo you can finish while reeling is not a commitment',
      );
    });
  });

  group('the enemy chains too', () {
    test('its follow-up is marked and hits for the chain bonus', () {
      final plain = engineAt(11);
      final first = plain.enemyAttack();
      expect(first, isNotNull);
      expect(first!.chained, isFalse);

      // Same seed, same roll: the only difference is the chain flag, so the
      // damage gap is the bonus and nothing else.
      final chained = engineAt(11);
      final follow = chained.enemyAttack(chained: true);
      expect(follow, isNotNull);
      expect(follow!.chained, isTrue);
      expect(follow.damage, greaterThan(first.damage));
    });

    test('a follow-up is never a special, however much energy is banked', () {
      final engine = engineAt(12);
      engine.enemyEnergy = kRtSpecialCost * 3;

      final follow = engine.enemyAttack(chained: true);

      expect(follow, isNotNull);
      expect(
        follow!.special,
        isFalse,
        reason:
            'the second half of a combo the player has already committed '
            'to blocking must not punch through the guard for 1.8x',
      );
      // Not "unchanged": an ordinary swing EARNS a point of energy, which is
      // the rule that pays for the enemy's next special. What matters here is
      // only that the follow-up did not spend one.
      expect(
        engine.enemyEnergy,
        greaterThanOrEqualTo(kRtSpecialCost * 3),
        reason: 'the banked special was not spent on the follow-up',
      );
    });

    test('a held guard still soaks it', () {
      final engine = engineAt(13);
      expect(engine.raiseGuard(), isTrue);
      // Past the parry window, so this is an ordinary block.
      advance(engine, kParryWindowMs + 32);

      final follow = engine.enemyAttack(chained: true);

      expect(follow, isNotNull);
      expect(follow!.blocked, isTrue);
    });
  });

  group('enemy special guard', () {
    test('guard reduces a special but cannot parry it', () {
      final engine = engineAt(21);
      engine.enemyEnergy = kRtSpecialCost;
      expect(engine.raiseGuard(), isTrue);
      final staminaBefore = engine.stamina;

      engine.prepEnemySwing();
      final hit = engine.enemyAttack();

      expect(hit, isNotNull);
      expect(hit!.special, isTrue);
      expect(hit.blocked, isTrue);
      expect(hit.parried, isFalse);
      expect(engine.stamina, lessThan(staminaBefore - kBlockStaminaCost));
    });
  });
}
