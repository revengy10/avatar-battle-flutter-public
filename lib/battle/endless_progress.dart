import 'dart:math';
import 'dart:ui';

import 'battle_ladder.dart';
import 'campaign_progress.dart';
import 'world_regions.dart';

/// One atomic save, independent of the old campaign keys for safe rollback.
class EndlessProgress {
  EndlessProgress({
    required this.seed,
    this.xp = 0,
    this.frontier = 1,
    int? locationId,
    Map<int, int> stars = const {},
    this.position,
    this.legacyEncounterLimit = 0,
    Set<int> completedSites = const {},
    Map<String, String> masteryChoices = const {},
    Set<int> discovered = const {},
  }) : locationId = locationId ?? frontier,
       completedSites = Set.unmodifiable(completedSites),
       masteryChoices = Map.unmodifiable(masteryChoices),
       discovered = Set.unmodifiable(discovered),
       stars = Map.unmodifiable(stars);

  final int legacyEncounterLimit;
  final Set<int> completedSites;
  final Map<String, String> masteryChoices;
  final int seed;

  BattleStage stage(int id) => battleStageFor(
    '',
    const [],
    id,
    seed: seed,
    generationVersion: id <= legacyEncounterLimit ? 1 : 2,
  );

  EndlessProgress chooseMastery(String fighter, String choice) =>
      _copy(choices: {...masteryChoices, fighter: choice});

  EndlessProgress _copy({
    int? experience,
    Set<int>? sites,
    Map<String, String>? choices,
  }) => EndlessProgress(
    seed: seed,
    xp: experience ?? xp,
    frontier: frontier,
    locationId: locationId,
    stars: stars,
    position: position,
    discovered: discovered,
    legacyEncounterLimit: legacyEncounterLimit,
    completedSites: sites ?? completedSites,
    masteryChoices: choices ?? masteryChoices,
  );

  EndlessProgress completeSite(StageResult result, BattleStage stage) {
    final site = stage.site ?? WorldSite.forEncounter(seed, stage.level);
    if (!result.won ||
        result.level != stage.level ||
        !site.hasQuest ||
        completedSites.contains(site.id)) {
      return this;
    }
    final objectiveMet = switch (stage.objective) {
      StageObjective.parry => result.parried,
      StageObjective.combo => result.chained,
      StageObjective.special => result.usedSpecial,
    };
    if (site.kind == WorldSiteKind.shrine && !objectiveMet) return this;
    return _copy(
      experience: xp + site.bonusXp(stage.opponentLevel),
      sites: {...completedSites, site.id},
    );
  }

  final int xp;
  final int frontier;
  final int locationId;
  final Map<int, int> stars;
  final Offset? position;
  final Set<int> discovered;

  EndlessProgress explore(Offset position, Set<int> discovered) =>
      EndlessProgress(
        seed: seed,
        xp: xp,
        frontier: frontier,
        locationId: locationId,
        stars: stars,
        position: position,
        discovered: {...this.discovered, ...discovered},
        legacyEncounterLimit: legacyEncounterLimit,
        completedSites: completedSites,
        masteryChoices: masteryChoices,
      );

  static int xpForLevel(int level) {
    final n = max(0, level - 1);
    return 100 * n + 10 * n * (n - 1);
  }

  int get playerLevel => ((sqrt(8100 + 40.0 * xp) - 90) / 20).floor() + 1;
  int get levelXp => xp - xpForLevel(playerLevel);
  int get requiredXp => xpForLevel(playerLevel + 1) - xpForLevel(playerLevel);
  double get xpFraction => (levelXp / requiredXp).clamp(0, 1);

  int rewardFor(BattleStage stage) {
    final ratio = pow(stage.opponentLevel / playerLevel, .7).clamp(.25, 1.8);
    final rank = switch (stage.rank) {
      BattleStageRank.boss => 1.6,
      BattleStageRank.elite => 1.25,
      _ => 1.0,
    };
    final repeat = stars.containsKey(stage.level) ? .2 : 1.0;
    return max(
      1,
      (min((30 + 10 * stage.opponentLevel) * ratio * rank, requiredXp * 1.8) *
              repeat)
          .round(),
    );
  }

