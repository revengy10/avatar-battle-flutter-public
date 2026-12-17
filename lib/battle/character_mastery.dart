const List<int> _masteryThresholds = [
  0,
  150,
  350,
  650,
  1000,
  1450,
  2000,
  2700,
  3500,
  4500,
];

enum MasteryTier { bronze, steel, arcane, gold, mythic }

class CharacterMastery {
  const CharacterMastery({required this.fighter, required this.xp});

  final String fighter;
  final int xp;

  int get level {
    for (var i = _masteryThresholds.length - 1; i >= 0; i--) {
      if (xp >= _masteryThresholds[i]) return i + 1;
    }
    return 1;
  }

  int get levelStartXp => _masteryThresholds[level - 1];

  int get nextLevelXp => level >= _masteryThresholds.length
      ? _masteryThresholds.last
      : _masteryThresholds[level];

  double get progress {
    if (level >= _masteryThresholds.length) return 1;
    return ((xp - levelStartXp) / (nextLevelXp - levelStartXp)).clamp(0, 1);
  }

  String get title => switch (level) {
    >= 10 => 'EFSANE',
    >= 8 => 'USTA',
    >= 5 => 'EMEKTAR',
    >= 3 => 'MEYDAN OKUYAN',
    _ => 'ÇIRAK',
  };

  MasteryTier get tier => switch (level) {
    >= 10 => MasteryTier.mythic,
    >= 8 => MasteryTier.gold,
    >= 5 => MasteryTier.arcane,
    >= 3 => MasteryTier.steel,
    _ => MasteryTier.bronze,
  };
}

int masteryXpAward({required bool firstClear, required int stars}) {
  final safeStars = stars.clamp(1, 3);
  return firstClear ? 75 + safeStars * 25 : 10 + safeStars * 5;
}
