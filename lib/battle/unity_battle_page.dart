import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_embed_unity/flutter_embed_unity.dart';

import '../common/orientation_lock.dart';
import '../home/home_cubit.dart' show HomeCubit;
import 'battle_engine.dart' show BattleAction;
import 'battle_ladder.dart';
import 'ability_timing.dart';
import 'battle_preferences.dart';
import 'combat_journal.dart';
import 'battle_hud.dart';
import 'campaign_progress.dart';
import 'fighter.dart';
import 'realtime_battle_engine.dart';
import 'roster.dart';
import 'combat_style.dart';
import 'encounter_cover.dart';

enum BattleExitAction { next, characters }

/// SPIKE (spike/unity-embed) — a real-time fight, with Unity drawing and
/// moving the fighters and Flutter owning the rules and the HUD.
///
/// The line between the two halves is drawn by what each one is good at.
/// Unity runs a frame loop, so it owns positions: the hero walks where the
/// player's thumb says, the enemy walks where its own AI says, the jump arc is
/// integrated there, and Unity is the only side that ever knows an x
/// coordinate. Flutter owns the numbers: damage, energy, guards, who won.
///
/// Unity → Flutter: `range:in`, `range:out`,
///                  `enemy:attack[:far]`, `enemy:attack2[:far]`,
///                  `enemy:windup:1`, `enemy:windup:danger:<0|1>`,
///                  `enemy:windup:0`,
///                  `hero:air:1`, `hero:air:0`, `hero:ready`
/// Flutter → Unity: `walk:<-1..1>`, `stop`, `jump`, `attack`, `attack2`,
///                  `ability:<fighter>`, `guard:<0|1>`,
///                  `hit:<1|2>`, `block`, `guardbreak`, `dead`,
///                  `hp:<0..1>`, `freeze:<0|1>`, `reset`,
///                  `reach:<units>`, `foereach:<units>`, `aggr:<0..1>`,
///                  `arena:<theme>`, `boss:<fighter|none>`,
///                  `hold:<0|1>`
///
/// Unity must contain two GameObjects called `hero` and `enemy`, each with
/// HeroCommands attached — plus HeroMovement on the hero and EnemyAI on the
/// enemy. The names are the address; nothing else connects the two halves.
class UnityBattlePage extends StatefulWidget {
  const UnityBattlePage({
    super.key,
    required this.fighter,
    this.roster = const [],
    this.avatarBytes,
    this.level = kMinLevel,
    this.onStageCleared,
    this.masteryLevel = 1,
    this.masteryChoice,
    this.stage,
    this.playerLevel = 1,
    this.rewardXp = 0,
  });

  /// Which character the player picked, as a key Unity can look up.
  final String fighter;

  /// The player's generated avatar, for the disc beside their health bar.
  /// Null just shows the initial instead — the fight does not depend on it.
  final Uint8List? avatarBytes;

  /// Every fighter the app ships, so an opponent can be drawn from it.
  final List<String> roster;

  /// Persistent encounter id; enemy and player levels are separate.
  final int level;

  /// Called with the result the moment the opponent falls.
  /// The page does not own where that is kept.
  final FutureOr<void> Function(StageResult)? onStageCleared;
  final int masteryLevel;
  final String? masteryChoice;
  final BattleStage? stage;
  final int playerLevel;
  final int rewardXp;

  @override
  State<UnityBattlePage> createState() => _UnityBattlePageState();
}

