import 'dart:math';
import 'dart:ui';

import 'world_coordinates.dart';

enum WorldBiome { forest, ruins, embers }

enum WorldSiteKind { wilderness, camp, shrine, passage }

/// Stable rules. Never change v2 output in place: add a new generator version.
int regionHash(int seed, int x, int y, int salt) {
  var n = (seed ^ x * 374761393 ^ y * 668265263 ^ salt) & 0x7fffffff;
  n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff;
  return (n ^ (n >> 16)) & 0x7fffffff;
}

class WorldRegion {
  const WorldRegion(this.biome, this.danger);
  final WorldBiome biome;
  final int danger;

  String get name => switch (biome) {
    WorldBiome.forest => 'FISILDAYAN KORU',
    WorldBiome.ruins => 'UNUTULMUŞ HARABELER',
    WorldBiome.embers => 'KÜL TOPRAKLARI',
  };

  static WorldRegion at(int seed, int x, int y) {
    final rx = (x / 4).floor(), ry = (y / 4).floor();
    final biome = WorldBiome.values[regionHash(seed, rx, ry, 107) % 3];
    // Linear distance growth; IDs are identity, never a difficulty budget.
    return WorldRegion(biome, 1 + (sqrt(x * x + y * y) / 2).floor());
  }
}

class WorldSite {
  const WorldSite(this.id, this.kind, this.variant);
  final int id;
  final WorldSiteKind kind;
  final int variant;
  static const campLayouts = [
    [Offset(-76, -40), Offset(72, -26), Offset(-65, 65)],
    [Offset(-76, 24), Offset(66, -45), Offset(73, 60)],
  ];
  static const shrineLayouts = [
    [Offset(-72, -55), Offset(72, -55), Offset(-72, 65), Offset(72, 65)],
    [Offset(-80, -10), Offset(80, -10), Offset(-55, 70), Offset(55, 70)],
  ];

  Iterable<Rect> get footprints sync* {
    if (kind == WorldSiteKind.camp) {
      for (final p in campLayouts[variant]) {
        yield Rect.fromLTWH(p.dx - 25, p.dy - 4, 50, 18);
      }
    } else if (kind == WorldSiteKind.shrine) {
      for (final p in shrineLayouts[variant]) {
        yield Rect.fromLTWH(p.dx - 14, p.dy - 8, 28, 18);
      }
      yield const Rect.fromLTWH(-23, 70, 46, 26);
    } else if (kind == WorldSiteKind.passage) {
      final tilt = variant == 0 ? 1 : -1;
      for (final side in [-1, 1]) {
        yield Rect.fromLTWH(side * 80 - 14.0, side * tilt * 22 - 10.0, 28, 20);
      }
    }
  }

  static WorldSite forEncounter(int seed, int id) {
    final (x, y) = cellForEncounter(id);
    // A repeating role skeleton guarantees variety; props and rivals vary.
    final role = ((x % 3) + (y % 3) * 3 + seed % 3) % 9;
    final kind = id == 1
        ? WorldSiteKind.wilderness
        : switch (role) {
            1 => WorldSiteKind.camp,
            4 => WorldSiteKind.shrine,
            7 => WorldSiteKind.passage,
            _ => WorldSiteKind.wilderness,
          };
    return WorldSite(id, kind, regionHash(seed, x, y, 113) % 2);
  }

  bool get hasQuest => kind != WorldSiteKind.wilderness;
  String get title => switch (kind) {
    WorldSiteKind.wilderness => 'SERBEST KARŞILAŞMA',
    WorldSiteKind.camp => 'HAYDUT KAMPI',
    WorldSiteKind.shrine => 'KADİM TAPINAK',
    WorldSiteKind.passage => 'MUHAFIZLI GEÇİT',
  };
  String get objective => switch (kind) {
    WorldSiteKind.wilderness => 'Rakibine meydan oku',
    WorldSiteKind.camp => 'Lideri yen, kampı temizle',
    WorldSiteKind.shrine => 'Seçtiğin mücadeleyi tamamlayarak kazan',
    WorldSiteKind.passage => 'Muhafızı yen, kısayolu aç',
  };
  String get completedLabel => switch (kind) {
    WorldSiteKind.wilderness => 'Yenildi',
    WorldSiteKind.camp => 'Kamp temizlendi',
    WorldSiteKind.shrine => 'Tapınak tamamlandı',
    WorldSiteKind.passage => 'Geçit açıldı',
  };
  int bonusXp(int enemyLevel) => hasQuest ? 20 + min(200, enemyLevel * 5) : 0;
}
