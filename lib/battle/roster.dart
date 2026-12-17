import 'dart:math';

import 'fighter.dart';

/// How far a fighter can hit from, in Unity world units, when its own sheet
/// says nothing better.
///
/// This was the single number every fighter used, which is why the roster
/// read as nine skins: a reaper's scythe and a nomad's short sword both
/// connected at exactly the same gap.
const double kDefaultReach = 2.6;

class FighterStats {
  final int maxHp;
  final int attack;
  final int defense;
  final int speed;

  /// Weapon reach in Unity world units. Bodies are about 1.4 units wide and
  /// cannot close nearer than 1.5, so the useful spread is roughly 2.2 to 3.2:
  /// below that a fighter cannot reach past the body gap, above it the two
  /// never look like they are touching.
  ///
  /// Reach is not free. A long weapon lets its owner open the exchange from
  /// outside the other's range, so it is given to the fighters that pay for it
  /// elsewhere — the warlock is the most fragile thing in the roster, and the
  /// reaper is slow.
  final double reach;

  const FighterStats({
    required this.maxHp,
    required this.attack,
    required this.defense,
    required this.speed,
    this.reach = kDefaultReach,
  });
}

/// Stats for the player's avatar, keyed by the warrior archetype it was
/// generated as. Keys must stay in sync with HomeCubit.availableStyles.
///
/// Profiles are shaped, not ranked: a ninja is fragile and fast, a barbarian
/// hits hard and dies slowly, but no archetype is strictly better than another.
const Map<String, FighterStats> archetypeStats = {
  // The eight fighters the app ships, then the legacy archetypes, which are
  // kept only so an old saved style key still finds numbers.
  //
  // Reach is part of the budget, not a free extra. Once every fighter got its
  // own weapon length the two with the longest — the warlock and the reaper —
  // still carried the two highest attack values, and they were simply better
  // than everyone else: they opened every exchange from outside the other
  // fighter's range and hit hardest when they connected. Nothing else in the
  // roster could answer that.
  //
  // So attack now runs against reach. A fighter who has to walk into the
  // other's swing to land one is paid for the walk, and a fighter who can
  // start the exchange from outside it pays for the privilege:
  //
  //   adventurer  2.4 reach, 38 attack   — shortest weapon, hardest hitter
  //   martial     2.5 reach, 36 attack
  //   warrior     2.5 reach, 34 attack
  //   knight      2.6 reach, 30 attack   — the baseline everything is set from
  //   king        2.7 reach, 29 attack
  //   fantasy     2.8 reach, 30 attack
  //   warlock     2.9 reach, 32 attack   — buys it back with 96 HP and 15 def
  //   reaper      3.0 reach, 29 attack
  //
  // The spread was pulled in from 2.3–3.2 to 2.4–3.0 at the same time. Bodies
  // cannot close nearer than 1.5, so reach 2.3 could only strike through a
  // 0.8-unit band while 3.2 struck through 1.7 — more than double, which is
  // far too much of the fight to decide before anyone presses anything.
  'knight': FighterStats(
    maxHp: 130,
    attack: 30,
    defense: 30,
    speed: 22,
    reach: 2.6,
  ),
  'martial_hero': FighterStats(
    maxHp: 112,
    attack: 36,
    defense: 20,
    speed: 36,
    reach: 2.5,
  ),
  'fantasy_warrior': FighterStats(
    maxHp: 116,
    attack: 30,
    defense: 23,
    speed: 30,
    reach: 2.8,
  ),
  'medieval_king': FighterStats(
    maxHp: 142,
    attack: 29,
    defense: 31,
    speed: 18,
    reach: 2.7,
  ),
  'evil_wizard': FighterStats(
    maxHp: 96,
    attack: 32,
    defense: 15,
    speed: 28,
    reach: 2.9,
  ),
  'warrior': FighterStats(
    maxHp: 124,
    attack: 34,
    defense: 27,
    speed: 26,
    reach: 2.5,
  ),
  'adventurer': FighterStats(
    maxHp: 108,
    attack: 38,
    defense: 18,
    speed: 40,
    reach: 2.4,
  ),
  'bringer_of_death': FighterStats(
    maxHp: 118,
    attack: 29,
    defense: 21,
    speed: 22,
    reach: 3.0,
  ),
  'huntress': FighterStats(
    maxHp: 106,
    attack: 31,
    defense: 18,
    speed: 38,
    reach: 3.0,
  ),
  'samurai': FighterStats(
    maxHp: 114,
    attack: 35,
    defense: 22,
    speed: 34,
    reach: 2.8,
  ),
  'fire_worm': FighterStats(
    maxHp: 160,
    attack: 35,
    defense: 28,
    speed: 16,
    reach: 3.2,
  ),
  // Retired from the picker: it was the silver knight in a red tabard.
  'knight_red': FighterStats(
    maxHp: 126,
    attack: 30,
    defense: 27,
    speed: 25,
    reach: 2.6,
  ),
  'viking': FighterStats(maxHp: 135, attack: 34, defense: 22, speed: 20),
  'spartan': FighterStats(maxHp: 125, attack: 30, defense: 32, speed: 20),
  'barbarian': FighterStats(maxHp: 140, attack: 38, defense: 16, speed: 18),
  'ninja': FighterStats(maxHp: 100, attack: 32, defense: 14, speed: 42),
  'gladiator': FighterStats(maxHp: 120, attack: 33, defense: 25, speed: 26),
  'ranger': FighterStats(maxHp: 105, attack: 30, defense: 18, speed: 38),
  'battlemage': FighterStats(maxHp: 110, attack: 40, defense: 18, speed: 24),
  'cyber': FighterStats(maxHp: 115, attack: 34, defense: 24, speed: 30),
  'pirate': FighterStats(maxHp: 118, attack: 31, defense: 21, speed: 30),
  'crusader': FighterStats(maxHp: 132, attack: 29, defense: 29, speed: 21),
};

