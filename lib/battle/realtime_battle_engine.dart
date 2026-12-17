import 'dart:math';

import 'battle_engine.dart' show BattleAction, critChance, rollDamage;
import 'fighter.dart';
import 'ability_timing.dart';

/// Real-time fight rules.
///
/// This replaces the turn structure of [BattleEngine], not its arithmetic:
/// damage still comes from [rollDamage], so both engines share one balance
/// curve. What changes is what limits a move. In the turn-based engine the
/// limit was the turn itself; here it is time, stamina and commitment.
///
/// The engine is still free of Flutter, Unity and timers. It only advances
/// when someone calls [tick], which keeps it unit-testable: a test can drive a
/// whole fight by stepping fixed millisecond slices with a seeded [Random].
///
/// Positions live in Unity, not here. Unity owns the transforms because it is
/// the half that runs a per-frame loop; it tells the engine only whether the
/// two fighters are close enough to hit, via [inRange], and whether the player
/// is off the ground, via [playerAirborne]. The engine never learns an x
/// coordinate, which is what keeps the rules independent of how the fight is
/// drawn.
///
/// ## Why there is a stamina bar
///
/// The first version had a 600ms attack cooldown and nothing else, and it was
/// solved by mashing one button: a swing every 600ms staggered the enemy for
/// 250ms and cancelled its 400ms wind-up, so the enemy could literally never
/// complete an attack. Any pure cooldown has this failure mode — if the
/// cooldown is short enough to feel responsive it is short enough to loop, and
/// if it is long enough to stop the loop the fight feels like mud.
///
/// Stamina fixes it from the other end. A burst of three or four swings is
/// still available and still feels good, but it empties the bar and then the
/// player is committed: no attack, no jump, and a guard that breaks under one
/// blow. The cost of spamming is paid a second later, which is where the
/// interesting decision lives.

/// Energy a special costs.
///
/// Higher than the turn-based engine's, and deliberately not the same
/// constant: in real time energy accrues on a clock rather than once a turn,
/// so the same number would make specials routine.
const int kRtSpecialCost = 5;

/// Shared damage budget, lowered from .38 to .26 for longer exchanges.
/// Enemy endurance is tuned separately in the roster; player stats, saves,
/// input speed and the relative advantage of levels remain unchanged.
/// 45–60 seconds against peers is a playtest target, not a time limit.
const double kRtDamageScale = 0.26;

/// The enemy's blows are scaled by this on top of [kRtDamageScale].
///
/// Both fighters are built from the same roster table, so the enemy was never
/// statistically stronger — what made it hard was pressure. It swings on a
/// clock and never runs out of stamina, while the player pays 25 of a
/// 100-point bar per swing and cannot guard for 340ms afterwards. The enemy
/// therefore gets more swings per exchange than the player does, and the
/// damage table was written as though they got the same number.
///
/// One knob, applied to the enemy's damage only, is the honest place to
/// correct that: it leaves every fighter's stats, the defence curve and the
/// crit chance exactly as the roster set them, and says only that the side
/// with the free swings hits a little softer for them.
const double kEnemyDamageScale = 0.88;

const int kAttackCooldownMs = 520;
const int kSpecialCooldownMs = 1400;

/// The player's special button keeps one shared input, but the move behind it
/// belongs to the selected fighter. Keeping the profiles beside the combat
/// rules makes their mechanical differences testable without Unity or Flutter.
enum FighterAbility {
  shieldBash,
  kiFlurry,
  windStep,
  royalCleave,
  cursedFlame,
  retribution,
  escapeLunge,
  soulHarvest,
  spearThrow,
  iaiStrike,
}

extension FighterAbilityRules on FighterAbility {
  String get label => switch (this) {
    FighterAbility.shieldBash => 'KALKAN DARBESİ',
    FighterAbility.kiFlurry => 'Kİ SERİSİ',
    FighterAbility.windStep => 'RÜZGÂR GEÇİŞİ',
    FighterAbility.royalCleave => 'KRALİYET DARBESİ',
    FighterAbility.cursedFlame => 'LANETLİ ALEV',
    FighterAbility.retribution => 'MİSİLLEME',
    FighterAbility.escapeLunge => 'KAÇIŞ HÜCUMU',
    FighterAbility.soulHarvest => 'RUH HASADI',
    FighterAbility.spearThrow => 'MIZRAK ATIŞI',
    FighterAbility.iaiStrike => 'IAI DARBESİ',
  };

