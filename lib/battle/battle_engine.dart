import 'dart:math';

import 'fighter.dart';

/// What the shared fight rules are made of.
///
/// This file used to hold a whole turn-based [BattleEngine] as well — the
/// engine the Flame battle ran on. Flame is gone and so is that engine; what
/// stayed is the part both engines shared and the real-time one still needs:
/// the three actions, and the damage curve.
///
/// It keeps its name so the imports that reach for it do not all have to
/// move.

enum BattleAction { attack, defend, special }

/// Defense gives diminishing returns rather than flat subtraction, so a tanky
/// opponent is hard to dent without ever becoming immune.
///
/// Top-level rather than a method on the engine, so the curve stays one
/// thing that any future engine reads instead of copying.
int rollDamage(
  Fighter actor,
  Fighter target, {
  required bool crit,
  required Random rng,
}) {
  final base = actor.attack * 100 / (100 + target.defense);
  final variance = 0.85 + rng.nextDouble() * 0.30;
  return max(1, (base * variance * (crit ? 1.5 : 1.0)).round());
}

/// Chance of a critical hit, from the fighter's speed.
double critChance(Fighter actor) => (actor.speed / 400).clamp(0.05, 0.35);
