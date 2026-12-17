import 'package:avatarx/battle/world_navigation.dart';
import 'package:avatarx/battle/world_coordinates.dart';
import 'package:avatarx/battle/endless_progress.dart';
import 'package:avatarx/battle/battle_ladder.dart';
import 'package:avatarx/battle/campaign_progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('neighbor routes are deterministic and avoid blocked terrain', () {
    for (final seed in [1, 77, 310]) {
      final points = <int, Offset>{};
      Offset point(int id) =>
          points.putIfAbsent(id, () => worldEncounterPoint(seed, id));
      final nav = WorldNavigation(seed, point);
      final start = point(encounterAt(0, 0));
      for (final end in [
        point(encounterAt(1, 0)),
        point(encounterAt(0, 1)),
        point(encounterAt(-1, 0)),
      ]) {
        final path = nav.route(start, end);
        expect(path, isNotEmpty);
        expect((path.last - end).distance, lessThan(30));
        expect(path.every(nav.walkable), isTrue);
        expect(nav.route(start, end), path);
      }
      expect(nav.route(start, start + const Offset(2000, 0)), isEmpty);
    }
  });
  test('water is only walkable on a road bridge', () {
    final nav = WorldNavigation(1, (id) => worldEncounterPoint(1, id));
    var water = 0, bridges = 0;
    for (var y = -500.0; y <= 500; y += 16) {
      final p = Offset(worldRiver(y, 0, 1), y);
      if (nav.onRoad(p)) {
        expect(nav.walkable(p), isTrue);
        bridges++;
      } else {
        expect(nav.walkable(p), isFalse);
        water++;
      }
    }
    expect(water, greaterThan(0));
    expect(bridges, greaterThan(0));
  });
  test('direct movement can leave roads but cannot cross riverbanks', () {
    final nav = WorldNavigation(1, (id) => worldEncounterPoint(1, id));
    Offset? openGround;
    for (var y = -250.0; y < 250 && openGround == null; y += 20) {
      for (var x = -250.0; x < 250; x += 20) {
        final p = Offset(x, y);
        if (!nav.onRoad(p) &&
            nav.walkable(p) &&
            nav.walkable(p + const Offset(6, 0)) &&
            nav.walkable(p + const Offset(0, 6))) {
          openGround = p;
          break;
        }
      }
    }
    expect(openGround, isNotNull);
    expect(nav.move(openGround!, const Offset(6, 0)).dx, openGround.dx + 6);
    expect(nav.move(openGround, const Offset(0, 6)).dy, openGround.dy + 6);

    Offset? bank;
    for (var y = -500.0; y <= 500 && bank == null; y += 16) {
      final p = Offset(worldRiver(y, 0, 1) - 55, y);
      if (nav.walkable(p) && !nav.onRoad(p + const Offset(12, 0))) {
        bank = p;
      }
    }
    expect(bank, isNotNull);
    expect(nav.move(bank!, const Offset(12, 0)), bank);
  });
  test(
    'position and discovery survive saves and rewards without altering old XP',
    () {
      final old = EndlessProgress(seed: 7, xp: 350, frontier: 20);
      final walking = old.explore(const Offset(-1200, 460), {1, 7, 19});
      final restored = EndlessProgress.fromJson(walking.toJson());
      expect(restored.position, walking.position);
      expect(restored.discovered, walking.discovered);
      expect(restored.xp, old.xp);
      final won = restored.record(
        const StageResult(level: 1, won: true, healthFraction: 1),
        battleStageFor('knight', [], 1, seed: 7),
      );
      expect(won.position, walking.position);
      expect(won.discovered, walking.discovered);
      expect(won.xp, greaterThan(old.xp));
    },
  );
}