  /// Short, player-facing copy shared by character selection and combat.
  String get description => switch (this) {
    FighterAbility.shieldBash =>
      'Kalkanla ileri atılır; isabet rakibi sersemletir.',
    FighterAbility.kiFlurry => 'Peş peşe hızlı darbelerle yüksek hasar verir.',
    FighterAbility.windStep => 'Rakibin arkasına geçip menzil dışından vurur.',
    FighterAbility.royalCleave =>
      'Yukarıdan inen ağır darbe yüksek hasar verir.',
    FighterAbility.cursedFlame => 'Uzaktan lanetli alev gönderir.',
    FighterAbility.retribution =>
      'Kalkanla karşılık verir; rakibi sersemletir.',
    FighterAbility.escapeLunge => 'Geri çekilip menzil dışından hücum eder.',
    FighterAbility.soulHarvest =>
      'Tırpan darbesiyle verdiği hasarın bir kısmını cana çevirir.',
    FighterAbility.spearThrow => 'Mızrağını uzun menzilden rakibe savurur.',
    FighterAbility.iaiStrike =>
      'Ani kılıç çekişiyle garantili kritik vuruş yapar.',
  };

  String get guardBonus => switch (this) {
    FighterAbility.shieldBash => 'Kalkan darbesi 0,3 sn daha uzun sersemletir.',
    FighterAbility.kiFlurry => 'Serinin her isabeti 4 dayanıklılık kazandırır.',
    FighterAbility.windStep => 'Rüzgâr Geçişi sonrası toparlanma yarıya iner.',
    FighterAbility.royalCleave => 'Canı yarıdaki rakibe %25 ek hasar verir.',
    FighterAbility.cursedFlame => 'Alev isabette rakipten bir enerji çeker.',
    FighterAbility.retribution => 'Misilleme isabeti 16 dayanıklılık yeniler.',
    FighterAbility.escapeLunge => 'Son hücum isabeti bir enerji geri verir.',
    FighterAbility.soulHarvest => 'Can emme oranı %35’ten %55’e çıkar.',
    FighterAbility.spearThrow => 'Yakın menzil dışındaki isabet %20 güçlenir.',
    FighterAbility.iaiStrike =>
      'Kritik kesiş özel bekleme süresini 1 sn kısaltır.',
  };

  bool get requiresRange => switch (this) {
    FighterAbility.windStep ||
    FighterAbility.cursedFlame ||
    FighterAbility.escapeLunge ||
    FighterAbility.spearThrow => false,
    _ => true,
  };

  double get damageMultiplier => switch (this) {
    FighterAbility.shieldBash => 1.55,
    FighterAbility.kiFlurry => 1.95,
    FighterAbility.windStep => 1.65,
    FighterAbility.royalCleave => 2.20,
    FighterAbility.cursedFlame => 1.75,
    FighterAbility.retribution => 1.60,
    FighterAbility.escapeLunge => 1.65,
    FighterAbility.soulHarvest => 1.65,
    FighterAbility.spearThrow => 1.75,
    FighterAbility.iaiStrike => 1.80,
  };

  int get bonusStunMs => switch (this) {
    FighterAbility.shieldBash => 650,
    FighterAbility.retribution => 650,
    FighterAbility.royalCleave => 550,
    FighterAbility.kiFlurry => 440,
    FighterAbility.iaiStrike => 480,
    _ => 380,
  };

  bool get guaranteedCrit => this == FighterAbility.iaiStrike;
  double get lifeSteal => this == FighterAbility.soulHarvest ? 0.35 : 0;
}

FighterAbility abilityForStyle(String style) => switch (style) {
  'martial_hero' => FighterAbility.kiFlurry,
  'fantasy_warrior' => FighterAbility.windStep,
  'medieval_king' => FighterAbility.royalCleave,
  'evil_wizard' => FighterAbility.cursedFlame,
  'warrior' => FighterAbility.retribution,
  'adventurer' => FighterAbility.escapeLunge,
  'bringer_of_death' => FighterAbility.soulHarvest,
  'huntress' => FighterAbility.spearThrow,
  'samurai' => FighterAbility.iaiStrike,
  _ => FighterAbility.shieldBash,
};

/// After a swing the player cannot guard. This is the whiff punish: mashing
/// attack means spending most of the fight unable to defend.
const int kAttackRecoveryMs = 340;

/// ## The chain
///
/// Every fighter's pack ships two attack clips and only the first was ever
/// played, so the roster had nine unused animations and one attack that got
/// mashed. The chain spends both problems at once.
///
/// A press inside this window plays the follow-up swing instead of waiting
/// out the cooldown.
///
/// The window OPENS LATE, and that is the whole design. An earlier version
/// opened it the instant the first swing was thrown, which meant the fastest
/// possible double tap always caught it — the chain was free damage for
/// pressing twice quickly, which is the mashing this engine's stamina bar
/// exists to punish. Opening it 160ms in means the first swing has to be
/// committed before the follow-up can be bought, so the second press is a
/// beat rather than a reflex.
///
/// Both numbers are measured against the 220ms the swing takes to travel:
/// the window opens just before the first blow lands and closes about 240ms
/// after it, so the player is pressing to a rhythm they can see.
const int kChainOpensMs = 160;
const int kChainClosesMs = 460;

