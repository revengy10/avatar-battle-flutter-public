import 'dart:typed_data';
import 'dart:async';

import 'package:flutter/material.dart';

import '../home/home_cubit.dart';
import '../onboarding/onboarding_page.dart';
import '../profile/profile_repository.dart';
import '../services/review/review_service.dart';
import 'battle_ladder.dart';
import 'campaign_progress.dart';
import 'character_mastery.dart';
import 'combat_style.dart';
import 'endless_progress.dart';
import 'roster.dart';
import 'unity_battle_page.dart';
import 'exploration_map.dart';
import 'world_coordinates.dart';
import 'world_regions.dart';
import 'battle_preferences.dart';
import 'expedition_settings.dart';

class BattleRoadPage extends StatefulWidget {
  const BattleRoadPage({
    super.key,
    required this.fighter,
    required this.roster,
    required this.avatarBytes,
    required this.initialLevel,
    required this.profile,
    required this.reviewService,
  });
  final String fighter;
  final List<String> roster;
  final Uint8List? avatarBytes;
  // Retained for route compatibility; persisted world progress is authoritative.
  final int initialLevel;
  final ProfileRepository profile;
  final ReviewService reviewService;
  @override
  State<BattleRoadPage> createState() => _BattleRoadPageState();
}

class _BattleRoadPageState extends State<BattleRoadPage> {
  final _mapKey = GlobalKey<ExplorationMapState>();
  int _mapFocus = 0;
  int? _lastDefeated;
  int? _nearbyRival;
  bool _territoryInitialized = false;
  EndlessProgress? _progress;
  EndlessProgress? _pending;
  int _selected = 1, _masteryXp = 0;
  bool _opening = false, _saving = false, _recorded = false;
  bool _confirming = false;
  bool _leaving = false;
  Completer<void>? _saveCompleted;
  String? _error;
  String? _rewardMessage;

