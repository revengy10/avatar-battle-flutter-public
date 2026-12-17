import 'dart:math';
import 'dart:ui';
import 'package:collection/collection.dart';
import 'world_coordinates.dart';
import 'battle_ladder.dart';
import 'world_regions.dart';

Offset worldEncounterPoint(int seed, int id) {
  final (x, y) = cellForEncounter(id);
  final stage = battleStageFor('martial_hero', const [], id, seed: seed);
  return Offset(
    x * 440.0 + (stage.mapX - .5) * 140,
    y * 440.0 + stage.mapOffset * 2,
  );
}

/// Runs in a worker isolate, never on the UI animation thread.
List<Offset> findWorldRoute((int, Offset, Offset, int, Set<int>) request) {
  final points = <int, Offset>{};
  return WorldNavigation(
    request.$1,
    (id) => points.putIfAbsent(id, () => worldEncounterPoint(request.$1, id)),
    legacyEncounterLimit: request.$4,
    openedPassages: request.$5,
  ).route(request.$2, request.$3);
}

double worldHash(int x, int y, int seed) {
  var n = (x * 374761393 ^ y * 668265263 ^ seed) & 0x7fffffff;
  n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff;
  return (n ^ (n >> 16)) / 0x7fffffff;
}

double worldNoise(double x, double y, int seed) {
  final ix = x.floor(), iy = y.floor();
  final fx = x - ix, fy = y - iy;
  final u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy);
  final a = worldHash(ix, iy, seed), b = worldHash(ix + 1, iy, seed);
  final c = worldHash(ix, iy + 1, seed), d = worldHash(ix + 1, iy + 1, seed);
  return (a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v;
}

double worldHeight(double x, double y, int seed) =>
    .65 * worldNoise(x / 640, y / 640, seed) +
    .25 * worldNoise(x / 180, y / 180, seed + 3) +
    .10 * worldNoise(x / 48, y / 48, seed + 7);
double worldRiver(double y, int band, int seed) =>
    band * 1900.0 +
    630 +
    sin(y * .0014 + seed % 13) * 250 +
    sin(y * .0038) * 55;

/// Shared by rendering and collision: paths are also bridges across water.
class WorldNavigation {
  WorldNavigation(
    this.seed,
    this.pointFor, {
    this.legacyEncounterLimit = 0,
    this.openedPassages = const {},
  });
  final int legacyEncounterLimit;
  final Set<int> openedPassages;
  final int seed;
  final Offset Function(int) pointFor;
  static const cellSize = 440.0;
  static const step = 16.0;
  static const encounterReach = 125.0;

  double riverDistance(Offset p) =>
      (p.dx - worldRiver(p.dy, ((p.dx - 630) / 1900).round(), seed)).abs();

  Iterable<(Offset, Offset)> roadsNear(Offset p) sync* {
    final x = (p.dx / cellSize).round(), y = (p.dy / cellSize).round();
    for (var cy = y - 1; cy <= y + 1; cy++) {
      for (var cx = x - 1; cx <= x + 1; cx++) {
        final a = pointFor(encounterAt(cx, cy));
        for (final b in connectionsFrom(cx, cy)) {
          yield (a, b);
        }
      }
    }
  }

  (int, int) _parent(int x, int y) {
    if (x == 0) return (x, y - y.sign);
    if (y == 0 || regionHash(seed, x, y, 211) % 2 == 0) return (x - x.sign, y);
    return (x, y - y.sign);
  }

  Iterable<Offset> connectionsFrom(int x, int y) sync* {
    final id = encounterAt(x, y);
    for (final (nx, ny) in [(x + 1, y), (x, y + 1)]) {
      final next = encounterAt(nx, ny);
      if ((id <= legacyEncounterLimit && next <= legacyEncounterLimit) ||
          _parent(x, y) == (nx, ny) ||
          _parent(nx, ny) == (x, y) ||
          regionHash(seed, x + nx, y + ny, 223) % 5 == 0) {
        yield pointFor(next);
      }
    }
    // Cleared guardian sites add a persistent diagonal bridge/shortcut.
    if (openedPassages.contains(id) &&
        WorldSite.forEncounter(seed, id).kind == WorldSiteKind.passage) {
      yield pointFor(encounterAt(x + 1, y + 1));
    }
  }

  static double segmentDistance(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final t =
        (((p - a).dx * ab.dx + (p - a).dy * ab.dy) /
                max(.001, ab.distanceSquared))
            .clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }

  bool onRoad(Offset p, {double radius = 22}) =>
      roadsNear(p).any((r) => segmentDistance(p, r.$1, r.$2) < radius);

  bool inClearing(Offset p) {
    final x = (p.dx / cellSize).round(), y = (p.dy / cellSize).round();
    for (var cy = y - 1; cy <= y + 1; cy++) {
      for (var cx = x - 1; cx <= x + 1; cx++) {
        final c = pointFor(encounterAt(cx, cy));
        if (pow((p.dx - c.dx) / 105, 2) + pow((p.dy - c.dy - 10) / 120, 2) <
            1) {
          return true;
        }
      }
    }
    return false;
  }