/// The follow-up hits harder.
const double kChainDamage = 1.3;

/// And costs a little less breath than opening a fresh swing, because the
/// body is already moving. Only a little: make it cheap enough and chaining
/// becomes the correct opening every time rather than a decision.
const double kChainStamina = 18;

/// What makes the chain a decision instead of free damage.
///
/// Nearly twice the ordinary recovery: finishing the chain leaves the player
/// unable to guard for well over half a second. This is load-bearing. The
/// engine's whole stamina design exists because the first version of this
/// fight was solved by mashing one button, and a second link that is simply
/// better than two separate swings would hand that back — the correct play
/// would be to chain every time. It is only worth it when the opening it
/// costs is one the enemy cannot punish.
const int kChainRecoveryMs = 620;

/// Stagger after being hit.
const int kHitStunMs = 250;

/// Running the bar to zero under a blow is far worse than being hit by it.
const int kGuardBreakStunMs = 900;

/// Press guard this close before a blow lands and it is a parry, not a block.
///
/// Tight on purpose: a wide window would make guard strictly better than
/// dodging, and the 400ms enemy wind-up already tells the player when to
/// press.
const int kParryWindowMs = 170;

/// A parry does not just save damage, it hands the initiative over.
const int kParryStunMs = 650;

const double kMaxStamina = 100;

/// Per second, once the pause after an action has elapsed.
const double kStaminaRegenPerSec = 22;

/// Regeneration is held off this long after every action, so back-to-back
/// swings cannot be paid for out of the regen that happens between them.
const int kStaminaRegenDelayMs = 420;

const double kAttackStamina = 25;
const double kSpecialStamina = 15;
const double kJumpStamina = 15;

/// Per second while the guard is held.
const double kGuardDrainPerSec = 12;

/// Flat cost of absorbing a blow, before the damage-scaled part.
const double kBlockStaminaCost = 16;

/// Extra stamina paid when a held guard absorbs an enemy special.
///
/// Specials remain dangerous without making the guard lie: they deal chip
/// damage and can nearly empty the bar, but a guard that is visibly up always
/// reduces the hit.
const double kSpecialBlockStaminaCost = 24;

/// Fraction of a blocked blow that still gets through.
const double kBlockDamageFactor = 0.35;

/// Below this the guard cannot be raised at all.
const double kGuardMinStamina = 10;

/// One resolved blow. The page replays these as animations and call-outs.
class RtHit {
  const RtHit({
    required this.actorId,
    required this.targetId,
    required this.damage,
    required this.crit,
    required this.blocked,
    required this.special,
    required this.dodged,
    required this.parried,
    required this.guardBroken,
    required this.targetHpAfter,
    this.chained = false,
    this.whiffed = false,
    this.finisher = false,
    this.riposte = false,
    this.reactionMs = 0,
  });

  final String actorId;
  final String targetId;
  final int damage;
  final bool crit;

  /// Absorbed by a held guard: reduced damage, paid for in stamina.
  final bool blocked;

  final bool special;

  /// The target was in the air, so the blow passed under them.
  final bool dodged;

  /// The guard went up just in time: no damage, no stamina, and the attacker
  /// is left open.
  final bool parried;

  /// This blow emptied the guard. The target is stunned wide open.
  final bool guardBroken;

  final int targetHpAfter;

  /// Follow-up link; [finisher] distinguishes the third, committed blow.
  final bool chained;

  /// The swing was thrown from too far away and met nothing. It still cost
  /// its stamina and its cooldown — that is the entire point of allowing it.
  final bool whiffed;
  final bool finisher;
  final bool riposte;
  final int reactionMs;
}

/// A player swing whose resources are committed but whose impact has not yet
/// reached the authored contact frame in Unity.
class RtPlayerSwing {
  const RtPlayerSwing({
    required this.special,
    required this.chained,
    this.comboStep = 1,
    this.riposte = false,
    this.empowered = false,
  });

  final bool special;
  final bool chained;
  final int comboStep;
  final bool riposte;
  final bool empowered;
}

/// Why an action did not happen. The UI uses this to say something useful
/// instead of swallowing the press.
enum RtRefusal {
  cooldown,
  noEnergy,
  noStamina,
  outOfRange,
  stunned,
  recovering,
  airborne,
  over,
}

