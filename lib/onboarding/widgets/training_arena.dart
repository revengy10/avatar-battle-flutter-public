import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../battle/battle_hud.dart' show HiddenJoystick;
import '../../battle/combat_style.dart';
import '../onboarding_slide_data.dart';

/// Local practice only: never writes battle progress or consumes player items.
class TrainingArena extends StatefulWidget {
  const TrainingArena({super.key, required this.figure, this.onCompleted});
  final TutorialFigure figure;
  final VoidCallback? onCompleted;

  @override
  State<TrainingArena> createState() => _TrainingArenaState();
}

class _TrainingArenaState extends State<TrainingArena>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick)..start();
  double _time = 0, _lastTime = 0, _x = .28, _direction = 0;
  double _jumpAt = -10, _attackAt = -10, _enemyHp = 1;
  double _nextStrike = 2.5, _hitUntil = 0;
  bool _guard = false, _special = false;
  bool _guardedInDanger = false;
  bool _movedLeft = false, _movedRight = false, _jumped = false;
  bool _triedOutOfRange = false, _enteredRange = false, _landedHit = false;
  bool _rangeCompletionQueued = false;
  bool _completed = false;
  int _level = 1;
  String? _feedback;

  bool get _tr => Localizations.localeOf(context).languageCode == 'tr';
  bool get _airborne => _time - _jumpAt < .65;
  bool get _attacking => _time - _attackAt < .5;
  bool get _guardDangerNow =>
      widget.figure == TutorialFigure.guard &&
      _nextStrike - _time > 0 &&
      _nextStrike - _time <= .34;
  String _text(String tr, String en) => _tr ? tr : en;

  void _finish() {
    if (_completed) return;
    _completed = true;
    _feedback = _text('HARİKA!', 'WELL DONE!');
    Future<void>.delayed(const Duration(milliseconds: 850), () {
      if (mounted) widget.onCompleted?.call();
    });
  }

  Widget _movementStep(String key, String tr, String en, bool done) =>
      Container(
        key: ValueKey(key),
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xD9101820),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: done ? Colors.greenAccent : const Color(0x66FFFFFF),
          ),
        ),
        child: Row(
          children: [
            Icon(
              done ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 15,
              color: done ? Colors.greenAccent : Colors.white70,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _text(tr, en),
                style: TextStyle(
                  color: done ? Colors.greenAccent : Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );

  Widget? _lessonTasks() => switch (widget.figure) {
    TutorialFigure.move => Column(
      children: [
        _movementStep(
          'movement-step-right',
          'Sağa yürü',
          'Move right',
          _movedRight,
        ),
        _movementStep(
          'movement-step-left',
          'Sola yürü',
          'Move left',
          _movedLeft,
        ),
        _movementStep(
          'movement-step-jump',
          'Yukarı kaydır ve zıpla',
          'Swipe up to jump',
          _jumped,
        ),
      ],
    ),
    TutorialFigure.attack => Column(
      children: [
        _movementStep(
          'range-step-miss',
          'Uzaktan vur ve ıskayı gör',
          'Strike from afar and see the miss',
          _triedOutOfRange,
        ),
        _movementStep(
          'range-step-enter',
          'Rakibe yaklaş: MENZİL İÇİ',
          'Move closer: IN RANGE',
          _enteredRange,
        ),
        _movementStep(
          'range-step-hit',
          'Saldır ve isabet ettir',
          'Attack and land a hit',
          _landedHit,
        ),
      ],
    ),
    TutorialFigure.levels => _movementStep(
      'levels-objective',
      'HEDEF: Rakibi yen',
      'OBJECTIVE: Defeat your rival',
      _enemyHp == 0,
    ),
    TutorialFigure.guard || TutorialFigure.special => null,
  };

  void _checkMovementLesson() {
    if (widget.figure == TutorialFigure.move &&
        _movedLeft &&
        _movedRight &&
        _jumped) {
      _finish();
    }
  }

  void _checkRangeLesson() {
    if (widget.figure == TutorialFigure.attack &&
        _triedOutOfRange &&
        _enteredRange &&
        _landedHit &&
        !_rangeCompletionQueued) {
      _rangeCompletionQueued = true;
      // Let the successful strike and hit reaction play before covering the
      // arena with the completion card. Immediate completion made the strike
      // look as if it had never landed.
      Future<void>.delayed(const Duration(milliseconds: 450), () {
        if (mounted) _finish();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _ticker;
  }

  void _tick(Duration elapsed) {
    final now = elapsed.inMicroseconds / 1000000;
    final dt = (now - _lastTime).clamp(0.0, .05);
    _lastTime = now;
    if (!mounted) return;
    setState(() {
      _time += dt;
      if (!_guard && !_attacking) {
        _x = (_x + _direction * dt * .4).clamp(.12, .57);
      }
      if (widget.figure == TutorialFigure.attack &&
          !_enteredRange &&
          _x >= .42) {
        _enteredRange = true;
        _feedback = _text(
          'MENZİL İÇİ — saldırı düğmesi hazır!',
          'IN RANGE — the attack button is ready!',
        );
        _checkRangeLesson();
      }
      if (widget.figure == TutorialFigure.guard && _time >= _nextStrike) {
        _nextStrike = _time + 2.5;
        if (_guard && _guardedInDanger) {
          _finish();
        } else {
          _feedback = _guard
              ? _text(
                  'Çok erken! Rakip kırmızı olduğunda gard al.',
                  'Too early! Guard when the rival turns red.',
                )
              : _airborne
              ? _text('SIYRILDIN!', 'DODGED!')
              : _text(
                  'Darbeyi kaçırdın. Kırmızı rengi bekle.',
                  'You missed the timing. Wait for red.',
                );
        }
        _guardedInDanger = false;
      }
    });
  }

  void _jump() {
    if (_airborne || _guard || _attacking) return;
    setState(() {
      _jumpAt = _time;
      _jumped = true;
      _feedback = _text(
        'SIÇRADIN — darbelerden kaçın!',
        'JUMP — dodge incoming hits!',
      );
      _checkMovementLesson();
    });
  }

  void _attack(bool special) {
    if (_attacking || _airborne || _guard || _enemyHp == 0) return;
    setState(() {
      _attackAt = _time;
      _special = special;
      if (_x < .42 && !special) {
        if (widget.figure == TutorialFigure.attack) {
          _triedOutOfRange = true;
          _checkRangeLesson();
        }
        _feedback = _text(
          'ISKA — MENZİL DIŞI. Şimdi rakibe yaklaş.',
          'MISS — OUT OF RANGE. Now move closer.',
        );
        return;
      }
      _enemyHp = math.max(0, _enemyHp - (special ? .5 : .25));
      _hitUntil = _time + .45;
      _feedback = special
          ? _text('ÖZEL SALDIRI!', 'SPECIAL ATTACK!')
          : _text('İSABET!', 'HIT!');
      if (widget.figure == TutorialFigure.attack && !special) {
        _landedHit = true;
        _checkRangeLesson();
      } else if (widget.figure == TutorialFigure.special && special) {
        _finish();
      }
      if (_enemyHp == 0) {
        _level = math.min(10, _level + 1);
        if (widget.figure == TutorialFigure.levels) {
          _finish();
        } else if (!_completed) {
          _feedback = _text(
            'KAZANDIN! Sıradaki seviye: $_level',
            'VICTORY! Next level: $_level',
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hint = switch (widget.figure) {
      TutorialFigure.move => _text(
        'Sol alanı sürükle · Yukarı kaydır ve zıpla',
        'Drag the left area · Swipe up to jump',
      ),
      TutorialFigure.attack => _text(
        'Önce uzaktan vur · Sonra yaklaş ve isabet ettir',
        'Strike from afar · Then move closer and land a hit',
      ),
      TutorialFigure.guard => _text(
        'Sarı: hazırlan · Kırmızı: kalkanı basılı tut',
        'Yellow: get ready · Red: hold the shield',
      ),
      TutorialFigure.special => _text(
        'Alev düğmesine dokun: özel saldırıyı dene',
        'Tap the flame to try a special attack',
      ),
      TutorialFigure.levels => _text(
        'Rakibi yen, sıradaki seviyeyi aç',
        'Defeat your rival to unlock the next level',
      ),
    };
    return Column(
      children: [
        AspectRatio(
          key: const ValueKey('training-arena'),
          aspectRatio: 1.5,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth, h = constraints.maxHeight;
                final jump = _airborne
                    ? math.sin((_time - _jumpAt) / .65 * math.pi) * h * .22
                    : 0.0;
                final heroAction = _airborne
                    ? 'nomad_jump'
                    : _guard
                    ? 'nomad_guard'
                    : _attacking
                    ? 'nomad_attack'
                    : _direction != 0 && !_guard
                    ? 'adventurer_run'
                    : 'nomad_idle';
                final count = heroAction == 'nomad_attack'
                    ? 5
                    : heroAction == 'nomad_guard'
                    ? 1
                    : heroAction == 'adventurer_run'
                    ? 6
                    : 4;
                final frame = _attacking
                    ? ((_time - _attackAt) * 10).floor().clamp(0, 4)
                    : (_time * 10).floor() % count;
                final warning =
                    widget.figure == TutorialFigure.guard &&
                    _nextStrike - _time < .65;
                final danger = _guardDangerNow;
                final enemySwing =
                    widget.figure == TutorialFigure.guard &&
                    (warning || _nextStrike - _time > 2.25);
                final inTrainingRange = _x >= .42;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: Image.asset(
                        'assets/arena/temple-night.png',
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      top: 12,
                      left: 12,
                      right: 12,
                      child: Row(
                        children: [
                          const Expanded(
                            child: LinearProgressIndicator(
                              value: 1,
                              color: Colors.tealAccent,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              '$_level / 10',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                          Expanded(
                            child: LinearProgressIndicator(
                              value: _enemyHp,
                              color: Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: w * _x - h * .24,
                      bottom: h * .31 + jump,
                      child: _Sheet(
                        asset: heroAction,
                        count: count,
                        frame: frame,
                        cellWidth: 50,
                        cellHeight: 37,
                        width: h * .48,
                      ),
                    ),
                    if (widget.figure == TutorialFigure.attack)
                      Positioned(
                        left: w * .42,
                        top: h * .28,
                        bottom: h * .24,
                        child: Container(
                          width: 2,
                          color:
                              (inTrainingRange
                                      ? Colors.greenAccent
                                      : Colors.redAccent)
                                  .withValues(alpha: .8),
                        ),
                      ),
                    Positioned(
                      left: w * .72 - h * .40,
                      bottom: h * .29,
                      child: ColorFiltered(
                        colorFilter: ColorFilter.mode(
                          danger
                              ? Colors.redAccent
                              : warning
                              ? Colors.amberAccent
                              : Colors.white,
                          BlendMode.modulate,
                        ),
                        child: Transform.flip(
                          flipX: true,
                          child: _Sheet(
                            asset: _hitUntil > _time
                                ? 'king_hit'
                                : enemySwing
                                ? 'king_attack'
                                : 'king_idle',
                            count: _hitUntil > _time || enemySwing ? 4 : 8,
                            frame: (_time * 8).floor(),
                            cellWidth: 160,
                            cellHeight: 111,
                            width: h * .8,
                          ),
                        ),
                      ),
                    ),
                    if (_guard)
                      Positioned(
                        left: w * _x - 22,
                        bottom: h * .36,
                        child: const Icon(
                          Icons.shield,
                          color: Colors.lightBlueAccent,
                          size: 44,
                        ),
                      ),
                    if (_attacking && _special)
                      Positioned(
                        left: w * .48,
                        bottom: h * .37,
                        child: const Icon(
                          Icons.local_fire_department,
                          color: Colors.amber,
                          size: 48,
                        ),
                      ),
                    if (warning)
                      Positioned(
                        top: h * .18,
                        left: 12,
                        right: 12,
                        child: Text(
                          danger
                              ? _text('KIRMIZI — GARD AL!', 'RED — GUARD!')
                              : _text('SARI — HAZIRLAN', 'YELLOW — GET READY'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: danger ? Colors.redAccent : Colors.amber,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    if (widget.figure == TutorialFigure.attack)
                      Positioned(
                        top: h * .48,
                        left: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xDD101820),
                            border: Border.all(
                              color: inTrainingRange
                                  ? Colors.greenAccent
                                  : Colors.redAccent,
                            ),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            inTrainingRange
                                ? _text('MENZİL İÇİ', 'IN RANGE')
                                : _text('MENZİL DIŞI', 'OUT OF RANGE'),
                            style: TextStyle(
                              color: inTrainingRange
                                  ? Colors.greenAccent
                                  : Colors.redAccent,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      key: const ValueKey('training-movement-area'),
                      left: 0,
                      top: h * .15,
                      bottom: 0,
                      width: w * .5,
                      child: HiddenJoystick(
                        radius: 40,
                        onDirection: (value) {
                          setState(() {
                            _direction = value;
                            if (value != 0) {
                              if (value < 0) _movedLeft = true;
                              if (value > 0) _movedRight = true;
                              _feedback = _text(
                                'HAREKET EDİYORSUN',
                                'YOU ARE MOVING',
                              );
                              _checkMovementLesson();
                            }
                          });
                        },
                        onJump: _jump,
                      ),
                    ),
                    Positioned(
                      key: const ValueKey('training-controls'),
                      right: 6,
                      bottom: 8,
                      child: Row(
                        children: [
                          Semantics(
                            label: _text('Blok: basılı tut', 'Block: hold'),
                            button: true,
                            child: Listener(
                              key: const ValueKey('training-guard'),
                              onPointerDown: (_) => setState(() {
                                _guard = true;
                                if (_guardDangerNow) {
                                  _guardedInDanger = true;
                                } else if (widget.figure ==
                                    TutorialFigure.guard) {
                                  _feedback = _text(
                                    'Sarıyken bekle; kırmızı olduğunda tekrar bas.',
                                    'Wait on yellow; press again when it turns red.',
                                  );
                                }
                              }),
                              onPointerUp: (_) =>
                                  setState(() => _guard = false),
                              onPointerCancel: (_) =>
                                  setState(() => _guard = false),
                              child: _control(
                                Icons.shield,
                                _guard ? Colors.lightBlueAccent : Colors.white,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('training-special'),
                            tooltip: _text('Özel saldırı', 'Special attack'),
                            onPressed: () => _attack(true),
                            icon: _control(
                              Icons.local_fire_department,
                              Colors.amber,
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('training-attack'),
                            tooltip: _text('Saldır', 'Attack'),
                            onPressed: () => _attack(false),
                            icon: _control(
                              Icons.sports_mma,
                              widget.figure == TutorialFigure.attack &&
                                      !inTrainingRange
                                  ? Colors.orangeAccent
                                  : CombatStyle.gold,
                              emphasized:
                                  widget.figure == TutorialFigure.attack &&
                                  !inTrainingRange,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_enemyHp == 0)
                      Positioned(
                        top: h * .24,
                        left: 12,
                        right: 12,
                        child: Center(
                          child: FilledButton(
                            onPressed: () => setState(() {
                              _enemyHp = 1;
                              _feedback = null;
                            }),
                            child: Text(_text('Tekrar dene', 'Try again')),
                          ),
                        ),
                      ),
                    if (_completed)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Container(
                            key: const ValueKey('training-success'),
                            color: const Color(0x66000000),
                            alignment: Alignment.center,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 26,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xEE101820),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Colors.greenAccent,
                                  width: 2,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x9900E5A8),
                                    blurRadius: 18,
                                  ),
                                ],
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.check_circle,
                                      color: Colors.greenAccent,
                                      size: 30,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      _text('HARİKA!', 'WELL DONE!'),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 26,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 1.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        if (_lessonTasks() case final tasks?) ...[
          const SizedBox(height: 10),
          IgnorePointer(child: tasks),
        ],
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            _completed ? hint : _feedback ?? hint,
            textAlign: TextAlign.center,
            style: const TextStyle(color: CombatStyle.gold, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _control(IconData icon, Color color, {bool emphasized = false}) =>
      Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: emphasized
              ? color.withValues(alpha: .24)
              : const Color(0xDD101820),
          shape: BoxShape.circle,
          border: Border.all(color: color, width: emphasized ? 2.5 : 1),
          boxShadow: emphasized
              ? [BoxShadow(color: color.withValues(alpha: .45), blurRadius: 10)]
              : null,
        ),
        child: Icon(icon, color: color, size: 24),
      );
}

/// Whole sprite cells preserve the source pivot while frames change.
class _Sheet extends StatelessWidget {
  const _Sheet({
    required this.asset,
    required this.count,
    required this.frame,
    required this.cellWidth,
    required this.cellHeight,
    required this.width,
  });
  final String asset;
  final int count, frame;
  final double cellWidth, cellHeight, width;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: SizedBox(
      width: width,
      height: width * cellHeight / cellWidth,
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: width * count,
        maxWidth: width * count,
        child: Transform.translate(
          offset: Offset(-(frame % count) * width, 0),
          child: Image.asset(
            'assets/onboarding/fighters/$asset.png',
            width: width * count,
            height: width * cellHeight / cellWidth,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.none,
            gaplessPlayback: true,
          ),
        ),
      ),
    ),
  );
}
