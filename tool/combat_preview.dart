import 'package:avatarx/battle/unity_battle_page.dart';
import 'package:avatarx/battle/combat_style.dart';
import 'package:flutter/material.dart';

/// Developer-only visual smoke test. No login, network generation, profile
/// writes or changes to the production route: flutter run -t tool/combat_preview.dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      // Enter from a mounted route, like production. A battle used as the
      // initial route can request landscape before iOS attaches its scene.
      home: Builder(
        builder: (context) => Scaffold(
          backgroundColor: CombatStyle.ink,
          body: Center(
            child: ElevatedButton(
              style: CombatStyle.primaryButton(),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const UnityBattlePage(
                    fighter: 'medieval_king',
                    roster: ['medieval_king', 'martial_hero'],
                  ),
                ),
              ),
              child: const Text('DÖVÜŞÜ ÖNİZLE'),
            ),
          ),
        ),
      ),
    ),
  );
}