const FighterStats _fallbackStats = FighterStats(
  maxHp: 120,
  attack: 32,
  defense: 22,
  speed: 26,
);

/// Reach for a fighter key, falling back to the neutral profile.
///
/// Unity needs this before the fight starts and has no view of the roster, so
/// the page reads it here and sends it across. Keeping the number on this side
/// is what stops the two halves from disagreeing about how far a weapon goes.
double reachFor(String archetype) =>
    (archetypeStats[archetype] ?? _fallbackStats).reach;

/// Builds the player's fighter from the archetype their avatar was generated
/// as. Unknown archetypes fall back to a neutral profile rather than throwing —
/// a new style shipping ahead of its stats must not break the battle.
Fighter playerFighter(String archetype, {String name = 'You', int level = 1}) {
  final stats = archetypeStats[archetype] ?? _fallbackStats;
  return Fighter(
    id: 'player',
    name: name,
    maxHp: _scaled(stats.maxHp, _powerScale(level)),
    attack: _scaled(stats.attack, _powerScale(level)),
    defense: _scaled(stats.defense, _guardScale(level)),
    speed: stats.speed,
  );
}

const int kMinLevel = 1;

/// Health and damage grow together; bounded defence avoids endless fights.
double _powerScale(int level) => 1 + .12 * (max(1, level) - 1);
double _guardScale(int level) => 1 + .02 * min(20, max(1, level) - 1);
int _scaled(int base, double factor) => max(1, (base * factor).round());

Fighter enemyFighter(
  String archetype, {
  required String name,
  int level = kMinLevel,
  double strengthMultiplier = 1,
  double enduranceMultiplier = 1,
}) {
  final stats = archetypeStats[archetype] ?? _fallbackStats;
  final growth = _powerScale(level);
  return Fighter(
    id: 'enemy',
    name: name,
    maxHp: _scaled(
      stats.maxHp,
      .95 * growth * strengthMultiplier * enduranceMultiplier,
    ),
    attack: _scaled(stats.attack, .82 * growth * strengthMultiplier),
    defense: _scaled(
      stats.defense,
      .90 * _guardScale(level) * strengthMultiplier,
    ),
    speed: _scaled(stats.speed, .9 + .15 * levelAggression(level)),
  );
}

/// Unity's AI input stays in 0..1; it no longer resets each chapter.
double levelAggression(int level) => ((max(1, level) - 1) / 20).clamp(0.0, 1.0);