class RealtimeBattleEngine {
  RealtimeBattleEngine({
    required this.player,
    required this.enemy,
    this.playerStyle = 'knight',
    this.masteryChoice,
    Random? random,
  }) : _rng = random ?? Random(),
       playerHp = player.maxHp,
       enemyHp = enemy.maxHp;

  final Fighter player;
  final Fighter enemy;
  final String playerStyle;
  final String? masteryChoice;
  final _contacts = <RtPlayerSwing, Set<int>>{};
  final Random _rng;

  FighterAbility get playerAbility => abilityForStyle(playerStyle);

  int playerHp;
  int enemyHp;
  bool _guardCharge = false;
  bool get guardCharge => _guardCharge;
  int playerEnergy = 0;
  int enemyEnergy = 0;
  int _enemyChargeMs = 0;

  double stamina = kMaxStamina;

  /// Set by the page from Unity's range reports. Both sides share one range:
  /// if the enemy can reach you, you can reach it.
  bool inRange = false;

  /// True while the player is off the ground, reported by Unity — it owns the
  /// jump arc, so it is the only side that knows when the feet land.
  bool playerAirborne = false;

  /// True while the enemy is telegraphing its next swing. Purely for the HUD;
  /// the rules do not read it.
  bool enemyWindingUp = false;

  /// True while the enemy is holding its guard, reported by Unity.
  ///
  /// The enemy could be hit at any moment for full damage while the player
  /// had a whole defensive layer to play with, so a fight was two different
  /// games depending on which side of it you were on. Giving the enemy the
  /// player's own block — a third of the damage through, no stagger — costs
  /// the player nothing they cannot answer: the player's special goes straight
  /// through an enemy guard, which is the decision the energy bar enables.
  bool enemyGuarding = false;

  /// Whether the swing the enemy is currently winding up is the heavy one.
  ///
  /// The crit used to be rolled at the moment of impact, which made it a
  /// number that appeared after the fact — nothing could be done about it and
  /// blocking was worth the same against every blow. Rolling it when the
  /// wind-up STARTS turns it into a thing the player is warned about and can
  /// answer: block it for a third of the damage, or parry it for none. That
  /// is the whole reason the guard button exists.
  bool enemyHeavyPending = false;

  /// Decided at wind-up start so the HUD and Unity can show a distinct purple
  /// tell before the special reaches its contact frame.
  bool enemySpecialPending = false;

  /// Whether the player's swing in flight is a crit. Cosmetic on this side —
  /// the swing has already been resolved by the time it is read — but the
  /// same roll, so the flash on the button is never a lie.
  bool playerSwingWasCrit = false;

  String? winnerId;
  bool get isOver => winnerId != null;

  int _attackCd = 0;
  int _specialCd = 0;
  int _recovery = 0;
  int _playerStun = 0;
  int _enemyStun = 0;
  int _regenDelay = 0;

  /// Milliseconds since the opening swing of a possible chain, or -1 when
  /// there is no chain pending. Counts UP, because the window has a start as
  /// well as an end.
  int _chainAge = -1;
  int _comboStep = 0;
  bool _normalPending = false;
  int _riposteMs = 0;

  int get _styleRecovery => switch (playerStyle) {
    'samurai' || 'martial_hero' => 250,
    'adventurer' || 'huntress' => 280,
    'bringer_of_death' || 'medieval_king' => 440,
    'evil_wizard' => 400,
    _ => kAttackRecoveryMs,
  };

  bool _guardHeld = false;
  bool _specialPending = false;

  /// Milliseconds the guard has been up. Only the first [kParryWindowMs] of it
  /// parry.
  int _guardAge = 0;

  /// Set for one frame when the guard breaks, so the page can react loudly.
  bool guardJustBroke = false;

  bool get isGuarding => _guardHeld;
  bool get isParryWindow =>
      _guardHeld &&
      _guardAge <= (playerStyle == 'samurai' ? 210 : kParryWindowMs);
  bool get isStunned => _playerStun > 0;

  /// The follow-up swing is available right now. The HUD colours the attack
  /// button on this — a timing window the player cannot see is luck, not
  /// skill.
  bool get chainReady =>
      _chainAge >= kChainOpensMs && _chainAge <= kChainClosesMs;
  bool get isRecovering => _recovery > 0;

  /// 0..1, for the rings and bars in the HUD.
  /// Full while the chain window is open, whatever the cooldown says.
  ///
  /// The ring is the button's answer to "can I press this", and during the
  /// window the answer is yes even though the cooldown from the first swing
  /// is still running. Showing an almost-empty ring on a live button would
  /// read as the HUD disagreeing with itself.
  double get attackReady => chainReady ? 1 : 1 - _attackCd / kAttackCooldownMs;
  double get specialReady => 1 - _specialCd / kSpecialCooldownMs;
  double get staminaFraction => (stamina / kMaxStamina).clamp(0.0, 1.0);