class _UnityBattlePageState extends State<UnityBattlePage>
    with SingleTickerProviderStateMixin {
  // Both fighters come from the roster now, keyed by the character the scene
  // is drawing. They used to be two hard-coded stat blocks with a name that
  // belonged to neither sprite — which meant every match had identical
  // numbers however different the two fighters looked, and the six characters
  // were six skins rather than six fighters.
  late final Fighter _player = playerFighter(
    widget.fighter,
    level: widget.playerLevel,
    name: 'YOU · SV. ${widget.playerLevel}',
  );

  /// A win returns to the map to apply XP and recheck the next level gate.
  late final int _level = max(kMinLevel, widget.level);

  late final BattleStage _stage =
      widget.stage ?? battleStageFor(widget.fighter, widget.roster, _level);
  late String _opponent = _stage.opponent;
  late Fighter _enemy = _buildEnemy();

  late RealtimeBattleEngine _engine = RealtimeBattleEngine(
    player: _player,
    enemy: _enemy,
    playerStyle: widget.fighter,
    masteryChoice: widget.masteryChoice,
  );

  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  /// Held in a field rather than built inline so the platform view keeps the
  /// identical widget instance across the ~60 rebuilds a second the HUD does.
  late final Widget _unityView = EmbedUnity(
    onMessageFromUnity: _onUnityMessage,
  );

  String _callOut = '';
  Color _callOutColor = Colors.white;
  Timer? _callOutTimer;

  /// The enemy HP fraction Unity was last told, so its AI is only pushed a new
  /// value when the number actually moves.
  double _sentEnemyHp = 1;

  /// Held for a moment after a guard break so the stamina bar can flash. The
  /// engine only reports the break for the single tick it happened on.
  Timer? _breakFlashTimer;
  bool _breakFlash = false;

  /// Mirrors whether Unity has been told the guard is up, so the pose is only
  /// sent when it changes — and so a guard the ENGINE broke still lowers the
  /// pose even though no thumb moved.
  bool _guardSentUp = false;
  bool _guardInputHeld = false;
  BattleAction? _bufferedAction;
  int _inputBufferMs = 0;

  /// True once the Unity scene has announced itself.
  ///
  /// Unity answers and Flutter listens, rather than Flutter pushing on a timer:
  /// the Unity view is created asynchronously and there is no dependable
  /// "scene loaded" signal on this side. Whichever of the two arrives second
  /// triggers the send, so the order does not matter.
  bool _unityReady = false;
  bool _loadingSlow = false, _exiting = false;
  bool _allowPop = false;

  Future<void> _exitBattle([BattleExitAction? action]) async {
    if (_exiting || !mounted) return;
    setState(() => _exiting = true);
    _introTimer?.cancel();
    _helloTimer?.cancel();
    _hitStopTimer?.cancel();
    _specialImpactTimer?.cancel();
    _ticker.stop();
    _setWalk(0);
    sendToUnity('enemy', 'Command', 'freeze');
    sendToUnity('hero', 'Command', 'music:stop');
    final reduced = MediaQuery.disableAnimationsOf(context);
    await Future<void>.delayed(Duration(milliseconds: reduced ? 0 : 400));
    if (!mounted) return;
    await OrientationLock.portrait();
    if (mounted) {
      setState(() => _allowPop = true);
      Navigator.of(context).pop(action);
    }
  }

  /// Repeatedly asks Unity whether it is there, until it answers.
  ///
  /// The scene announces itself from Start, which runs exactly once — and the
  /// Unity player outlives this page. On every fight after the first there is
  /// no Start, so waiting for that announcement means waiting forever and the
  /// scene is never reset: the fighters keep last match's positions and the
  /// loser stays on the floor. Pinging covers the second fight; the
  /// announcement covers the first, when Unity may not be listening yet.
  Timer? _helloTimer;
  int _helloAttempts = 0;

  /// True while the FIGHT card is up.
  ///
  /// The engine is not ticked and the enemy is held still for that second, so
  /// the intro is a real pause rather than a curtain over a fight that already
  /// started — otherwise cooldowns would drain and the AI would close the
  /// distance behind the card.
  bool _intro = true;

  /// The enemy is winding up its heavy swing, not an ordinary one.
  ///
  /// Held here rather than read off the engine because it drives the tell,
  /// and the tell has to come down the instant the wind-up ends whether the
  /// swing landed, was cancelled or was parried.
  bool _enemyHeavy = false;
  bool _enemySpecial = false;
  bool _enemyDanger = false;

  final Queue<RtPlayerSwing> _pendingAttack1 = Queue<RtPlayerSwing>();
  final Queue<RtPlayerSwing> _pendingAttack2 = Queue<RtPlayerSwing>();
  Timer? _specialImpactTimer;
  String? _specialAttackId;
  int _attackSequence = 0;
  final String _battleId = DateTime.now().microsecondsSinceEpoch.toString();
  int _activeCombatMs = 0, _specialTimeouts = 0;
  bool _journalRecorded = false;
  bool _supportsCombatV2 = false;
  RtPlayerSwing? _pendingSpecialSwing;

  /// True once the death clip has had time to play and the result card may
  /// come up.
  ///
  /// Separate from `_engine.isOver` on purpose. The engine knows the fight
  /// is decided the instant the last point of health goes, but the fighter
  /// is still standing at that moment — the death animation has not started.
  /// Cutting to a menu there throws away the beat the whole match was
  /// building to, so the card waits for the clip.
  bool _showOutcome = false;
  Timer? _outcomeTimer;
  Timer? _finisherDeathTimer;

  /// The Unity view is up, so the intro card may play.
  bool _introReady = false;
  Timer? _introTimer;

  bool _performedParry = false;
  bool _performedCombo = false;
  bool _performedSpecial = false;
  bool _tookDamage = false;
  Timer? _hitStopTimer;
  bool _hitStopped = false;
  bool get _tr => Localizations.localeOf(context).languageCode == 'tr';

  /// Impact wash, 0..1, decayed by the ticker.
  double _flash = 0;
  Color _flashColour = BattleColors.warning;
  FighterAbility? _specialVisual;
  int _specialVisualSerial = 0;
  Timer? _specialVisualTimer;

  @override
  void initState() {
    super.initState();
    // Landscape for the duration of the fight only.
    //
    // A side-on fight wants width: the two fighters need room between them to
    // close and retreat, and in portrait the camera has to pull so far back
    // that both end up as thumbnails. The rest of the app stays portrait, so
    // this is set on the way in and put back on the way out.
    unawaited(OrientationLock.landscape());
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    _ticker = createTicker(_onTick)..start();
    _beginHandshake();

    // A timeout reports loading trouble; it must never start a blind fight.
    _introTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && !_introReady) setState(() => _loadingSlow = true);
    });
  }

  void _endIntro() {
    if (!mounted || !_unityReady || _exiting) return;
    sendToUnity('enemy', 'Command', 'freeze:0');
    setState(() => _intro = false);
  }

  void _beginHandshake() {
    // Wipe whatever the last fight left behind before anything else: the Unity
    // scene is not rebuilt when this page is, so without this the fighters
    // keep their positions and a corpse stays on the floor.
    _resetScene();
    // Held from the first frame, so the enemy cannot take a step during the
    // card. Released by [_endIntro].
    sendToUnity('enemy', 'Command', 'freeze');

    _helloTimer = Timer.periodic(const Duration(milliseconds: 400), (timer) {
      if (!mounted || _unityReady || _helloAttempts >= 15) {
        timer.cancel();
        return;
      }
      _helloAttempts++;
      sendToUnity('hero', 'Command', 'hello');
    });
  }

  void _syncPresentation() {
    final settings = BattlePreferences.instance;
    final reduced =
        settings.reducedMotion ||
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations;
    sendToUnity(
      'hero',
      'Command',
      'presentation:${settings.sound}|${settings.music}|${reduced ? 1 : 0}',
    );
  }

  void _resetScene() {
    _syncPresentation();
    _cancelPendingSpecial();
    _pendingAttack1.clear();
    _pendingAttack2.clear();
    // Who each side is, before anything else: swapping the controller restarts
    // the Animator, so telling it afterwards would undo the reset.
    sendToUnity('hero', 'Command', 'fighter:${widget.fighter}');
    sendToUnity('enemy', 'Command', 'fighter:$_opponent');
    sendToUnity('hero', 'Command', 'reset');
    sendToUnity('enemy', 'Command', 'reset');
    sendToUnity('hero', 'Command', 'entrance:left');
    sendToUnity('enemy', 'Command', 'entrance:right');

    // How far each weapon goes. Both numbers land on the enemy because it is
    // the object that measures the gap: it swings at its own reach, and
    // reports `range:in` — which is what lights the player's attack button —
    // against the player's. Sent every match, since either fighter can change
    // between them.
    sendToUnity('enemy', 'Command', 'reach:${reachFor(_opponent)}');
    sendToUnity('enemy', 'Command', 'foereach:${reachFor(widget.fighter)}');

    // How hard it fights, as distinct from how much health it has. Stats
    // alone would make a level-10 opponent a level-1 opponent with a longer
    // bar; this is what changes its swings.
    sendToUnity(
      'enemy',
      'Command',
      'aggr:${levelAggression(_stage.opponentLevel).toStringAsFixed(2)}',
    );
    sendToUnity('hero', 'Command', 'arena:${_stage.theme.name}');
    sendToUnity('enemy', 'Command', 'archetype:$_opponent');
    sendToUnity(
      'enemy',
      'Command',
      'boss:${_stage.rank == BattleStageRank.boss ? _opponent : 'none'}',
    );
    if (_stage.rank == BattleStageRank.boss) {
      sendToUnity('hero', 'Command', 'cinematic:boss');
    }
  }

  Fighter _buildEnemy() => enemyFighter(
    _opponent,
    name:
        '${HomeCubit.warriorArchetypeLabels[_opponent] ?? 'Rival'} ${_stage.rank == BattleStageRank.standard ? '' : _stage.rankLabel}'
            .trim(),
    level: _stage.opponentLevel,
    strengthMultiplier: _stage.strengthMultiplier,
    enduranceMultiplier: _stage.rank == BattleStageRank.boss ? 1.35 : 1,
  );

  @override
  void dispose() {
    sendToUnity('hero', 'Command', 'music:stop');
    _callOutTimer?.cancel();
    _breakFlashTimer?.cancel();
    _outcomeTimer?.cancel();
    _finisherDeathTimer?.cancel();
    _introTimer?.cancel();
    _hitStopTimer?.cancel();
    _helloTimer?.cancel();
    _specialImpactTimer?.cancel();
    _specialVisualTimer?.cancel();
    _ticker.dispose();
    unawaited(OrientationLock.portrait());
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final deltaMs = (elapsed - _lastTick).inMilliseconds;
    _lastTick = elapsed;
    if (deltaMs <= 0) return;
    if (!_intro && !_engine.isOver) _activeCombatMs += deltaMs.clamp(0, 100);

    // Clamped because a backgrounded app comes back with a huge first delta,
    // which would otherwise clear every cooldown at once.
    if (!_intro && !_hitStopped) _engine.tick(deltaMs.clamp(0, 100));
    if (_bufferedAction != null && !_intro && !_hitStopped) {
      _inputBufferMs -= deltaMs;
      if (_inputBufferMs <= 0 || _engine.isOver || _engine.isStunned) {
        _bufferedAction = null;
      } else if (_engine.canUse(_bufferedAction!)) {
        final action = _bufferedAction!;
        _bufferedAction = null;
        _act(action);
      }
    }

    if (_engine.guardJustBroke) {
      // A broken guard must be released and pressed again; otherwise a thumb
      // that never lifted would silently raise it again after the stun.
      _guardInputHeld = false;
    } else if (_guardInputHeld && !_engine.isGuarding) {
      // Buffer a held guard through the short recovery after an attack. The
      // old one-shot input was lost when pressed a few frames too early,
      // making a visibly held shield fail to block the next blow.
      _engine.raiseGuard();
    }

    // Decays over about 180ms at 60fps. Fast on purpose: a flash that
    // outlasts the blow reads as a bug in the screen rather than a hit.
    if (_flash > 0) _flash = (_flash - deltaMs / 180).clamp(0.0, 1.0);

    if (_engine.guardJustBroke) {
      _say('GUARD BREAK', BattleColors.enemy);
      if (BattlePreferences.instance.haptics) {
        unawaited(HapticFeedback.heavyImpact());
      }
      // Its own sound before the reaction: a break must not be mistakable
      // for an ordinary blow, and it is the worst thing that happens to the
      // player in a fight.
      sendToUnity('hero', 'Command', 'guardbreak');
      sendToUnity('hero', 'Command', 'hit:2');
      _breakFlash = true;
      _breakFlashTimer?.cancel();
      _breakFlashTimer = Timer(const Duration(milliseconds: 700), () {
        if (mounted) setState(() => _breakFlash = false);
      });
    }

    // The guard can go down without the thumb lifting -- it breaks, or a swing
    // drops it -- so the pose is driven from the engine's state rather than
    // from the button.
    if (_engine.isGuarding != _guardSentUp) {
      _guardSentUp = _engine.isGuarding;
      sendToUnity('hero', 'Command', _guardSentUp ? 'guard:1' : 'guard:0');
    }

    // Cooldown rings genuinely change every frame, so the HUD rebuilds every
    // frame. The Unity view is a stable widget instance and is skipped.
    setState(() {});
  }

  void _say(String text, Color color) {
    _callOutTimer?.cancel();
    setState(() {
      _callOut = text;
      _callOutColor = color;
    });
    _callOutTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) setState(() => _callOut = '');
    });
  }

  // ---------------------------------------------------------------- movement

  /// How hard the player is pushing the stick: -1 full left, 1 full right.
  ///
  /// Only changes are sent. Unity holds the value and integrates it in its own
  /// Update, so a thumb held for two seconds costs one message rather than one
  /// per frame — and the distance covered stays tied to Time.deltaTime instead
  /// of to how fast the platform channel delivers.
  double _walkDir = 0;

  void _setWalk(double dir) {
    if (dir == _walkDir) return;
    _walkDir = dir;
    sendToUnity(
      'hero',
      'Command',
      dir == 0 ? 'stop' : 'walk:${dir.toStringAsFixed(1)}',
    );
  }

  void _jump() {
    // The engine takes the stamina and refuses when there is none, so a jump
    // is a real cost rather than a free reset.
    if (!_engine.playerJump()) return;
    sendToUnity('hero', 'Command', 'jump');
  }

  // ------------------------------------------------------------ Unity → here

  void _onUnityMessage(String message) {
    if (!mounted || _exiting) return;
    if (message == 'combat:protocol:2') {
      _supportsCombatV2 = true;
      return;
    }
    if (message.startsWith('hero:special:')) {
      final parts = message.split(':');
      if (parts.length != 4 ||
          parts[2] != _specialAttackId ||
          _pendingSpecialSwing == null) {
        return;
      }
      final beat = int.tryParse(parts[3]);
      if (beat == null) return;
      _resolveSpecialContact(beat);
      return;
    }

    if (!mounted || _exiting) return;
    switch (message) {
      case 'range:in':
        setState(() => _engine.inRange = true);
      case 'range:out':
        setState(() => _engine.inRange = false);
      case 'enemy:windup:1':
        // The crit is rolled HERE, at the start of the tell, rather than at
        // impact. That is the whole change: a crit decided on landing is a
        // number the player watches arrive, while one decided at the wind-up
        // is a blow they were warned about and can block or parry. It is
        // what gives the guard button a reason to exist.
        final heavy = _engine.prepEnemySwing();
        setState(() {
          _engine.enemyWindingUp = true;
          _enemyHeavy = heavy;
          _enemySpecial = _engine.enemySpecialPending;
          _enemyDanger = false;
        });
        if (heavy) {
          // Unity stretches its own wind-up on this, so the warning and the
          // window the player gets are the same length.
          sendToUnity('enemy', 'Command', 'heavy:1');
        }
        if (_enemySpecial) {
          sendToUnity('enemy', 'Command', 'special:1');
        }
      case 'enemy:windup:danger:1':
        setState(() => _enemyDanger = true);
        if (BattlePreferences.instance.haptics) {
          unawaited(HapticFeedback.mediumImpact());
        }
      case 'enemy:windup:danger:0':
        setState(() => _enemyDanger = false);
      case 'enemy:windup:0':
        setState(() {
          _engine.enemyWindingUp = false;
          _enemyHeavy = false;
          _enemySpecial = false;
          _enemyDanger = false;
        });
      case 'enemy:guard:1':
        setState(() => _engine.enemyGuarding = true);
      case 'enemy:guard:0':
        setState(() => _engine.enemyGuarding = false);
      case 'hero:air:1':
        setState(() => _engine.playerAirborne = true);
      case 'hero:air:0':
        setState(() => _engine.playerAirborne = false);
      case 'hero:cornerescape':
        _say('KÖŞEDEN KAÇIŞ', BattleColors.parry);
        if (BattlePreferences.instance.haptics) {
          unawaited(HapticFeedback.mediumImpact());
        }
      case 'hero:ready':
        if (_unityReady || _exiting) break;
        _unityReady = true;
        _helloTimer?.cancel();
        _introTimer?.cancel();
        // Give reset/entrance commands a render beat before revealing Unity.
        _introTimer = Timer(const Duration(milliseconds: 300), () {
          if (mounted && !_exiting) setState(() => _introReady = true);
        });
        // Unity may have only just loaded, in which case the reset fired
        // before anything existed to receive it. Doing it again here is
        // harmless and covers that case.
        _resetScene();
        if (_intro) sendToUnity('enemy', 'Command', 'freeze');
      case 'enemy:attack':
        _resolveEnemySwing();
      case 'enemy:attack:far':
        // Committed, and the player stepped out of it. Backing away from a
        // telegraphed swing is supposed to beat it, and now it does.
        _resolveEnemySwing(inReach: false);
      case 'enemy:attack2':
        // The enemy's own follow-up. Unity decided there was time and
        // distance for it; the engine decides what it costs the player.
        _resolveEnemySwing(chained: true);
      case 'enemy:attack2:far':
        _resolveEnemySwing(chained: true, inReach: false);
      case 'hero:impact':
        _resolvePlayerImpact(chained: false);
      case 'hero:impact2':
        _resolvePlayerImpact(chained: true);
      case 'hero:cancel':
        _bufferedAction = null;
        _engine.cancelPlayerSequence();
        _cancelPendingSpecial();
        _pendingAttack1.clear();
        _pendingAttack2.clear();
      default:
        // Unknown messages are ignored on purpose: Unity is iterated on
        // separately, and an older Flutter build should not crash on a verb it
        // has not learned yet.
        break;
    }
  }

  void _resolveEnemySwing({bool chained = false, bool inReach = true}) {
    final hit = _engine.enemyAttack(chained: chained, inReach: inReach);
    if (hit == null) return;
    if (hit.guardBroken) _guardInputHeld = false;
    // Deliberately not awaited: the reaction plays itself out on its own
    // timeline while the fight carries on around it.
    unawaited(_afterHit(hit, victim: 'hero'));
  }

  // ------------------------------------------------------------ here → Unity

  void _act(BattleAction action) {
    if (_hitStopped) {
      if (!_engine.isOver && !_engine.isStunned) {
        _bufferedAction = action;
        _inputBufferMs = 180;
      }
      return;
    }
    final refusal = _engine.refusalFor(action);
    if (refusal != null) {
      if (refusal == RtRefusal.cooldown || refusal == RtRefusal.recovering) {
        _bufferedAction = action;
        _inputBufferMs = 180;
      }
      return;
    }
    _bufferedAction = null;
    _guardInputHeld = false;

    final special = action == BattleAction.special;
    // Read before the swing is taken: playerAttack spends the window, so
    // afterwards there is no way to tell which clip this press earned.
    final chained = !special && _engine.chainReady;

    final swing = _engine.beginPlayerAttack(special: special);
    if (swing == null) return;

    _setWalk(0);
    (chained ? _pendingAttack2 : _pendingAttack1).add(swing);
    if (special) {
      _pendingSpecialSwing = swing;
      _specialImpactTimer?.cancel();
      _specialAttackId = '$_battleId-${++_attackSequence}';
      _specialImpactTimer = Timer(
        Duration(
          milliseconds: abilityTimings[widget.fighter]?.timeoutMs ?? 2400,
        ),
        () {
          if (!mounted || _pendingSpecialSwing != swing) return;
          _specialTimeouts++;
          _pendingAttack1.remove(swing);
          _pendingSpecialSwing = null;
          _engine.cancelPendingSpecial();
          _say(_tr ? 'YETENEK İPTAL' : 'ABILITY CANCELLED', BattleColors.enemy);
          setState(() {});
        },
      );
      _say(
        swing.empowered
            ? '${_engine.playerAbility.label} +'
            : _engine.playerAbility.label,
        BattleColors.warning,
      );
      _showSpecialVisual(_engine.playerAbility);
      sendToUnity(
        'hero',
        'Command',
        _supportsCombatV2
            ? 'ability:${widget.fighter}|$_specialAttackId'
            : 'ability:${widget.fighter}',
      );
    } else {
      sendToUnity(
        'hero',
        'Command',
        swing.comboStep == 3
            ? 'attack3'
            : chained
            ? 'attack2'
            : 'attack',
      );
    }
  }

  void _resolvePlayerImpact({required bool chained}) {
    final pending = chained ? _pendingAttack2 : _pendingAttack1;
    if (pending.isEmpty) return;
    final swing = pending.removeFirst();
    if (swing.special) {
      _specialImpactTimer?.cancel();
      _pendingSpecialSwing = null;
      _showSpecialVisual(_engine.playerAbility);
    }
    final hpBefore = _engine.playerHp;
    final hit = _engine.completePlayerAttack(swing, inReach: _engine.inRange);
    if (hit != null) {
      unawaited(
        _afterHit(hit, victim: 'enemy', healed: _engine.playerHp > hpBefore),
      );
    }
  }

  void _resolveSpecialContact(int beat) {
    final swing = _pendingSpecialSwing;
    if (swing == null) return;
    final count = abilityTimings[widget.fighter]?.contacts ?? 1;
    final hpBefore = _engine.playerHp;
    final hit = _engine.completePlayerAttack(
      swing,
      inReach: _engine.inRange,
      part: beat,
      parts: count,
    );
    if (hit == null) return;
    if (beat == count || _engine.isOver) {
      _pendingAttack1.remove(swing);
      _pendingSpecialSwing = null;
      _specialAttackId = null;
      _specialImpactTimer?.cancel();
    }
    _showSpecialVisual(_engine.playerAbility);
    unawaited(
      _afterHit(
        hit,
        victim: 'enemy',
        specialFinal: beat == count,
        healed: _engine.playerHp > hpBefore,
      ),
    );
  }

  void _cancelPendingSpecial() {
    _specialAttackId = null;
    _specialImpactTimer?.cancel();
    final swing = _pendingSpecialSwing;
    if (swing != null) _pendingAttack1.remove(swing);
    _pendingSpecialSwing = null;
    _engine.cancelPendingSpecial();
  }

  void _showSpecialVisual(FighterAbility ability) {
    _specialVisualTimer?.cancel();
    setState(() {
      _specialVisual = ability;
      _specialVisualSerial++;
    });
    _specialVisualTimer = Timer(const Duration(milliseconds: 760), () {
      if (mounted) setState(() => _specialVisual = null);
    });
  }

  void _holdGuard() {
    _bufferedAction = null;
    _guardInputHeld = true;
    _engine.raiseGuard();
  }

  void _releaseGuard() {
    _guardInputHeld = false;
    _engine.releaseGuard();
  }

  /// Play out one resolved blow: let the swing travel, then react on the
  /// victim, then update the enemy's AI with its new health.
  Future<void> _afterHit(
    RtHit hit, {
    required String victim,
    bool specialFinal = true,
    bool healed = false,
  }) async {
    final byPlayer = hit.actorId == _player.id;

    if (hit.parried) {
      if (!byPlayer) {
        _performedParry = true;
      }
      _say(
        _tr ? 'PARRY · KARŞILIK VER' : 'PARRY · COUNTER NOW',
        BattleColors.parry,
      );
      sendToUnity(victim, 'Command', 'parry');
      // The counter window is the reward, so the enemy has to visibly reel.
      if (BattlePreferences.instance.haptics) {
        unawaited(HapticFeedback.heavyImpact());
      }
      sendToUnity('enemy', 'Command', 'hit:2');
      sendToUnity('enemy', 'Command', 'stagger:${kParryStunMs / 1000}');
      _freeze(const Duration(milliseconds: 85));
      return;
    }

    if (hit.dodged) {
      _say('DODGE', BattleColors.warning);
      return;
    }

    // A swing that met nothing. The clip and the sound already went out with
    // the press, so all that is left is to say so and stop — no impact, no
    // reaction, and no damage to anybody.
    if (hit.whiffed) {
      if (byPlayer) _say(CombatStyle.missCallout, BattleColors.stamina);
      return;
    }

    if (byPlayer) {
      if (hit.chained) _performedCombo = true;
      if (hit.special) _performedSpecial = true;
    } else if (hit.damage > 0) {
      _tookDamage = true;
    }

    // A guard break announces itself from the tick that detected it, so this
    // must not overwrite it with a damage number.
    if (!hit.guardBroken) {
      if (hit.blocked) {
        _say('BLOCK', BattleColors.energy);
      } else if (byPlayer && hit.riposte) {
        _say('COUNTER  -${hit.damage}', BattleColors.parry);
      } else if (hit.finisher) {
        _say(
          '${_tr ? 'BİTİRİCİ' : 'FINISHER'}  -${hit.damage}',
          BattleColors.warning,
        );
      } else if (hit.special) {
        _say('-${hit.damage}  SPECIAL', BattleColors.warning);
      } else if (hit.crit) {
        _say('CRITICAL  -${hit.damage}', BattleColors.warning);
      } else if (hit.chained) {
        _say('-${hit.damage}  COMBO', BattleColors.chain);
      } else {
        _say(
          '-${hit.damage}',
          byPlayer ? BattleColors.player : BattleColors.enemy,
        );
      }
    }

    _pushEnemyHp();

    // Unity sends this result from the authored contact frame, so feedback,
    // health and reaction now share the same instant for every fighter.
    if (!mounted) return;

    if (healed && byPlayer && widget.fighter == 'bringer_of_death') {
      sendToUnity(victim, 'Command', 'soulreturn');
    }
    if (hit.special && !hit.blocked && hit.damage > 0) {
      final style = byPlayer ? widget.fighter : _opponent;
      sendToUnity(victim, 'Command', 'specialfx:$style');
    }

    if (hit.targetHpAfter <= 0) {
      if (!_journalRecorded) {
        _journalRecorded = true;
        unawaited(
          CombatJournal.record({
            'fighter': widget.fighter,
            'opponent': _opponent,
            'playerLevel': widget.playerLevel,
            'enemyLevel': _stage.opponentLevel,
            'won': byPlayer,
            'activeSeconds': _activeCombatMs / 1000,
            'parried': _performedParry,
            'combo': _performedCombo,
            'special': _performedSpecial,
            'specialTimeouts': _specialTimeouts,
          }),
        );
      }
      // Stand the winner down too, or the AI keeps swinging at a corpse.
      final winner = byPlayer ? 'hero' : 'enemy';
      final winnerStyle = byPlayer ? widget.fighter : _opponent;
      // Every playable fighter now performs a short authored victory beat.
      // Keep the defeated fighter present until that beat has made contact,
      // then allow its normal death animation to finish the exchange.
      const cinematicVictoryStyles = {
        'knight',
        'martial_hero',
        'fantasy_warrior',
        'medieval_king',
        'evil_wizard',
        'warrior',
        'adventurer',
        'bringer_of_death',
        'huntress',
        'samurai',
      };
      final hasCinematicVictory = cinematicVictoryStyles.contains(winnerStyle);
      if (hasCinematicVictory) {
        // Hold the defeated fighter upright until the winner's signature
        // strike lands, then let the normal death animation take over.
        sendToUnity(victim, 'Command', 'freeze');
        _finisherDeathTimer?.cancel();
        _finisherDeathTimer = Timer(
          Duration(
            milliseconds: winnerStyle == 'samurai'
                ? 700
                : winnerStyle == 'bringer_of_death'
                ? 620
                : 520,
          ),
          () {
            if (mounted && _engine.isOver) {
              sendToUnity(victim, 'Command', 'dead');
            }
          },
        );
      } else {
        sendToUnity(victim, 'Command', 'dead');
      }
      sendToUnity(winner, 'Command', 'freeze');
      sendToUnity(winner, 'Command', 'victory');

      // The last blow gets the wash and the buzz but no hit-stop: the fight
      // is already over, and freezing here would hold the death clip on its
      // first frame.
      _impact(byPlayer: byPlayer, blocked: false, heavy: true, stop: false);
      sendToUnity('hero', 'Command', 'cinematic:finish');

      // Long enough for the death clip to play out. The clips run six to
      // eleven frames at ten a second, so a second and a bit covers every
      // fighter in the roster with a breath at the end.
      // Report the rung the moment it falls, not when the card is dismissed:
      // a player who beats level 4 and then closes the app has beaten it.
      if (byPlayer) {
        await widget.onStageCleared?.call(
          StageResult(
            level: _level,
            won: true,
            healthFraction: _engine.playerHp / _player.maxHp,
            parried: _performedParry,
            chained: _performedCombo,
            usedSpecial: _performedSpecial,
          ),
        );
      }

      _outcomeTimer?.cancel();
      _outcomeTimer = Timer(
        Duration(milliseconds: hasCinematicVictory ? 1850 : 1250),
        () {
          if (mounted) setState(() => _showOutcome = true);
        },
      );
      return;
    }

    // A blocked blow plays no hit reaction — the guard is the point — but it
    // still has to be heard, or blocking reads as the blow having missed.
    //
    // Which sample plays is decided here rather than in Unity, because
    // whether a blow was a crit or a special is a question about the rules
    // and the rules are on this side.
    if (hit.blocked) {
      sendToUnity(victim, 'Command', 'block');
    } else {
      final heavy = hit.special
          ? specialFinal
          : hit.crit || hit.chained || hit.riposte;
      sendToUnity(
        victim,
        'Command',
        hit.special && !specialFinal
            ? 'hit:0.5'
            : hit.finisher
            ? 'hit:3'
            : heavy
            ? 'hit:2'
            : 'hit:1',
      );
      sendToUnity(victim, 'Command', 'stagger:${hit.reactionMs / 1000}');
      if (hit.finisher) {
        sendToUnity(byPlayer ? 'hero' : 'enemy', 'Command', 'finisherfx');
      }
    }
    _impact(
      byPlayer: byPlayer,
      blocked: hit.blocked,
      heavy: hit.special
          ? specialFinal
          : hit.crit || hit.finisher || hit.riposte,
      holdMs: hit.special ? (specialFinal ? 155 : 55) : null,
    );
  }

  /// Everything the player should feel when a blow connects.
  ///
  /// Called at the moment of impact rather than when the rules resolved the
  /// blow. Those are ~200ms apart — the swing has to travel — and the hit-stop
  /// used to fire at the earlier one, so the world stuttered just BEFORE the
  /// sword arrived rather than on it.
  ///
  /// Every landed blow stops the world now, not only the big ones. The stop is
  /// what sells the contact, and an ordinary hit that passed through cleanly
  /// read as the two sprites overlapping. Keeping the durations far apart is
  /// what preserves the difference: 60ms is felt without being seen, 110ms is
  /// seen. The screen wash stays exclusive to crits and specials, so the eye
  /// still has one signal that means "that was a big one".
  void _impact({
    required bool byPlayer,
    required bool blocked,
    required bool heavy,
    bool stop = true,
    int? holdMs,
  }) {
    if (!blocked && heavy) {
      _flash =
          BattlePreferences.instance.reducedMotion ||
              WidgetsBinding
                  .instance
                  .platformDispatcher
                  .accessibilityFeatures
                  .disableAnimations
          ? 0
          : 1;
      _flashColour = byPlayer ? BattleColors.player : BattleColors.enemy;
      if (stop) sendToUnity('hero', 'Command', 'cinematic:critical');
    }

    // The one channel that does not compete with the fight for the player's
    // eyes. Silent on a simulator and on a device with haptics switched off,
    // which is why nothing else is built on top of it.
    if (blocked) {
      if (BattlePreferences.instance.haptics) {
        unawaited(HapticFeedback.selectionClick());
      }
    } else if (heavy) {
      if (BattlePreferences.instance.haptics) {
        unawaited(HapticFeedback.heavyImpact());
      }
    } else {
      if (BattlePreferences.instance.haptics) {
        unawaited(HapticFeedback.mediumImpact());
      }
    }

    if (!stop) return;
    _freeze(
      Duration(milliseconds: blocked ? 40 : holdMs ?? (heavy ? 110 : 60)),
    );
  }

  /// Hold both fighters still for [held], then let them go — hit-stop.
  ///
  /// `hold`, not `freeze`. Freezing means standing down: it drops the enemy's
  /// guard, cancels a wind-up it had committed to, and ends its recovery
  /// window. That is exactly right when the fight is over, and ruinous a few
  /// frames after a blow lands — once every hit stopped the world, every hit
  /// was also cancelling the swing the enemy was halfway through. `hold` stops
  /// the clock and nothing else, so all three survive the freeze frame.
  ///
  /// Skipped during the intro, where the enemy is already held and a release
  /// would walk it out from behind the card. Not skipped once the fight is
  /// over: the release is safe there precisely because it no longer touches
  /// the stand-down that keeps a corpse down.
  void _freeze(Duration held) {
    if (_intro) return;
    _hitStopTimer?.cancel();
    _hitStopped = true;
    sendToUnity('hero', 'Command', 'hold:1');
    sendToUnity('enemy', 'Command', 'hold:1');
    _hitStopTimer = Timer(held, () {
      if (!mounted) return;
      _hitStopped = false;
      sendToUnity('hero', 'Command', 'hold:0');
      sendToUnity('enemy', 'Command', 'hold:0');

      // Pausing the hero leaves `direction` alone, but a hit sends `hit`,
      // which halts it — and walk commands are sent on the edges only, so a
      // player who was holding the stick would stay rooted until they let go
      // and pushed again. Re-stating the direction hands movement straight
      // back.
      if (_walkDir != 0) {
        sendToUnity('hero', 'Command', 'walk:${_walkDir.toStringAsFixed(1)}');
      }
    });
  }

  void _pushEnemyHp() {
    final f = _engine.enemyHpFraction;
    // Only tell the AI when the number moves enough to change its mind.
    if ((f - _sentEnemyHp).abs() < 0.02) return;
    _sentEnemyHp = f;
    sendToUnity('enemy', 'Command', 'hp:${f.toStringAsFixed(2)}');
  }

  void _rematch() {
    // Read the verdict before the engine is replaced — after the rebuild
    // below there is no winner to ask about.
    final won = _engine.winnerId == _player.id;
    if (won) {
      unawaited(_exitBattle(BattleExitAction.next));
      return;
    }

    _outcomeTimer?.cancel();
    _finisherDeathTimer?.cancel();
    _hitStopTimer?.cancel();
    _hitStopped = false;
    _showOutcome = false;
    _setWalk(0);
    setState(() {
      // A defeat retries the identical generated encounter.
      _opponent = _stage.opponent;
      _enemy = _buildEnemy();
      _engine = RealtimeBattleEngine(
        player: _player,
        enemy: _enemy,
        playerStyle: widget.fighter,
        masteryChoice: widget.masteryChoice,
      );
      _sentEnemyHp = 1;
      _callOut = '';
      _breakFlash = false;
      _guardSentUp = false;
      _guardInputHeld = false;
      _enemyHeavy = false;
      _enemySpecial = false;
      _enemyDanger = false;
      _pendingAttack1.clear();
      _pendingAttack2.clear();
      _performedParry = false;
      _performedCombo = false;
      _performedSpecial = false;
      _activeCombatMs = 0;
      _specialTimeouts = 0;
      _journalRecorded = false;
      _tookDamage = false;
      _intro = true;
      _introReady = true;
    });

    // After the draw, not before: this is what tells Unity which character to
    // swap in and how far its weapon goes.
    _resetScene();
    sendToUnity('enemy', 'Command', 'freeze');
  }

  // ------------------------------------------------------------------- build

  String? _hintFor(BattleAction action) {
    if (action == BattleAction.defend && _enemySpecial) {
      return _tr ? 'MOR: GARDI TUT' : 'PURPLE: HOLD GUARD';
    }
    if (action == BattleAction.defend && _enemyDanger) {
      return _tr ? 'KIRMIZI: GARD' : 'RED: GUARD';
    }
    if (action == BattleAction.defend && _engine.enemyWindingUp) {
      return _tr ? 'SARI: HAZIRLAN' : 'YELLOW: READY';
    }
    switch (_engine.refusalFor(action)) {
      case RtRefusal.outOfRange:
        return 'YAKLAŞ';
      case RtRefusal.airborne:
        return 'HAVADA';
      case RtRefusal.noStamina:
        return 'NEFES YOK';
      case RtRefusal.recovering:
        return 'AÇIKTA';
      // Energy is already shown as pips under the button, and cooldown as the
      // ring around it — a word for either would be saying it twice.
      case null:
      case RtRefusal.noEnergy:
      case RtRefusal.cooldown:
      case RtRefusal.stunned:
      case RtRefusal.over:
        return null;
    }
  }

  double _readyFor(BattleAction action) {
    switch (action) {
      case BattleAction.attack:
        return _engine.attackReady;
      case BattleAction.defend:
        return _engine.guardReady;
      case BattleAction.special:
        return _engine.specialReady;
    }
  }

  bool _actionEnabled(BattleAction action) {
    final refusal = _engine.refusalFor(action);
    return refusal == null ||
        refusal == RtRefusal.cooldown ||
        refusal == RtRefusal.recovering;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_exitBattle());
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(child: _unityView),
            const Positioned.fill(child: CombatAtmosphere(overlay: true)),

            // The tell. Sits above the fight but below the controls so it can
            // never eat a press.
            Positioned.fill(
              child: WarningVignette(
                active: _engine.enemyWindingUp,
                heavy: _enemyHeavy,
                special: _enemySpecial,
                danger: _enemyDanger,
              ),
            ),

            // Impact wash. Above the vignette so a hit still registers while
            // the next swing is already being telegraphed.
            Positioned.fill(
              child: ImpactFlash(colour: _flashColour, strength: _flash),
            ),

            if (_specialVisual != null)
              Positioned.fill(
                child: _SpecialAbilityFlash(
                  key: ValueKey(_specialVisualSerial),
                  ability: _specialVisual!,
                ),
              ),

            // The stick owns the bottom-left quadrant and is invisible until a
            // thumb lands in it. Kept clear of the top strip so the health bars
            // and the close button stay tappable.
            if (!_intro)
              Positioned(
                left: 0,
                top: 96,
                bottom: 0,
                width: size.width * 0.46,
                child: HiddenJoystick(onDirection: _setWalk, onJump: _jump),
              ),

            SafeArea(
              child: Stack(
                children: [
                  Positioned(
                    top: 6,
                    left: 12,
                    right: 52,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: HealthBar(
                            name: _player.name,
                            hp: _engine.playerHp,
                            maxHp: _player.maxHp,
                            energy: _engine.playerEnergy,
                            energyMax: kRtSpecialCost,
                            color: BattleColors.player,
                            mirrored: false,
                            guarding: _engine.isGuarding,
                            stamina: _engine.staminaFraction,
                            staminaBroken: _breakFlash,
                            portrait: widget.avatarBytes,
                            portraitColour: CombatStyle.masteryAccent(
                              widget.masteryLevel,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 56,
                          child: Center(
                            child: LevelBadge(level: _stage.opponentLevel),
                          ),
                        ),
                        Expanded(
                          child: HealthBar(
                            name: _enemy.name,
                            hp: _engine.enemyHp,
                            maxHp: _enemy.maxHp,
                            energy: _engine.enemyEnergy,
                            energyMax: kRtSpecialCost,
                            color: BattleColors.enemy,
                            mirrored: true,
                            guarding: _engine.enemyGuarding,
                          ),
                        ),
                      ],
                    ),
                  ),

                  Positioned(
                    top: 78,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: CallOut(text: _callOut, color: _callOutColor),
                    ),
                  ),

                  if (!_intro)
                    Positioned(
                      right: 14,
                      bottom: 14,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          // Guard is a HOLD, and the first moments of the hold are
                          // the parry window -- press it as the blow lands, not
                          // before.
                          ActionButton(
                            icon: _engine.isParryWindow
                                ? Icons.shield_moon
                                : Icons.shield,
                            ready: _readyFor(BattleAction.defend),
                            enabled:
                                _engine.refusalFor(BattleAction.defend) ==
                                    null ||
                                _engine.refusalFor(BattleAction.defend) ==
                                    RtRefusal.recovering,
                            onPressed: _holdGuard,
                            onReleased: _releaseGuard,
                            held: _engine.isGuarding,
                            hint: _hintFor(BattleAction.defend),
                            attention: _engine.enemyWindingUp,
                            accent: _enemySpecial
                                ? BattleColors.chain
                                : _enemyDanger
                                ? BattleColors.enemy
                                : _engine.enemyWindingUp
                                ? BattleColors.warning
                                : _engine.isParryWindow
                                ? BattleColors.parry
                                : BattleColors.energy,
                            diameter: 58,
                          ),
                          const SizedBox(width: 12),
                          ActionButton(
                            icon: _abilityIcon(_engine.playerAbility),
                            ready: _readyFor(BattleAction.special),
                            enabled: _actionEnabled(BattleAction.special),
                            onPressed: () => _act(BattleAction.special),
                            hint: _hintFor(BattleAction.special),
                            accent: _engine.guardCharge
                                ? BattleColors.parry
                                : BattleColors.warning,
                            diameter: 58,
                            pips: kRtSpecialCost,
                            pipsFilled: _engine.playerEnergy,
                          ),
                          const SizedBox(width: 12),
                          // Attack is the one you reach for most, so it is the
                          // biggest target and sits furthest into the corner.
                          ActionButton(
                            icon: Icons.sports_mma,
                            ready: _readyFor(BattleAction.attack),
                            enabled: _actionEnabled(BattleAction.attack),
                            onPressed: () => _act(BattleAction.attack),
                            hint: _hintFor(BattleAction.attack),
                            // The chain window, shown on the button rather than
                            // on the fighter: it opens the instant the first
                            // swing is thrown, while that swing is still
                            // travelling, so there is nothing to read yet on the
                            // other side of the screen.
                            accent: _engine.chainReady
                                ? BattleColors.chain
                                : BattleColors.player,
                            diameter: 76,
                          ),
                        ],
                      ),
                    ),

                  Positioned(
                    top: 0,
                    right: 0,
                    child: IconButton(
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: () => _exitBattle(),
                    ),
                  ),
                ],
              ),
            ),

            if (_showOutcome)
              Positioned.fill(
                child: OutcomeCard(
                  victory: _engine.winnerId == _player.id,
                  perfect: _engine.winnerId == _player.id && !_tookDamage,
                  rematchLabel: _engine.winnerId == _player.id
                      ? 'SONRAKİ RAKİP'
                      : 'TEKRAR DENE',
                  subtitle: _engine.winnerId == _player.id
                      ? 'SV. ${_stage.opponentLevel} RAKİP YENİLDİ'
                      : 'RAKİP SEVİYESİ ${_stage.opponentLevel}',
                  rewardXp: widget.rewardXp,
                  onRematch: _rematch,
                  onMap: () => _exitBattle(),
                  onLeave: () => _exitBattle(BattleExitAction.characters),
                ),
              ),
            // Last in the stack, so it sits over the HUD as well as the fight.
            //
            // Held back until Unity has announced itself. The card is a one
            // second animation that used to start the moment the page opened,
            // which is while the platform view is still being created — it
            // played out against a black screen and was over before there was
            // a fight to introduce. [_introReady] is set either by Unity's
            // hello or by a timeout, so a scene that never loads cannot leave
            // the player staring at a frozen intro.
            if (_intro && _introReady)
              Positioned.fill(
                child: FightIntro(
                  onDone: _endIntro,
                  roundText: 'RAKİP SV. ${_stage.opponentLevel}',
                  subtitle: _stage.rank == BattleStageRank.boss
                      ? 'BOSS • ${_enemy.name}'
                      : _stage.chapterName,
                  boss: _stage.rank == BattleStageRank.boss,
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: _introReady && !_exiting,
                child: AnimatedOpacity(
                  opacity: !_introReady || _exiting ? 1 : 0,
                  duration: Duration(
                    milliseconds: MediaQuery.disableAnimationsOf(context)
                        ? 0
                        : 400,
                  ),
                  child: EncounterCover(
                    theme: _stage.theme,
                    title: _exiting
                        ? (_engine.isOver && _engine.winnerId == _player.id
                              ? 'ZAFER'
                              : 'KEŞFE DÖNÜŞ')
                        : '${_player.name}  /  ${_enemy.name}',
                    subtitle: _exiting
                        ? 'Yolculuk devam ediyor'
                        : _loadingSlow
                        ? 'Arena yüklemesi uzadı. İstersen haritaya dönebilirsin.'
                        : 'Karşılaşma hazırlanıyor…',
                    onBack: !_introReady && !_exiting
                        ? () => _exitBattle()
                        : null,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _abilityIcon(FighterAbility ability) => switch (ability) {
    FighterAbility.shieldBash || FighterAbility.retribution => Icons.shield,
    FighterAbility.kiFlurry => Icons.bolt,
    FighterAbility.windStep || FighterAbility.escapeLunge => Icons.air,
    FighterAbility.royalCleave => Icons.hardware,
    FighterAbility.cursedFlame => Icons.local_fire_department,
    FighterAbility.soulHarvest => Icons.nightlight_round,
    FighterAbility.spearThrow => Icons.arrow_forward,
    FighterAbility.iaiStrike => Icons.flash_on,
  };
}

class _SpecialAbilityFlash extends StatelessWidget {
  const _SpecialAbilityFlash({super.key, required this.ability});

  final FighterAbility ability;

  Color get _colour => switch (ability) {
    FighterAbility.shieldBash => const Color(0xFF8EDBFF),
    FighterAbility.kiFlurry => const Color(0xFFFFD45A),
    FighterAbility.windStep => const Color(0xFF93F2FF),
    FighterAbility.royalCleave => const Color(0xFFFF9D45),
    FighterAbility.cursedFlame => const Color(0xFFB45CFF),
    FighterAbility.retribution => const Color(0xFF72E6D1),
    FighterAbility.escapeLunge => const Color(0xFFC6F06A),
    FighterAbility.soulHarvest => const Color(0xFFC46CFF),
    FighterAbility.spearThrow => const Color(0xFF87E86B),
    FighterAbility.iaiStrike => const Color(0xFFFF5D68),
  };

  IconData get _icon => switch (ability) {
    FighterAbility.shieldBash || FighterAbility.retribution => Icons.shield,
    FighterAbility.kiFlurry => Icons.bolt,
    FighterAbility.windStep || FighterAbility.escapeLunge => Icons.air,
    FighterAbility.royalCleave => Icons.hardware,
    FighterAbility.cursedFlame => Icons.local_fire_department,
    FighterAbility.soulHarvest => Icons.brightness_2,
    FighterAbility.spearThrow => Icons.arrow_forward,
    FighterAbility.iaiStrike => Icons.flash_on,
  };

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 720),
      curve: Curves.easeOutCubic,
      builder: (context, progress, child) {
        final fade = (1 - progress).clamp(0.0, 1.0);
        return Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: .9 + progress * .7,
                    colors: [
                      _colour.withValues(alpha: .28 * fade),
                      _colour.withValues(alpha: .08 * fade),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Center(
              child: Opacity(
                opacity: fade,
                child: Transform.scale(
                  scale: .55 + progress * 1.9,
                  child: Container(
                    width: 92,
                    height: 92,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: _colour, width: 4),
                      boxShadow: [
                        BoxShadow(
                          color: _colour.withValues(alpha: .8 * fade),
                          blurRadius: 28,
                          spreadRadius: 8,
                        ),
                      ],
                    ),
                    child: Icon(_icon, color: Colors.white, size: 48),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
