import 'package:avatarx/battle/battle_ladder.dart';
import 'package:avatarx/battle/campaign_progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final road = battleRoadFor('knight', const [
    'knight',
    'martial_hero',
    'fantasy_warrior',
    'medieval_king',
    'evil_wizard',
    'warrior',
    'adventurer',
    'bringer_of_death',
  ]);

  test('world keeps arena themes and continues beyond three regions', () {
    expect(road, hasLength(30));
    expect(road[9].theme, ArenaTheme.moonTemple);
    expect(battleStageFor('knight', [], 31).theme, ArenaTheme.moonTemple);
    expect(road[19].theme, ArenaTheme.cursedForest);
    expect(road[29].theme, ArenaTheme.emberValley);
  });

  test('stars require victory, health and the stage skill', () {
    const stage = BattleStage(
      level: 1,
      opponent: 'knight',
      rank: BattleStageRank.standard,
      theme: ArenaTheme.moonTemple,
      objective: StageObjective.parry,
    );
    expect(
      const StageResult(
        level: 1,
        won: false,
        healthFraction: 1,
        parried: true,
      ).starsFor(stage),
      0,
    );
    expect(
      const StageResult(
        level: 1,
        won: true,
        healthFraction: .39,
      ).starsFor(stage),
      1,
    );
    expect(
      const StageResult(
        level: 1,
        won: true,
        healthFraction: .4,
        parried: true,
      ).starsFor(stage),
      3,
    );
  });

  test('replay preserves the best stars and unlocks only the next stage', () {
    const progress = CampaignProgress(highestUnlocked: 4, stars: {3: 3});
    final replay = progress.record(
      const StageResult(level: 3, won: true, healthFraction: 0),
      road[2],
    );
    expect(replay.highestUnlocked, 4);
    expect(replay.starsFor(3), 3);

    final clear = replay.record(
      const StageResult(level: 4, won: true, healthFraction: 1, parried: true),
      road[3],
    );
    expect(clear.highestUnlocked, 5);
  });
}