  Offset treePoint(int x, int y) => Offset(
    x * 32.0 + worldHash(x, y, seed + 5) * 20,
    y * 32.0 + worldHash(x, y, seed + 9) * 20,
  );

  bool hasTree(int x, int y) {
    final p = treePoint(x, y);
    final h = worldHeight(p.dx, p.dy, seed);
    return worldNoise(p.dx / 160, p.dy / 160, seed + 19) >= .53 &&
        worldHash(x, y, seed + 23) >= .64 &&
        h >= .32 &&
        h <= .60 &&
        riverDistance(p) >= 48 &&
        !inClearing(p - const Offset(0, 28)) &&
        !onRoad(p, radius: 42);
  }

  bool walkable(Offset p) {
    final cx = (p.dx / cellSize).round(), cy = (p.dy / cellSize).round();
    final id = encounterAt(cx, cy);
    final site = WorldSite.forEncounter(seed, id);
    final local = p - pointFor(id);
    if (site.footprints.any((r) => r.inflate(4).contains(local))) return false;
    if (site.kind == WorldSiteKind.passage && !openedPassages.contains(id)) {
      final tilt = site.variant == 0 ? 1.0 : -1.0;
      if (local.dx.abs() < 70 &&
          (local.dy - local.dx * tilt * 22 / 70).abs() < 7) {
        return false;
      }
    }
    if (onRoad(p)) return true;
    if (riverDistance(p) < 48) return false;
    if (inClearing(p)) return true;
    final x = (p.dx / 32).floor(), y = (p.dy / 32).floor();
    for (var cy = y - 1; cy <= y + 1; cy++) {
      for (var cx = x - 1; cx <= x + 1; cx++) {
        if (hasTree(cx, cy) && (treePoint(cx, cy) - p).distance < 20) {
          return false;
        }
      }
    }
    return true;
  }

  /// A direct control step may go anywhere passable, including off the roads.
  /// Sliding one axis at a time lets the fighter travel alongside obstacles.
  Offset move(Offset position, Offset delta) {
    final target = position + delta;
    if (walkable(target) &&
        (delta.dx == 0 ||
            delta.dy == 0 ||
            (walkable(Offset(target.dx, position.dy)) &&
                walkable(Offset(position.dx, target.dy))))) {
      return target;
    }
    var next = position;
    final horizontal = Offset(target.dx, position.dy);
    if (walkable(horizontal)) next = horizontal;
    final vertical = Offset(next.dx, target.dy);
    if (walkable(vertical)) next = vertical;
    return next;
  }

  Offset? nearestWalkable(Offset p) {
    final x = (p.dx / step).round(), y = (p.dy / step).round();
    for (var r = 0; r <= 8; r++) {
      for (var dy = -r; dy <= r; dy++) {
        for (var dx = -r; dx <= r; dx++) {
          if (max(dx.abs(), dy.abs()) != r) continue;
          final q = Offset((x + dx) * step, (y + dy) * step);
          if (walkable(q)) return q;
        }
      }
    }
    return null;
  }

  /// Bounded A*: finite work even if a distant target is unreachable.
  List<Offset> route(Offset start, Offset target) {
    if ((target - start).distance > 1800) return const [];
    final goal = nearestWalkable(target);
    final origin = nearestWalkable(start);
    if (goal == null || origin == null) return const [];
    final open = HeapPriorityQueue<(Offset, double)>(
      (a, b) => a.$2.compareTo(b.$2),
    );
    final costs = <Offset, double>{origin: 0};
    final cameFrom = <Offset, Offset>{};
    final closed = <Offset>{};
    final blocked = <Offset, bool>{};
    bool allowed(Offset p) => blocked.putIfAbsent(p, () => walkable(p));
    open.add((origin, (goal - origin).distance));
    for (var visits = 0; open.isNotEmpty && visits < 7000; visits++) {
      final current = open.removeFirst().$1;
      if (!closed.add(current)) continue;
      if (current == goal) {
        final path = <Offset>[current];
        while (cameFrom.containsKey(path.last)) {
          path.add(cameFrom[path.last]!);
        }
        return path.reversed.skip(1).toList();
      }
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          if (dx == 0 && dy == 0) continue;
          final next = current + Offset(dx * step, dy * step);
          if (!Rect.fromPoints(origin, goal).inflate(600).contains(next)) {
            continue;
          }
          if (closed.contains(next) || !allowed(next)) continue;
          if (dx != 0 &&
              dy != 0 &&
              (!allowed(current + Offset(dx * step, 0)) ||
                  !allowed(current + Offset(0, dy * step)))) {
            continue;
          }
          final cost = costs[current]! + (next - current).distance;
          if (cost >= (costs[next] ?? double.infinity)) continue;
          costs[next] = cost;
          cameFrom[next] = current;
          open.add((next, cost + (goal - next).distance));
        }
      }
    }
    return const [];
  }
}
