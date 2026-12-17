import 'package:avatarx/battle/battle_ladder.dart';
import 'package:avatarx/battle/campaign_progress.dart';
import 'package:avatarx/battle/endless_progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('XP boundaries and save roundtrip preserve world identity', () {
    for (final level in [1, 2, 10, 100, 1000]) {
      final progress = EndlessProgress(
        seed: 77,
        xp: EndlessProgress.xpForLevel(level),
        frontier: 310,
        stars: {3: 3},
      );
      expect(progress.playerLevel, level);
      expect(progress.levelXp, 0);
      expect(
        EndlessProgress.fromJson(progress.toJson()).toJson(),
        progress.toJson(),
      );
      if (level > 1) {
        expect(
          EndlessProgress(seed: 1, xp: progress.xp - 1).playerLevel,
          level - 1,
        );
      }
    }
  });
  test('wins award XP; replay keeps best stars but awards less', () {
    final progress = EndlessProgress(seed: 1);
    final stage = battleStageFor('knight', [], 1);
    const win = StageResult(
      level: 1,
      won: true,
      healthFraction: 1,
      parried: true,
      chained: true,
      usedSpecial: true,
    );
    final next = progress.record(win, stage);
    expect(next.frontier, 2);
    expect(next.locationId, 1);
    expect(next.xp, progress.rewardFor(stage));
    expect(next.stars[1], 3);
    final replay = next.record(
      const StageResult(level: 1, won: true, healthFraction: .1),
      stage,
    );
    expect(replay.xp - next.xp, lessThan(next.xp));
    expect(replay.stars[1], 3);
    expect(replay.frontier, 2);
  });
  test('losses and mismatched ids never award XP; dangerous victories do', () {
    final p = EndlessProgress(seed: 1);
    final stage = battleStageFor('knight', [], 1);
    expect(
      p.record(
        const StageResult(level: 1, won: false, healthFraction: 0),
        stage,
      ),
      same(p),
    );
    expect(
      p.record(
        const StageResult(level: 2, won: true, healthFraction: 1),
        stage,
      ),
      same(p),
    );
    expect(
      p
          .record(
            const StageResult(level: 999, won: true, healthFraction: 1),
            battleStageFor('knight', [], 999),
          )
          .xp,
      greaterThan(p.xp),
    );
  });
  test('legacy position and stars migrate without losing progress', () {
    final p = EndlessProgress.migrate(
      seed: 17,
      legacyLevel: 30,
      legacyStars: {1: 3, 29: 2},
    );
    expect(p.frontier, 30);
    expect(p.playerLevel, 10);
    expect(p.stars, {1: 3, 29: 2});
    expect(p.seed, 17);
  });
  test('invalid saves are not silently replaced', () {
    expect(
      () => EndlessProgress.fromJson({'version': 2}),
      throwsFormatException,
    );
    expect(
      () => EndlessProgress.fromJson({
        ...EndlessProgress(seed: 1).toJson(),
        'xp': -1,
      }),
      throwsFormatException,
    );
  });
  test('older saves keep their position and XP', () {
    final saved = EndlessProgress(seed: 42, xp: 350, frontier: 18).toJson()
      ..remove('locationId');
    final restored = EndlessProgress.fromJson(saved);
    expect(restored.locationId, 18);
    expect(restored.xp, 350);
  });
  test('victory location follows exploration, not highest encounter id', () {
    final p = EndlessProgress(seed: 1, frontier: 500, locationId: 400);
    final next = p.record(
      const StageResult(level: 3, won: true, healthFraction: 1),
      battleStageFor('knight', [], 3),
    );
    expect(next.locationId, 3);
    expect(next.frontier, 500);
  });
}
