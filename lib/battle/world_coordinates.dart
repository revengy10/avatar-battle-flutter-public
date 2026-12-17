import 'dart:math';

/// Square spiral: every signed world cell has one persistent positive ID.
/// Unlike a fixed-width grid this extends north, south, east and west.
int encounterAt(int x, int y) {
  final r = max(x.abs(), y.abs());
  if (r == 0) return 1;
  final end = (2 * r + 1) * (2 * r + 1);
  if (y == -r) return end - (r - x);
  if (x == -r) return end - 2 * r - (y + r);
  if (y == r) return end - 4 * r - (x + r);
  return end - 6 * r - (r - y);
}

(int, int) cellForEncounter(int id) {
  if (id <= 1) return (0, 0);
  final r = ((sqrt(id) - 1) / 2).ceil();
  final d = (2 * r + 1) * (2 * r + 1) - id;
  if (d < 2 * r) return (r - d, -r);
  if (d < 4 * r) return (-r, -r + d - 2 * r);
  if (d < 6 * r) return (-r + d - 4 * r, r);
  return (r, r - (d - 6 * r));
}
