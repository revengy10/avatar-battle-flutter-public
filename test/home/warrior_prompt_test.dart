import 'package:avatarx/home/home_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('combat presence preserves readable identity and a grounded stance', () {
    for (final style in HomeCubit.availableStyles) {
      final prompt = HomeCubit.warriorPromptFor(style);
      for (final cue in [
        'face shape',
        'iris colour',
        'hair colour',
        'boots planted',
        'Two arms, two anatomically clear hands',
      ]) {
        expect(prompt, contains(cue), reason: style);
      }
      expect(prompt, contains('face'), reason: style);
      expect(prompt, contains('#00FF00'), reason: style);
    }
  });
  test('playable roster includes new fighters but excludes boss', () {
    expect(HomeCubit.availableStyles, containsAll(['huntress', 'samurai']));
    expect(HomeCubit.availableStyles, isNot(contains('fire_worm')));
  });

  test('martial hero uses the shorter face-readable prompt', () {
    final martial = HomeCubit.warriorPromptFor('martial_hero');
    final knight = HomeCubit.warriorPromptFor('knight');

    expect(martial.length, lessThan(knight.length));
    expect(martial, contains('plum hat hanging behind the shoulders'));
    expect(martial, contains('fully enclosed in a black scabbard'));
    expect(martial, isNot(contains('natural highlight')));
    expect(martial, isNot(contains('dark outline')));
    expect(martial, isNot(contains('contour pixels')));
  });

  test('wandering blade prompt keeps its costume structured and covered', () {
    final prompt = HomeCubit.warriorPromptFor('fantasy_warrior');

    expect(
      prompt,
      contains('sleeves joined continuously from shoulder to wrist'),
    );
    expect(prompt, contains('lighter blue shoulder panels'));
    expect(prompt, contains('cape hanging entirely behind'));
  });

  test('problematic equipment prompts use unambiguous silhouettes', () {
    final warlock = HomeCubit.warriorPromptFor('evil_wizard');
    final shieldmaiden = HomeCubit.warriorPromptFor('warrior');

    expect(warlock, contains('hovering directly above the open right palm'));
    expect(warlock, isNot(contains('wooden staff')));
    expect(shieldmaiden, contains('round steel shield strapped flat'));
    expect(shieldmaiden, isNot(contains('straight sword')));
  });

  test('reaper face and samurai boots stay clearly separated', () {
    final reaper = HomeCubit.warriorPromptFor('bringer_of_death');
    final samurai = HomeCubit.warriorPromptFor('samurai');

    expect(reaper, contains('entire head and face in open view'));
    expect(reaper, contains('clearly separated from the dark cloth'));
    expect(reaper, contains('one full-size scythe'));
    expect(reaper, contains('fingers wrapped around'));
    expect(reaper, contains('visible metal joint'));
    expect(
      samurai,
      contains('hakama trousers ending cleanly above the ankles'),
    );
    expect(samurai, contains('two matching solid charcoal'));
  });

  test('new fighter prompts describe their matching equipment', () {
    final huntress = HomeCubit.warriorPromptFor('huntress');
    expect(huntress, contains('one short hunting spear held upright'));
    expect(huntress, contains('one unbroken straight silhouette'));
    expect(huntress, isNot(contains('secured diagonally across her back')));
    expect(HomeCubit.warriorPromptFor('samurai'), contains('fully enclosed'));
  });

  test('blade prompts keep weapons enclosed in their scabbards', () {
    for (final style in [
      'knight',
      'fantasy_warrior',
      'medieval_king',
      'martial_hero',
      'samurai',
    ]) {
      expect(
        HomeCubit.warriorPromptFor(style),
        contains('fully enclosed'),
        reason: style,
      );
    }
  });

  test('every generated fighter uses a compact single-piece weapon shape', () {
    const expectedShapes = {
      'knight': 'fully enclosed in a plain leather scabbard',
      'martial_hero': 'fully enclosed in a black scabbard',
      'fantasy_warrior': 'fully enclosed in its scabbard',
      'medieval_king': 'fully enclosed in a gold-mounted scabbard',
      'evil_wizard': 'violet magical flame with a red core',
      'warrior': 'round steel shield strapped flat',
      'adventurer': 'secured inside a scabbard across the back',
      'bringer_of_death': 'visible metal joint',
      'huntress': 'one unbroken straight silhouette',
      'samurai': 'with one visible hilt',
    };

    for (final entry in expectedShapes.entries) {
      expect(
        HomeCubit.warriorPromptFor(entry.key),
        contains(entry.value),
        reason: entry.key,
      );
    }
  });
}