  /// The guard ring shows what the guard is worth right now: full while it can
  /// still be raised, draining as the bar does.
  double get guardReady => _guardHeld
      ? staminaFraction
      : (stamina >= kGuardMinStamina ? 1.0 : stamina / kGuardMinStamina);

  double get enemyHpFraction => (enemyHp / enemy.maxHp).clamp(0.0, 1.0);

  /// Advance [ms] of fight time. Call from a ticker.
  void tick(int ms) {
    guardJustBroke = false;
    if (isOver) return;

    _enemyChargeMs += ms;
    while (_enemyChargeMs >= 2400) {
      _enemyChargeMs -= 2400;
      enemyEnergy = min(kRtSpecialCost, enemyEnergy + 1);
    }
    _attackCd = max(0, _attackCd - ms);
    _riposteMs = max(0, _riposteMs - ms);
    _specialCd = max(0, _specialCd - ms);
    _recovery = max(0, _recovery - ms);
    _playerStun = max(0, _playerStun - ms);
    if (_chainAge >= 0) {
      _chainAge += ms;
      if (_chainAge > kChainClosesMs) _chainAge = -1;
    }
    _enemyStun = max(0, _enemyStun - ms);
    _regenDelay = max(0, _regenDelay - ms);

    final seconds = ms / 1000;

    if (_guardHeld) {
      _guardAge += ms;
      // Holding the guard is not free, so turtling has a clock on it.
      _spendStamina(kGuardDrainPerSec * seconds, breakGuard: true);
    } else if (_regenDelay == 0) {
      stamina = min(kMaxStamina, stamina + kStaminaRegenPerSec * seconds);
    }
  }

  /// Take stamina, and break the guard if that empties the bar.
  void _spendStamina(double cost, {bool breakGuard = false}) {
    stamina -= cost;
    _regenDelay = kStaminaRegenDelayMs;
    if (stamina > 0) return;

    stamina = 0;
    if (breakGuard && _guardHeld) _breakGuard();
  }

  void _breakGuard() {
    _guardHeld = false;
    _guardAge = 0;
    _playerStun = kGuardBreakStunMs;
    guardJustBroke = true;
  }

  /// Whether the button should be live. Kept separate from the action methods
  /// so the UI can grey a button out without attempting the move.
  RtRefusal? refusalFor(BattleAction action) {
    if (isOver) return RtRefusal.over;
    if (_playerStun > 0) return RtRefusal.stunned;
    if (_specialPending || _normalPending) return RtRefusal.recovering;

    switch (action) {
      case BattleAction.attack:
        // No air attacks: the sprite sheet has none, and letting the jump both
        // dodge and attack would make it correct to live in the air.
        if (playerAirborne) return RtRefusal.airborne;
        // The chain window is precisely the exception to the cooldown: the
        // follow-up is bought with timing instead of with the wait. Before
        // the window opens the button is simply on cooldown like any other
        // swing, which is what stops a fast double tap from catching it.
        if (!chainReady && _attackCd > 0) return RtRefusal.cooldown;
        if (stamina < (chainReady ? kChainStamina : kAttackStamina)) {
          return RtRefusal.noStamina;
        }
        // Range deliberately does NOT refuse the swing.
        //
        // A dead button is the game telling the player they are wrong before
        // they have done anything, and it made spacing unreadable: the only
        // way to learn where the reach ended was to watch a button light up.
        // Swinging at air costs the same stamina and the same cooldown as
        // swinging at a body, which is a real punishment and one the player
        // can see the cause of. The special still refuses, because it spends
        // banked energy and losing that to a misjudged step is a harsher
        // lesson than the mechanic is worth.
        return null;

      case BattleAction.special:
        if (playerAirborne) return RtRefusal.airborne;
        if (_recovery > 0) return RtRefusal.recovering;
        if (playerEnergy < kRtSpecialCost) return RtRefusal.noEnergy;
        if (_specialCd > 0) return RtRefusal.cooldown;
        if (stamina < kSpecialStamina) return RtRefusal.noStamina;
        if (playerAbility.requiresRange && !inRange) {
          return RtRefusal.outOfRange;
        }
        return null;

      case BattleAction.defend:
        if (playerAirborne) return RtRefusal.airborne;
        // The recovery after a swing is the whole reason mashing is a bad
        // idea: you cannot cover yourself while the sword is still out.
        if (_recovery > 0) return RtRefusal.recovering;
        if (stamina < kGuardMinStamina) return RtRefusal.noStamina;
        // Guarding needs no range: backing off and blocking is legitimate.
        return null;
    }
  }

