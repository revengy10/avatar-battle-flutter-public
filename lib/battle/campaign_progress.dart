import 'dart:math';

import 'battle_ladder.dart';

/// What the player achieved during one completed fight.
class StageResult {
  const StageResult({
    required this.level,
    required this.won,
    required this.healthFraction,
    this.parried = false,
    this.chained = false,
    this.usedSpecial = false,
  });

  final int level;
  final bool won;
  final double healthFraction;
  final bool parried;
  final bool chained;
  final bool usedSpecial;

  int starsFor(BattleStage stage) {
    if (!won) return 0;
    var stars = 1;
    if (healthFraction >= .4) stars++;
    final skillComplete = switch (stage.objective) {
      StageObjective.parry => parried,
      StageObjective.combo => chained,
      StageObjective.special => usedSpecial,
    };
    if (skillComplete) stars++;
    return stars;
  }
}

class CampaignProgress {
  const CampaignProgress({
    required this.highestUnlocked,
    this.stars = const {},
  });

  final int highestUnlocked;
  final Map<int, int> stars;

  int starsFor(int level) => stars[level] ?? 0;

  int get totalStars => stars.values.fold(0, (sum, value) => sum + value);

  CampaignProgress record(StageResult result, BattleStage stage) {
    if (!result.won) return this;
    final earned = result.starsFor(stage);
    final updated = Map<int, int>.of(stars);
    updated[result.level] = max(updated[result.level] ?? 0, earned);
    return CampaignProgress(
      highestUnlocked: max(highestUnlocked, result.level + 1),
      stars: updated,
    );
  }
}
