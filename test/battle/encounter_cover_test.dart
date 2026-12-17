import 'package:avatarx/battle/encounter_cover.dart';
import 'package:avatarx/battle/battle_ladder.dart';
import 'package:avatarx/battle/battle_hud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('loading cover offers a usable exit even before Unity is ready', (
    tester,
  ) async {
    var returned = false;
    await tester.pumpWidget(
      MaterialApp(
        home: EncounterCover(
          theme: ArenaTheme.cursedForest,
          title: 'KARŞILAŞMA',
          subtitle: 'Arena yüklemesi uzadı.',
          onBack: () => returned = true,
        ),
      ),
    );
    await tester.tap(find.text('HARİTAYA DÖN'));
    expect(returned, isTrue);
    expect(tester.takeException(), isNull);
  });
  testWidgets('victory XP settles at the awarded amount', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OutcomeCard(
          victory: true,
          rewardXp: 72,
          onRematch: () {},
          onLeave: () {},
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('+72 XP'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