  EndlessProgress record(StageResult result, BattleStage stage) {
    if (!result.won ||
        result.level != stage.level ||
        !stage.canChallenge(playerLevel)) {
      return this;
    }
    return EndlessProgress(
      seed: seed,
      xp: xp + rewardFor(stage),
      frontier: max(frontier, stage.level + 1),
      locationId: stage.level,
      position: position,
      discovered: discovered,
      legacyEncounterLimit: legacyEncounterLimit,
      completedSites: completedSites,
      masteryChoices: masteryChoices,
      stars: {
        ...stars,
        stage.level: max(stars[stage.level] ?? 0, result.starsFor(stage)),
      },
    );
  }

  factory EndlessProgress.migrate({
    required int seed,
    required int legacyLevel,
    required Map<int, int> legacyStars,
  }) => EndlessProgress(
    seed: seed,
    frontier: max(1, legacyLevel),
    xp: xpForLevel(max(1, 1 + (legacyLevel - 1) ~/ 3)),
    stars: legacyStars,
    legacyEncounterLimit: legacyLevel > 1
        ? pow(2 * ((sqrt(legacyLevel) - 1) / 2).ceil() + 3, 2).toInt()
        : 0,
  );

  Map<String, dynamic> toJson() => {
    'version': 2,
    'legacyEncounterLimit': legacyEncounterLimit,
    'completedSites': completedSites.toList()..sort(),
    'masteryChoices': masteryChoices,
    'seed': seed,
    'xp': xp,
    'frontier': frontier,
    'locationId': locationId,
    if (position != null) 'position': [position!.dx, position!.dy],
    'discovered': discovered.toList()..sort(),
    'stars': {for (final e in stars.entries) e.key.toString(): e.value},
  };

  factory EndlessProgress.fromJson(Map<String, dynamic> json) {
    if ((json['version'] != 1 && json['version'] != 2) ||
        json['seed'] is! int ||
        json['xp'] is! int ||
        json['frontier'] is! int ||
        (json['xp'] as int) < 0 ||
        (json['frontier'] as int) < 1 ||
        (json.containsKey('locationId') &&
            (json['locationId'] is! int || (json['locationId'] as int) < 1)) ||
        json['stars'] is! Map) {
      throw const FormatException('Invalid world save');
    }
    final stars = <int, int>{};
    for (final e in (json['stars'] as Map).entries) {
      final id = int.tryParse(e.key.toString());
      if (id == null ||
          id < 1 ||
          e.value is! int ||
          e.value < 0 ||
          e.value > 3) {
        throw const FormatException('Invalid world stars');
      }
      stars[id] = e.value as int;
    }
    final coordinates = json['position'];
    Offset? position;
    if (coordinates is List &&
        coordinates.length == 2 &&
        coordinates.every((v) => v is num && v.isFinite)) {
      position = Offset(
        (coordinates[0] as num).toDouble(),
        (coordinates[1] as num).toDouble(),
      );
    }
    final discovered = json['discovered'];
    final siteIds = json['completedSites'];
    final choices = json['masteryChoices'];
    if (json['version'] == 2 &&
        (json['legacyEncounterLimit'] is! int ||
            (json['legacyEncounterLimit'] as int) < 0 ||
            siteIds is! List ||
            siteIds.any((id) => id is! int || id < 1) ||
            choices is! Map ||
            choices.values.any((v) => v != 'sustain' && v != 'tempo'))) {
      throw const FormatException('Invalid world expansion state');
    }
    // Freeze the entire outer visited ring, including its neighbours.
    final known = [
      json['frontier'] as int,
      ...stars.keys,
      if (discovered is List) ...discovered.whereType<int>(),
    ];
    final radius = ((sqrt(known.reduce(max)) - 1) / 2).ceil() + 1;

    return EndlessProgress(
      legacyEncounterLimit: json['version'] == 1
          ? pow(2 * radius + 1, 2).toInt()
          : json['legacyEncounterLimit'] as int,
      completedSites: siteIds is List ? siteIds.cast<int>().toSet() : {},
      masteryChoices: choices is Map ? Map<String, String>.from(choices) : {},
      seed: json['seed'] as int,
      xp: json['xp'] as int,
      frontier: json['frontier'] as int,
      locationId: json['locationId'] as int?,
      stars: stars,
      position: position,
      discovered: discovered is List
          ? discovered.whereType<int>().where((id) => id > 0).toSet()
          : {},
    );
  }
}
