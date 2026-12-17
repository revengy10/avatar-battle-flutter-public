import 'package:avatarx/battle/character_mastery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mastery levels and titles follow stable thresholds', () {
    expect(const CharacterMastery(fighter: 'samurai', xp: 0).level, 1);
    expect(const CharacterMastery(fighter: 'samurai', xp: 150).level, 2);
    expect(
      const CharacterMastery(fighter: 'samurai', xp: 1000).title,
      'EMEKTAR',
    );
    expect(
      const CharacterMastery(fighter: 'samurai', xp: 4500).title,
      'EFSANE',
    );
  });

  test('first clear is worth substantially more than a replay', () {
    expect(masteryXpAward(firstClear: true, stars: 3), 150);
    expect(masteryXpAward(firstClear: false, stars: 3), 25);
  });

  test('mastery progress is clamped at the maximum level', () {
    expect(const CharacterMastery(fighter: 'samurai', xp: 999999).progress, 1);
  });
}
