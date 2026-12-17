import 'dart:math';
import 'world_coordinates.dart';
import 'world_regions.dart';

enum BattleStageRank { standard, elite, boss }

enum ArenaTheme { moonTemple, cursedForest, emberValley }

enum StageObjective { parry, combo, special }

const int kStagesPerChapter = 10;
const int kCampaignChapterCount = 3;

const String kFinalBossFighter = 'fire_worm';

class BattleStage {
  const BattleStage({
    required this.level,
    required this.opponent,
    required this.rank,
    required this.theme,
    required this.objective,
    this.enemyLevel,
    this.site,
    this.mapX = .5,
    this.mapOffset = 0,
  });

  final WorldSite? site;
  final int level;
  final String opponent;
  final BattleStageRank rank;
  final ArenaTheme theme;
  final StageObjective objective;
  final int? enemyLevel;
  int get opponentLevel => enemyLevel ?? level;
  final double mapX;
  final double mapOffset;
  bool canChallenge(int playerLevel) => true;
  bool isDangerous(int playerLevel) => opponentLevel > playerLevel + 2;
  int get requiredPlayerLevel => max(1, opponentLevel - 2);

  BattleStage withObjective(StageObjective value) => BattleStage(
    level: level,
    opponent: opponent,
    rank: rank,
    theme: theme,
    objective: value,
    enemyLevel: enemyLevel,
    mapX: mapX,
    mapOffset: mapOffset,
    site: site,
  );

  int get chapter => ((level - 1) ~/ kStagesPerChapter) + 1;
  int get chapterStage => ((level - 1) % kStagesPerChapter) + 1;

  double get strengthMultiplier => switch (rank) {
    BattleStageRank.standard => 1,
    BattleStageRank.elite => chapterStage == 8 ? 1.06 : 1.12,
    BattleStageRank.boss => 1.2,
  };

  String get chapterName => switch (theme) {
    ArenaTheme.moonTemple => 'AY TAPINAĞI',
    ArenaTheme.cursedForest => 'LANETLİ ORMAN',
    ArenaTheme.emberValley => 'KOR VADİSİ',
  };

  String get objectiveLabel => switch (objective) {
    StageObjective.parry => 'Bir saldırıyı savuştur',
    StageObjective.combo => 'Bir kombo tamamla',
    StageObjective.special => 'Özel saldırı kullan',
  };

  String get rankLabel => switch (rank) {
    BattleStageRank.standard => 'RAKİP',
    BattleStageRank.elite => 'ELİT',
    BattleStageRank.boss => 'BOSS',
  };
}

const Map<String, String> battleFighterAssets = {
  'knight': 'assets/onboarding/fighters/knight_attack.png',
  'martial_hero': 'assets/onboarding/fighters/hero_idle.png',
  'fantasy_warrior': 'assets/onboarding/fighters/fantasy_attack.png',
  'medieval_king': 'assets/onboarding/fighters/king_idle.png',
  'evil_wizard': 'assets/onboarding/fighters/wizard_special.png',
  'warrior': 'assets/onboarding/fighters/warrior_idle.png',
  'adventurer': 'assets/onboarding/fighters/adventurer_run.png',
  'bringer_of_death': 'assets/onboarding/fighters/bringer_hit.png',
  'huntress': 'assets/onboarding/fighters/huntress_idle.png',
  'samurai': 'assets/onboarding/fighters/samurai_idle.png',
  'fire_worm': 'assets/onboarding/fighters/fire_worm_idle.png',
};

// Frozen v1 catalog: changing the selected avatar or roster must not reroll
// already-cleared encounters. New generation rules need a new world version.
const _worldOpponents = [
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

int _worldHash(int seed, int encounter, int salt) {
  var value = (seed ^ (encounter * 374761393) ^ salt) & 0x7fffffff;
  value = ((value ^ (value >> 13)) * 1274126177) & 0x7fffffff;
  return (value ^ (value >> 16)) & 0x7fffffff;
}

/// Generate a window, never an unbounded list. Encounter id != enemy level.
List<BattleStage> battleRoadFor(
  String fighter,
  List<String> roster, {
  int seed = 1,
  int start = 1,
  int count = 30,
}) => [
  for (var i = 0; i < max(0, count); i++)
    battleStageFor(fighter, roster, max(1, start) + i, seed: seed),
];

BattleStage battleStageFor(
  String fighter,
  List<String> roster,
  int level, {
  int seed = 1,
  int generationVersion = 1,
}) {
  final id = max(1, level);
  final (cx, cy) = cellForEncounter(id);
  final region = WorldRegion.at(seed, cx, cy);
  final site = WorldSite.forEncounter(seed, id);
  final roll = _worldHash(seed, id, 17);
  final rank = id <= 3
      ? BattleStageRank.standard
      : roll % 13 == 0
      ? BattleStageRank.boss
      : roll % 5 == 0
      ? BattleStageRank.elite
      : BattleStageRank.standard;
  final opponentRoll = _worldHash(seed, id, 23);
  final opponent = rank == BattleStageRank.boss
      ? const [
          'evil_wizard',
          'bringer_of_death',
          kFinalBossFighter,
        ][opponentRoll % 3]
      : _worldOpponents[opponentRoll % _worldOpponents.length];
  return BattleStage(
    level: id,
    opponent: opponent,
    rank: rank,
    site: site,
    theme: generationVersion < 2
        ? ArenaTheme.values[((id - 1) ~/ kStagesPerChapter) %
              ArenaTheme.values.length]
        : switch (region.biome) {
            WorldBiome.forest => ArenaTheme.cursedForest,
            WorldBiome.ruins => ArenaTheme.moonTemple,
            WorldBiome.embers => ArenaTheme.emberValley,
          },
    objective: StageObjective.values[_worldHash(seed, id, 31) % 3],
    // Every six-neighbour cluster has an approachable rival and a threat.
    // Strength is not tied to the order the player chooses to fight them.
    enemyLevel: generationVersion >= 2 && id != 1
        ? region.danger +
              _worldHash(seed, id, 47) % 3 +
              (roll % 11 == 0 ? 6 + roll % 4 : 0)
        : id == 1
        ? 1
        : max(
            1,
            1 +
                (id - 1) ~/ 18 +
                (id % 6 == 0
                    ? 7 + _worldHash(seed, id, 47) % 5
                    : _worldHash(seed, id, 47) % 4),
          ),
    mapX: .20 + (_worldHash(seed, id, 61) % 1000) / 1000 * .60,
    mapOffset: (_worldHash(seed, id, 83) % 25).toDouble() - 12,
  );
}