  bool canUse(BattleAction action) => refusalFor(action) == null;

  /// Commit a player swing now; resolve damage later from Unity's authored
  /// contact-frame event.
  RtPlayerSwing? beginPlayerAttack({bool special = false}) {
    final action = special ? BattleAction.special : BattleAction.attack;
    if (!canUse(action)) return null;

    // Read before anything clears it: this press is the follow-up if the
    // window from the last one is open.
    final chained = !special && chainReady;
    final step = special
        ? 1
        : chained
        ? _comboStep + 1
        : 1;
    _chainAge = -1;

    // A swing drops the guard: you cannot hide behind it and hit out of it.
    releaseGuard();

    if (special) {
      _specialPending = true;
      playerEnergy -= kRtSpecialCost;
      _specialCd = (kSpecialCooldownMs * (masteryChoice == 'tempo' ? .85 : 1))
          .round();
      // A special also occupies the normal swing, or both could be chained in
      // the same instant for a burst nothing can answer.
      _attackCd = kAttackCooldownMs;
      _spendStamina(kSpecialStamina);
    } else {
      _normalPending = true;
      _attackCd = kAttackCooldownMs;
      _spendStamina(chained ? kChainStamina : kAttackStamina);
    }
    _recovery = step == 3 ? kChainRecoveryMs : _styleRecovery;

    // Contact opens the next link; the third link ends the sequence.
    _comboStep = step;
    final riposte = _riposteMs > 0;
    _riposteMs = 0;
    final empowered = special && _guardCharge;
    if (empowered) _guardCharge = false;
    final swing = RtPlayerSwing(
      empowered: empowered,
      special: special,
      chained: chained,
      comboStep: step,
      riposte: riposte,
    );
    _contacts[swing] = {};
    return swing;
  }

  /// Resolve a committed swing at the exact visual impact frame.
  RtHit? completePlayerAttack(
    RtPlayerSwing swing, {
    required bool inReach,
    int part = 1,
    int parts = 1,
  }) {
    final contacts = _contacts[swing];
    if (isOver ||
        contacts == null ||
        parts < 1 ||
        part < 1 ||
        part > parts ||
        part != contacts.length + 1 ||
        !contacts.add(part)) {
      return null;
    }
    final finalContact = part == parts;
    if (finalContact) _contacts.remove(swing);
    if (swing.special && finalContact) {
      _specialPending = false;
      _recovery =
          ((abilityTimings[playerStyle]?.recoveryMs ?? 420) *
                  (masteryChoice == 'tempo' ? .8 : 1))
              .round();
    }
    if (!swing.special) {
      _normalPending = false;
      // Start the follow-up window at visible contact, not at button press.
      _chainAge = swing.comboStep < 3 && inReach ? 0 : -1;
      _recovery = swing.comboStep == 3 ? kChainRecoveryMs : _styleRecovery;
    }
    final reaches = inReach || (swing.special && !playerAbility.requiresRange);
    final hit = reaches
        ? _resolve(
            actor: player,
            target: enemy,
            special: swing.special,
            chained: swing.chained,
            forcedCrit: swing.riposte ? true : null,
            finisher: swing.comboStep == 3,
            riposte: swing.riposte,
            empowered: swing.empowered,
            distant: !inReach,
            ability: swing.special ? playerAbility : null,
            damageWeight: 1 / parts,
            finalContact: finalContact,
          )
        : _miss(player, enemy, special: swing.special, whiffed: true);
    playerSwingWasCrit = hit?.crit ?? false;
    return hit;
  }

  /// Synchronous convenience used by rule tests and non-visual callers.
  RtHit? playerAttack({bool special = false}) {
    final swing = beginPlayerAttack(special: special);
    if (swing == null) return null;
    return completePlayerAttack(swing, inReach: inRange);
  }

  /// Release a special whose Unity animation never acknowledged its impact.
  /// Resources stay spent; only the in-flight lock is cleared.
  void cancelPendingSpecial() {
    _specialPending = false;
    _contacts.removeWhere((swing, _) => swing.special);
  }

  void cancelPlayerSequence() {
    _contacts.clear();
    _normalPending = false;
    _specialPending = false;
    _chainAge = -1;
    _comboStep = 0;
  }

  /// Raise the guard and start the parry window. Returns false if refused.
  bool raiseGuard() {
    if (!canUse(BattleAction.defend) || _guardHeld) return false;
    _guardHeld = true;
    _chainAge = -1;
    _guardAge = 0;
    return true;
  }

  /// Drop the guard. Safe to call when it is already down.
  void releaseGuard() {
    if (!_guardHeld) return;
    _guardHeld = false;
    _guardAge = 0;
    _regenDelay = kStaminaRegenDelayMs;
  }