  BattleStage _stage(int id) => _progress!.stage(id);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await BattlePreferences.instance.load();
      final progress = await widget.profile.worldProgress();
      final mastery = await widget.profile.masteryXp(widget.fighter);
      if (!mounted) return;
      setState(() {
        _progress = progress;
        _masteryXp = mastery;
        _error = null;
      });
      _focusFrontier();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'İlerleme yüklenemedi. Kaydın değiştirilmedi.');
      }
    }
  }

  void _focusFrontier() {
    setState(() {
      _selected = _progress!.locationId;
      _mapFocus++;
    });
  }

  Future<void> _savePending() async {
    if (_pending == null || _saving) return;
    final completed = _saveCompleted = Completer<void>();
    setState(() => _saving = true);
    try {
      while (_pending != null) {
        final pending = _pending!;
        await widget.profile.setWorldProgress(pending);
        if (!mounted) return;
        setState(() {
          if (identical(_pending, pending)) {
            _progress = pending;
            _pending = null;
          }
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'İlerleme kaydedilemedi. Tekrar kaydet; XP yeniden eklenmez.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
      completed.complete();
    }
  }

  void _checkpoint(Offset position, Set<int> discovered) {
    if (!mounted || _progress == null) return;
    setState(() {
      _progress = (_pending ?? _progress!).explore(position, discovered);
      _pending = _progress;
    });
    unawaited(_savePending());
  }

  Future<void> _leaveMap() async {
    if (_leaving || _opening) return;
    setState(() => _leaving = true);
    _mapKey.currentState?.stop();
    await _saveCompleted?.future;
    if (!mounted) return;
    if (_pending == null) {
      Navigator.of(context).pop();
    } else {
      setState(() => _leaving = false);
    }
  }

  Future<void> _recordVictory(StageResult result, BattleStage stage) async {
    if (_recorded || !result.won || result.level != stage.level) return;
    _recorded = true;
    _lastDefeated = stage.level;
    final before = _progress!;
    final after = before.record(result, stage).completeSite(result, stage);
    if (identical(before, after)) return;
    final earned = after.xp - before.xp;
    _pending = after;
    _rewardMessage = '+$earned XP · OYUNCU SEVİYESİ ${after.playerLevel}';
    if (!before.completedSites.contains(stage.level) &&
        after.completedSites.contains(stage.level)) {
      _rewardMessage = '${stage.site!.completedLabel} · $_rewardMessage';
    }
    await _savePending();
    final mastery =
        _masteryXp +
        masteryXpAward(
          firstClear: !before.stars.containsKey(stage.level),
          stars: result.starsFor(stage),
        );
    try {
      await widget.profile.setMasteryXp(widget.fighter, mastery);
      _masteryXp = mastery;
    } catch (_) {
      // World XP is saved separately; an optional mastery write cannot block victory.
    }
  }

  Future<void> _startBattle() async {
    if (_opening || _confirming || _leaving || _progress == null) {
      return;
    }
    final stage = _stage(_selected);
    final map = _mapKey.currentState;
    if (map == null) return;
    if (!map.isNear(_selected)) return;
    setState(() => _confirming = true);
    map.stop();
    await _saveCompleted?.future;
    if (!mounted) return;
    // The checkpoint write is serialized with victory writes.
    if (_pending != null) {
      setState(() => _confirming = false);
      return;
    }
    setState(() {
      _confirming = false;
      _opening = true;
      _recorded = false;
      _lastDefeated = null;
      _rewardMessage = null;
    });
    int? walkNext;
    try {
      await map.enterEncounter(stage.level);
      if (!mounted) return;
      while (mounted) {
        // Capture the encounter before advancing the loop; rewards belong to it.
        final encounter = stage;
        _recorded = false;
        final route = PageRouteBuilder<BattleExitAction>(
          transitionDuration: const Duration(milliseconds: 350),
          reverseTransitionDuration: const Duration(milliseconds: 450),
          transitionsBuilder: (context, animation, secondary, child) =>
              FadeTransition(opacity: animation, child: child),
          pageBuilder: (_, animation, secondary) => UnityBattlePage(
            fighter: widget.fighter,
            roster: widget.roster,
            avatarBytes: widget.avatarBytes,
            level: stage.level,
            stage: stage,
            playerLevel: _progress!.playerLevel,
            rewardXp: _progress!.rewardFor(stage),
            masteryChoice:
                CharacterMastery(
                      fighter: widget.fighter,
                      xp: _masteryXp,
                    ).level >=
                    3
                ? _progress!.masteryChoices[widget.fighter]
                : null,
            masteryLevel: CharacterMastery(
              fighter: widget.fighter,
              xp: _masteryXp,
            ).level,
            onStageCleared: (result) => _recordVictory(result, encounter),
          ),
        );
        final action = await Navigator.of(context).push(route);
        // Dispose the old Unity view before mounting another one.
        await route.completed;
        if (!mounted) return;
        if (action == BattleExitAction.characters) {
          if (_pending != null) {
            await _savePending();
            if (!mounted) return;
            if (_pending != null) break;
          }
          Navigator.of(context).pop();
          return;
        }
        if (action != BattleExitAction.next) break;
        if (_pending != null) {
          await _savePending();
          if (!mounted) return;
          if (_pending != null) break;
        }
        final next = _nextRival(encounter.level);
        if (next == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Yakında seviyene uygun yeni rakip bulunamadı. Haritadan rakip seçebilirsin.',
              ),
            ),
          );
          break;
        }
        _selected = next.level;
        walkNext = next.level;
        break;
      }
      if (!mounted) return;
      if (_pending == null && _recorded) {
        if (walkNext == null) _focusFrontier();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_rewardMessage!)));
        await widget.reviewService.requestAfterFirstVictory();
      }
    } finally {
      if (mounted) {
        await map.leaveEncounter();
        if (mounted) setState(() => _opening = false);
        if (mounted && walkNext != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              unawaited(
                _mapKey.currentState?.walkToEncounter(walkNext!) ??
                    Future<void>.value(),
              );
            }
          });
        }
      }
    }
  }

  void _updateTerritory(int? id) {
    if (!mounted) return;
    final entered = _territoryInitialized && id != null && id != _nearbyRival;
    _territoryInitialized = true;
    setState(() {
      _nearbyRival = id;
      if (id != null) _selected = id;
    });
    // Initial spawn and returning from combat never count as a new entry.
    if (entered && !_opening && !_confirming && !_leaving) {
      unawaited(_startBattle());
    }
  }

  BattleStage? _nextRival(int previous) {
    final progress = _progress!;
    final (cx, cy) = cellForEncounter(previous);
    // Bounded local search; never silently send the player to a dangerous boss.
    for (var radius = 1; radius <= 12; radius++) {
      final candidates = <BattleStage>[];
      for (var dy = -radius; dy <= radius; dy++) {
        for (var dx = -radius; dx <= radius; dx++) {
          if (dx.abs() != radius && dy.abs() != radius) continue;
          final id = encounterAt(cx + dx, cy + dy);
          if (progress.stars.containsKey(id)) continue;
          final rival = _stage(id);
          if (!rival.isDangerous(progress.playerLevel) &&
              rival.opponentLevel >= progress.playerLevel - 2) {
            candidates.add(rival);
          }
        }
      }
      if (candidates.isNotEmpty) {
        candidates.sort((a, b) {
          final difference = (a.opponentLevel - progress.playerLevel)
              .abs()
              .compareTo((b.opponentLevel - progress.playerLevel).abs());
          return difference != 0 ? difference : a.level.compareTo(b.level);
        });
        return candidates.first;
      }
    }
    return null;
  }

  Future<void> _settings() async {
    if (_opening || _leaving) return;
    _mapKey.currentState?.stop();
    await _saveCompleted?.future;
    if (!mounted || _pending != null) return;
    final restored = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ExpeditionSettings(profile: widget.profile),
    );
    if (!mounted) return;
    if (restored == true) {
      setState(() {
        _progress = null;
        _nearbyRival = null;
      });
      await _load();
    } else {
      setState(() {});
    }
  }

  Future<void> _chooseMastery() async {
    if (_progress == null) return;
    final level = CharacterMastery(
      fighter: widget.fighter,
      xp: _masteryXp,
    ).level;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('Ustalık tercihi'),
              subtitle: Text(
                level < 3
                    ? 'Ustalık 3’te açılır. Dövüşerek ustalık kazan.'
                    : 'Birini seç. Haritada ücretsiz değiştirebilirsin.',
              ),
            ),
            ListTile(
              enabled: level >= 3,
              title: const Text('Dayanıklılık'),
              subtitle: const Text(
                'Blokta %15 daha az stamina harca. Reaper için can çalma da güçlenir.',
              ),
              selected: _progress!.masteryChoices[widget.fighter] == 'sustain',
              onTap: level < 3 ? null : () => Navigator.pop(context, 'sustain'),
            ),
            ListTile(
              enabled: level >= 3,
              title: const Text('Tempo'),
              subtitle: const Text(
                'Özel saldırı sonrası %20 daha hızlı toparlan, bekleme süresini %15 azalt.',
              ),
              selected: _progress!.masteryChoices[widget.fighter] == 'tempo',
              onTap: level < 3 ? null : () => Navigator.pop(context, 'tempo'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    _mapKey.currentState?.stop();
    _pending = (_pending ?? _progress!).chooseMastery(widget.fighter, choice);
    await _savePending();
  }

  Future<void> _journal() async {
    if (_progress == null) return;
    final p = _progress!;
    final ids = p.discovered
        .where(
          (id) =>
              WorldSite.forEncounter(p.seed, id).hasQuest &&
              !p.completedSites.contains(id),
        )
        .toList();
    final (cx, cy) = cellForEncounter(p.locationId);
    ids.sort((a, b) {
      final (ax, ay) = cellForEncounter(a);
      final (bx, by) = cellForEncounter(b);
      return ((ax - cx) * (ax - cx) + (ay - cy) * (ay - cy)).compareTo(
        (bx - cx) * (bx - cx) + (by - cy) * (by - cy),
      );
    });
    final selected = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text('Keşif günlüğü'),
              subtitle: Text('${p.completedSites.length} yer tamamlandı'),
            ),
            if (ids.isEmpty)
              const ListTile(
                title: Text('Yeni yerler bulmak için keşfe devam et.'),
              ),
            for (final id in ids.take(5))
              ListTile(
                title: Text(
                  '${_stage(id).site!.title} · SV. ${_stage(id).opponentLevel}',
                ),
                subtitle: Text(
                  '${_stage(id).site!.objective} · +${_stage(id).site!.bonusXp(_stage(id).opponentLevel)} ek XP',
                ),
                trailing: const Icon(Icons.directions_walk),
                onTap: () => Navigator.pop(context, id),
              ),
          ],
        ),
      ),
    );
    if (mounted && selected != null) {
      await _mapKey.currentState?.walkToEncounter(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final player = playerFighter(
      widget.fighter,
      level: progress?.playerLevel ?? 1,
    );
    return PopScope(
      canPop:
          _pending == null &&
          !_saving &&
          !(_mapKey.currentState?.moving ?? false),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leaveMap());
      },
      child: Scaffold(
        backgroundColor: CombatStyle.ink,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset('assets/arena/temple-night.png', fit: BoxFit.cover),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xE608101C),
                    Color(0xC908101C),
                    Color(0xF008101C),
                  ],
                ),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Geri',
                        onPressed: _pending != null || _saving
                            ? null
                            : _leaveMap,
                        icon: const Icon(
                          Icons.arrow_back_ios_new,
                          color: Colors.white,
                        ),
                      ),
                      const Expanded(
                        child: Text(
                          'KEŞİF HARİTASI',
                          style: TextStyle(
                            color: CombatStyle.ivory,
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Keşif günlüğü',
                        onPressed: _journal,
                        icon: const Icon(
                          Icons.menu_book_outlined,
                          color: CombatStyle.gold,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Oyun ayarları',
                        onPressed: _settings,
                        icon: const Icon(Icons.tune, color: CombatStyle.gold),
                      ),
                      IconButton(
                        key: const ValueKey('road-tutorial-info'),
                        tooltip: 'Nasıl oynanır?',
                        icon: const Icon(
                          Icons.info_outline,
                          color: CombatStyle.gold,
                        ),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const OnboardingPage(replay: true),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (progress != null) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'OYUNCU SEVİYESİ ${progress.playerLevel} · CAN ${player.maxHp} · SALDIRI ${player.attack}',
                            style: const TextStyle(
                              color: CombatStyle.gold,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: progress.xpFraction,
                            minHeight: 6,
                            color: CombatStyle.gold,
                            backgroundColor: Colors.white12,
                            // Keep XP text in the label; the progress value
                            // must remain the indicator's numeric percentage.
                            semanticsLabel:
                                'Seviye deneyimi: ${progress.levelXp} / ${progress.requiredXp} XP',
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '${progress.levelXp} / ${progress.requiredXp} XP · Keşfet · Rakip bölgesine gir',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 4),
                          GestureDetector(
                            onTap: _chooseMastery,
                            child: Text(
                              'USTALIK ${CharacterMastery(fighter: widget.fighter, xp: _masteryXp).level} · ★ ${progress.stars.values.fold<int>(0, (sum, value) => sum + value)}',
                              style: const TextStyle(
                                color: CombatStyle.gold,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(left: 20, right: 8),
                            child: Text(
                              'Basılı tut: yürü · Parmağını kaydır: yön ver',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _focusFrontier,
                          child: const Text(
                            'KONUMUMA GİT',
                            style: TextStyle(
                              color: CombatStyle.gold,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Text(
                            _error!,
                            style: const TextStyle(color: Colors.orangeAccent),
                            textAlign: TextAlign.center,
                          ),
                          TextButton(
                            onPressed: _saving
                                ? null
                                : progress == null
                                ? _load
                                : _savePending,
                            child: Text(
                              progress == null
                                  ? 'TEKRAR YÜKLE'
                                  : 'TEKRAR KAYDET',
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (progress == null)
                    Expanded(
                      child: Center(
                        child: _error == null
                            ? const CircularProgressIndicator()
                            : const SizedBox.shrink(),
                      ),
                    )
                  else
                    Expanded(
                      child: AbsorbPointer(
                        absorbing: _opening || _confirming || _leaving,
                        child: ExplorationMap(
                          key: _mapKey,
                          fighter: widget.fighter,
                          initialPosition: progress.position,
                          discovered: progress.discovered,
                          completedSites: progress.completedSites,
                          legacyEncounterLimit: progress.legacyEncounterLimit,
                          active: !_opening && !_confirming && !_leaving,
                          playerLevel: progress.playerLevel,
                          onTerritoryChanged: _updateTerritory,
                          onCheckpoint: _checkpoint,
                          onMovementChanged: () {
                            if (mounted) setState(() {});
                          },
                          seed: progress.seed,
                          focusId: progress.locationId,
                          focusToken: _mapFocus,
                          stageFor: _stage,
                          nodeBuilder: (item) => AnimatedOpacity(
                            duration: const Duration(milliseconds: 900),
                            opacity:
                                progress.stars.containsKey(item.level) &&
                                    (!_opening || item.level != _lastDefeated)
                                ? .5
                                : 1,
                            child: _EncounterNode(
                              stage: item,
                              selected: item.level == _selected,
                              locked: item.isDangerous(progress.playerLevel),
                              stars: progress.stars[item.level] ?? 0,
                              onTap: _opening
                                  ? null
                                  : () {
                                      setState(() => _selected = item.level);
                                      if (_mapKey.currentState?.isNear(
                                            item.level,
                                          ) ??
                                          false) {
                                        _updateTerritory(item.level);
                                      } else {
                                        unawaited(
                                          _mapKey.currentState!.walkToEncounter(
                                            item.level,
                                          ),
                                        );
                                      }
                                    },
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (progress != null)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 10, 16, 12),
                      child: Text(
                        'Açık zemin: yürünebilir · Nehir: köprüden geç\n'
                        'Kesik sınır: rakip bölgesi · Kırmızı: tehlikeli rakip',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                          height: 1.6,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EncounterNode extends StatelessWidget {
  const _EncounterNode({
    required this.stage,
    required this.selected,
    required this.locked,
    required this.stars,
    required this.onTap,
  });
  final BattleStage stage;
  final bool selected, locked;
  final int stars;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name =
        HomeCubit.warriorArchetypeLabels[stage.opponent] ?? stage.opponent;
    final accent = stage.rank == BattleStageRank.boss
        ? const Color(0xFFE58067)
        : CombatStyle.gold;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '$name, rakip seviyesi ${stage.opponentLevel}, ${locked ? "yüksek risk" : "savaşılabilir"}, $stars yıldız',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('battle-stage-${stage.level}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Column(
            children: [
              Text(
                stage.rankLabel,
                style: TextStyle(
                  color: accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  shadows: const [Shadow(color: Colors.black, blurRadius: 6)],
                ),
              ),
              const SizedBox(height: 5),
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xB01B2933),
                  border: Border.all(
                    color: selected ? accent : Colors.white30,
                    width: selected ? 3 : 1.5,
                  ),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: accent.withValues(alpha: .2),
                            blurRadius: 16,
                          ),
                        ]
                      : null,
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Opacity(
                        opacity: 1,
                        child: _RoadPortrait(
                          fighter: stage.opponent,
                          asset: battleFighterAssets[stage.opponent]!,
                        ),
                      ),
                    ),
                    if (locked)
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: Colors.white,
                        size: 25,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'RAKİP SV. ${stage.opponentLevel}',
                style: const TextStyle(
                  color: CombatStyle.ivory,
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                  shadows: [Shadow(color: Colors.black, blurRadius: 6)],
                ),
              ),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  shadows: [Shadow(color: Colors.black, blurRadius: 6)],
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < 3; i++)
                    Icon(
                      i < stars ? Icons.star : Icons.star_outline,
                      color: i < stars ? CombatStyle.gold : Colors.white70,
                      size: 16,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Crop one authored frame, excluding transparent sheet margins.
class _RoadPortrait extends StatelessWidget {
  const _RoadPortrait({required this.fighter, required this.asset});
  final String fighter;
  final String asset;

  @override
  Widget build(BuildContext context) {
    final (sheetWidth, sheetHeight, x, y, w, h) = switch (fighter) {
      'knight' => (640.0, 128.0, 549.0, 54.0, 85.0, 74.0),
      'martial_hero' => (1600.0, 200.0, 76.0, 70.0, 37.0, 52.0),
      'fantasy_warrior' => (1134.0, 162.0, 709.0, 49.0, 72.0, 52.0),
      'medieval_king' => (1280.0, 111.0, 64.0, 51.0, 31.0, 54.0),
      'evil_wizard' => (2000.0, 250.0, 1338.0, 35.0, 148.0, 139.0),
      'warrior' => (384.0, 44.0, 82.0, 10.0, 18.0, 33.0),
      'adventurer' => (300.0, 37.0, 167.0, 8.0, 23.0, 28.0),
      'bringer_of_death' => (420.0, 93.0, 226.0, 39.0, 41.0, 53.0),
      'huntress' => (1200.0, 150.0, 61.0, 55.0, 32.0, 42.0),
      'samurai' => (960.0, 96.0, 36.0, 47.0, 20.0, 34.0),
      'fire_worm' => (810.0, 90.0, 17.0, 17.0, 51.0, 41.0),
      _ => (420.0, 93.0, 226.0, 39.0, 41.0, 53.0),
    };
    return FittedBox(
      fit: BoxFit.contain,
      child: ClipRect(
        child: SizedBox(
          width: w,
          height: h,
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: sheetWidth,
            maxWidth: sheetWidth,
            minHeight: sheetHeight,
            maxHeight: sheetHeight,
            child: Transform.translate(
              offset: Offset(-x, -y),
              child: Image.asset(
                asset,
                width: sheetWidth,
                height: sheetHeight,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.none,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
