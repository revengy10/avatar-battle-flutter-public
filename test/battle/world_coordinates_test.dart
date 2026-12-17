import 'package:avatarx/battle/world_coordinates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('signed world cells have stable unique encounter ids', () {
    final ids = <int>{};
    for (var y = -40; y <= 40; y++) {
      for (var x = -40; x <= 40; x++) {
        final id = encounterAt(x, y);
        expect(id, greaterThan(0));
        expect(ids.add(id), isTrue);
        expect(cellForEncounter(id), (x, y));
      }
    }
    expect(cellForEncounter(1), (0, 0));
    for (final id in [10000, 1000000, 100000000]) {
      final (x, y) = cellForEncounter(id);
      expect(encounterAt(x, y), id);
    }
  });
}