  /// Leave the ground. Unity owns the arc; this only takes the stamina.
  bool playerJump() {
    if (isOver || playerAirborne || _playerStun > 0) return false;
    if (stamina < kJumpStamina) return false;
    releaseGuard();
    _spendStamina(kJumpStamina);
    return true;
  }

  /// Unity reports the enemy has started winding up. Decide now whether this
  /// swing is the heavy one, so the page can telegraph it while there is
  /// still time to react.
  ///
  /// Returns true for a heavy. A wind-up that gets cancelled simply leaves
  /// the flag set for the next one, which is fair: the enemy was going to
  /// throw it and got interrupted.
  bool prepEnemySwing() {
    if (isOver) return false;
    enemyHeavyPending = _rng.nextDouble() < critChance(enemy);
    enemySpecialPending = enemyEnergy >= kRtSpecialCost;
    return enemyHeavyPending;
  }

  /// Unity's AI decided to swing. The engine, not Unity, says what it costs.
  ///
  /// The enemy spends a banked special automatically — it has no UI to choose
  /// with, and holding energy it never uses would just be a wasted stat.
  ///
  /// [chained] is the follow-up of the enemy's own two-hit chain. Unity owns
  /// the decision to throw it, the same way it owns the decision to swing at
  /// all: whether there is time and distance for a second blow is a question
  /// about positions, and positions live over there. What it is worth is
  /// decided here, on the same terms the player's chain is — a third more
  /// damage, and a longer opening afterwards, which Unity applies as its own
  /// recovery.
  ///
  /// A follow-up is never a special. The enemy banks energy on a clock and
  /// would otherwise add a high-drain special as the second half of a combo
  /// the player has already committed to blocking.
  /// [inReach] is Unity's answer at the moment the swing landed, measured
  /// against the ENEMY's own weapon. Its wind-up is committed — it throws the
  /// blow whether or not the player is still there — and until now the blow
  /// connected from any distance, so stepping out of a telegraphed attack
  /// bought nothing. The comment in EnemyAI claimed it did; the code never
  /// implemented it.
  RtHit? enemyAttack({bool chained = false, bool inReach = true}) {
    if (isOver || _enemyStun > 0) return null;
    final special =
        !chained && (enemySpecialPending || enemyEnergy >= kRtSpecialCost);
    enemySpecialPending = false;
    if (special) enemyEnergy -= kRtSpecialCost;
    if (!inReach) {
      enemyHeavyPending = false;
      return _miss(enemy, player, special: special, whiffed: true);
    }
    final heavy = enemyHeavyPending;
    enemyHeavyPending = false;
    return _resolve(
      actor: enemy,
      target: player,
      special: special,
      forcedCrit: heavy,
      chained: chained,
    );
  }

  RtHit? _resolve({
    required Fighter actor,
    required Fighter target,
    required bool special,
    bool? forcedCrit,
    bool chained = false,
    bool finisher = false,
    bool riposte = false,
    bool empowered = false,
    bool distant = false,
    FighterAbility? ability,
    double damageWeight = 1,
    bool finalContact = true,
  }) {
    final actorIsPlayer = actor.id == player.id;

    if (!actorIsPlayer) {
      // A jump beats the swing outright, and costs nothing to have used.
      if (playerAirborne) {
        return _miss(actor, target, special: special, dodged: true);
      }

      // The parry: guard raised inside the window. No damage, no stamina, and
      // the attacker is left wide open — the highest-reward defensive option
      // and the one with the least margin for error.
      //
      // A special cannot be parried. Otherwise the enemy's biggest commitment
      // would be its safest, since a parried special is a free counter.
      if (isParryWindow && !special) {
        _guardCharge = true;
        playerEnergy += 2;
        _enemyStun = kParryStunMs;
        _riposteMs = 720;
        releaseGuard();
        return _miss(actor, target, special: special, parried: true);
      }
    }

    // Enemy specials can be blocked but not parried. Player specials still
    // punch through an enemy guard, preserving their role as the answer to a
    // defensive opponent.
    final guarded = actorIsPlayer ? enemyGuarding : _guardHeld;
    final blocked = guarded && (!actorIsPlayer || !special);

    // [forcedCrit] is the roll the telegraph already promised. Rolling again
    // here would let the warning and the blow disagree.
    final crit =
        forcedCrit ??
        (ability?.guaranteedCrit == true ||
            _rng.nextDouble() < critChance(actor));
    var damage = rollDamage(actor, target, crit: crit, rng: _rng);
    if (special) {
      damage = (damage * (ability?.damageMultiplier ?? 1.8)).round();
    }
    if (empowered &&
        ability == FighterAbility.royalCleave &&
        enemyHp * 2 <= enemy.maxHp) {
      damage = (damage * 1.25).round();
    }
    if (empowered && ability == FighterAbility.spearThrow && distant) {
      damage = (damage * 1.2).round();
    }
    if (chained) damage = (damage * kChainDamage).round();
    if (finisher) damage = (damage * 1.2).round();
    damage = (damage * kRtDamageScale * damageWeight).round();
    if (!actorIsPlayer) damage = (damage * kEnemyDamageScale).round();
    if (blocked) damage = (damage * kBlockDamageFactor).round();
    damage = max(1, damage);

    var broke = false;
    if (blocked && actorIsPlayer) {
      // The enemy has no stamina bar to spend, so its block cannot break.
      // What it earns instead is energy, on the same terms the player gets
      // it: absorbing pressure is what pays for the special that answers it.
      enemyEnergy += 2;
    } else if (blocked) {
      // Energy is earned by absorbing pressure, not by tapping the button.
      playerEnergy += 2;
      // Bigger blows eat more of the bar, so chip damage is survivable but a
      // special into a guard is close to a break on its own.
      _spendStamina(
        (kBlockStaminaCost +
                damage * .5 +
                (special ? kSpecialBlockStaminaCost : 0)) *
            (masteryChoice == 'sustain' ? .85 : 1),
      );
      if (stamina <= 0 && _guardHeld) _breakGuard();
      broke = guardJustBroke;
      if (!broke) _guardCharge = true;
    }

    if (!special) {
      if (actorIsPlayer) {
        playerEnergy += 1;
      } else {
        enemyEnergy += 1;
      }
    }

    var reactionMs = blocked
        ? 0
        : max(
            finisher
                ? 520
                : riposte
                ? 450
                : kHitStunMs,
            finalContact ? (ability?.bonusStunMs ?? (special ? 380 : 0)) : 180,
          );
    if (empowered) {
      switch (ability) {
        case FighterAbility.shieldBash:
          reactionMs += 300;
        case FighterAbility.kiFlurry:
          stamina = min(kMaxStamina, stamina + 4);
        case FighterAbility.windStep:
          _recovery ~/= 2;
        case FighterAbility.cursedFlame:
          if (enemyEnergy > 0) {
            enemyEnergy--;
            playerEnergy++;
          }
        case FighterAbility.retribution:
          stamina = min(kMaxStamina, stamina + 16);
        case FighterAbility.escapeLunge:
          if (finalContact) playerEnergy++;
        case FighterAbility.iaiStrike:
          _specialCd = max(0, _specialCd - 1000);
        default:
          break;
      }
    }
    final actualDamage = min(actorIsPlayer ? enemyHp : playerHp, damage);
    final remaining = max(0, (actorIsPlayer ? enemyHp : playerHp) - damage);
    if (actorIsPlayer) {
      enemyHp = remaining;
      // A blow it blocked does not stagger it, the same rule the player
      // fights under — otherwise blocking would be strictly worse than not.
      if (!blocked) {
        _enemyStun = reactionMs;
      }
      if (ability != null && ability.lifeSteal > 0 && damage > 0) {
        playerHp = min(
          player.maxHp,
          playerHp +
              (actualDamage *
                      (ability.lifeSteal +
                          (empowered ? .20 : 0) +
                          (masteryChoice == 'sustain' ? .1 : 0)))
                  .round(),
        );
      }
    } else {
      playerHp = remaining;
      // A blocked blow does not stagger — unless it broke the guard, and then
      // the stun is already far worse.
      if (!blocked) {
        _playerStun = reactionMs;
        // Being hit breaks the chain. A combo you can finish while reeling is
        // not a commitment, and the whole point of the long recovery is that
        // the second link can be interrupted.
        _chainAge = -1;
      }
    }

    if (remaining == 0) winnerId = actorIsPlayer ? player.id : enemy.id;

    return RtHit(
      actorId: actor.id,
      targetId: target.id,
      damage: damage,
      crit: crit,
      blocked: blocked,
      special: special,
      dodged: false,
      parried: false,
      guardBroken: broke,
      targetHpAfter: remaining,
      chained: chained,
      finisher: finisher,
      riposte: riposte,
      reactionMs: reactionMs,
    );
  }

  RtHit _miss(
    Fighter actor,
    Fighter target, {
    required bool special,
    bool dodged = false,
    bool parried = false,
    bool whiffed = false,
  }) => RtHit(
    actorId: actor.id,
    targetId: target.id,
    damage: 0,
    crit: false,
    blocked: false,
    special: special,
    dodged: dodged,
    parried: parried,
    whiffed: whiffed,
    guardBroken: false,
    targetHpAfter: target.id == player.id ? playerHp : enemyHp,
  );
}
