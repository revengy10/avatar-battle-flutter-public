import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'battle_ladder.dart';
import 'combat_style.dart';
import 'world_coordinates.dart';
import 'world_terrain.dart';
import 'world_navigation.dart';
import 'world_fighter.dart';
import 'world_sites_painter.dart';
import 'battle_preferences.dart';

/// Viewport-sized scene: pan changes world coordinates, never canvas bounds.
class ExplorationMap extends StatefulWidget {
  const ExplorationMap({
    super.key,
    required this.seed,
    required this.focusId,
    required this.focusToken,
    required this.stageFor,
    required this.nodeBuilder,
    required this.fighter,
    this.initialPosition,
    this.discovered = const {},
    this.active = true,
    this.playerLevel = 1,
    this.legacyEncounterLimit = 0,
    this.completedSites = const {},
    this.onTerritoryChanged,
    required this.onCheckpoint,
    required this.onMovementChanged,
  });
  final int seed, focusId, focusToken;
  final BattleStage Function(int) stageFor;
  final Widget Function(BattleStage) nodeBuilder;
  final String fighter;
  final Offset? initialPosition;
  final Set<int> discovered;
  final bool active;
  final int playerLevel;
  final int legacyEncounterLimit;
  final Set<int> completedSites;
  final ValueChanged<int?>? onTerritoryChanged;
  final void Function(Offset, Set<int>) onCheckpoint;
  final VoidCallback onMovementChanged;
  @override
  State<ExplorationMap> createState() => ExplorationMapState();
}

class ExplorationMapState extends State<ExplorationMap>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  Offset _center = Offset.zero;
  final _touches = <int, Offset>{};
  Offset _steering = Offset.zero;
  double _pinchDistance = 1;
  double _scale = .85, _gestureScale = .85;
  int _focused = -1;
  // Preserve every encounter ID while giving each rival room to breathe.
  static const cellSize = 440.0;
  final _stages = <int, BattleStage>{};
  final _nodes = <int, Widget>{};
  BattleStage _stage(int id) =>
      _stages.putIfAbsent(id, () => widget.stageFor(id));

  final _points = <int, Offset>{};
  late Offset _position;
  late WorldNavigation _navigation;
  late final Set<int> _discovered;
  late final Ticker _ticker;
  Duration? _lastTick;
  List<Offset> _route = [];
  int _routeIndex = 0, _request = 0;
  double _time = 0, _saveTime = 0;
  bool _planning = false, _left = false, _follow = true, _foreground = true;
  int? _nearbyTerritory;
  String? _message;
  late final AnimationController _encounter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  Offset _beforeEncounter = Offset.zero, _encounterTarget = Offset.zero;
  double _beforeScale = .85;

  Future<void> enterEncounter(int id) async {
    _beforeEncounter = _center;
    _beforeScale = _scale;
    _encounterTarget = (_position + _point(id)) / 2;
    _encounter.duration = Duration(
      milliseconds:
          (MediaQuery.disableAnimationsOf(context) ||
              BattlePreferences.instance.reducedMotion)
          ? 0
          : 650,
    );
    try {
      await _encounter.forward(from: 0).orCancel;
    } on TickerCanceled {
      /* Route was disposed during transition. */
    }
  }

  Future<void> leaveEncounter() async {
    try {
      await _encounter.reverse().orCancel;
    } on TickerCanceled {
      /* Route was disposed during transition. */
    }
  }

  bool get moving =>
      _steering != Offset.zero || _planning || _routeIndex < _route.length;
  bool isNear(int id) =>
      (_point(id) - _position).distance <= WorldNavigation.encounterReach;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _encounter.addListener(() {
      if (!mounted) return;
      final t = Curves.easeInOutCubic.transform(_encounter.value);
      setState(() {
        _center = Offset.lerp(_beforeEncounter, _encounterTarget, t)!;
        _scale = _beforeScale;
      });
    });
    _navigation = WorldNavigation(
      widget.seed,
      _point,
      legacyEncounterLimit: widget.legacyEncounterLimit,
      openedPassages: widget.completedSites,
    );
    final initial =
        widget.initialPosition ?? _point(widget.focusId) + const Offset(0, 80);
    _position = _navigation.nearestWalkable(initial) ?? _point(widget.focusId);
    _discovered = {...widget.discovered};
    _discover();
    _nearbyTerritory = _closestTerritory();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onTerritoryChanged?.call(_nearbyTerritory);
    });
    _ticker = createTicker(_tick)..start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _lastTick = null;
    if (!_foreground) {
      _touches.clear();
      stop();
    }
    if (!_foreground) widget.onCheckpoint(_position, Set.of(_discovered));
  }

  void _discover() {
    final cx = (_position.dx / cellSize).round(),
        cy = (_position.dy / cellSize).round();
    for (var y = cy - 2; y <= cy + 2; y++) {
      for (var x = cx - 2; x <= cx + 2; x++) {
        final id = encounterAt(x, y);
        if ((_point(id) - _position).distance < 650) _discovered.add(id);
      }
    }
  }

  void _tick(Duration elapsed) {
    final previous = _lastTick;
    _lastTick = elapsed;
    if (previous == null ||
        !widget.active ||
        !_foreground ||
        (_steering == Offset.zero && _routeIndex >= _route.length)) {
      return;
    }
    final dt = ((elapsed - previous).inMicroseconds / 1000000).clamp(0.0, .05);
    setState(() {
      _time += dt;
      _saveTime += dt;
      var distance = 145 * dt;
      if (_steering != Offset.zero) {
        final delta = _steering * distance;
        final next = _position + delta;
        if (_navigation.walkable(next)) {
          _position = next;
        } else {
          final horizontal = _position + Offset(delta.dx, 0);
          final vertical = _position + Offset(0, delta.dy);
          if (_navigation.walkable(horizontal)) {
            _position = horizontal;
          } else if (_navigation.walkable(vertical)) {
            _position = vertical;
          }
        }
        if (delta.dx.abs() > .01) _left = delta.dx < 0;
        distance = 0;
      }
      while (distance > 0 && _routeIndex < _route.length) {
        final delta = _route[_routeIndex] - _position;
        if (delta.dx.abs() > .1) _left = delta.dx < 0;
        if (delta.distance <= distance) {
          _position = _route[_routeIndex++];
          distance -= delta.distance;
        } else {
          _position += delta / delta.distance * distance;
          distance = 0;
        }
      }
      if (_follow) _center = _position;
      _discover();
    });
    final nearby = _closestTerritory();
    if (nearby != _nearbyTerritory) {
      _nearbyTerritory = nearby;
      widget.onTerritoryChanged?.call(nearby);
    }
    if (_saveTime > 8 || !moving) {
      _saveTime = 0;
      widget.onCheckpoint(_position, Set.of(_discovered));
      widget.onMovementChanged();
    }
  }

  void _updateSteering(Offset middle) {
    final wasMoving = moving;
    _steering = Offset.zero;
    if (widget.active && _touches.length == 1) {
      final delta = _touches.values.first - middle;
      if (delta.distance > 20) _steering = delta / delta.distance;
      _follow = true;
      _center = _position;
    }
    if (wasMoving != moving) widget.onMovementChanged();
  }

  void stop() {
    final wasMoving = moving;
    _steering = Offset.zero;
    _request++;
    _route = [];
    _routeIndex = 0;
    _planning = false;
    widget.onCheckpoint(_position, Set.of(_discovered));
    if (mounted) setState(() {});
    if (wasMoving) widget.onMovementChanged();
  }

  @override
  void didUpdateWidget(covariant ExplorationMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    _stages.clear();
    _nodes.clear();
    if (!widget.active && oldWidget.active) {
      _touches.clear();
      _steering = Offset.zero;
      _request++;
      _route = [];
      _routeIndex = 0;
      _planning = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onCheckpoint(_position, Set.of(_discovered));
      });
    }
    if (oldWidget.completedSites != widget.completedSites) {
      _navigation = WorldNavigation(
        widget.seed,
        _point,
        legacyEncounterLimit: widget.legacyEncounterLimit,
        openedPassages: widget.completedSites,
      );
    }
  }

  Set<int> _territoriesAtPosition() {
    final cx = (_position.dx / cellSize).round();
    final cy = (_position.dy / cellSize).round();
    return {
      for (var y = cy - 1; y <= cy + 1; y++)
        for (var x = cx - 1; x <= cx + 1; x++)
          if (isNear(encounterAt(x, y))) encounterAt(x, y),
    };
  }

  int? _closestTerritory() {
    // Keep the current card until the player has actually left its territory.
    if (_nearbyTerritory != null && isNear(_nearbyTerritory!)) {
      return _nearbyTerritory;
    }
    final territories = _territoriesAtPosition().toList()
      ..sort(
        (a, b) => (_point(a) - _position).distanceSquared.compareTo(
          (_point(b) - _position).distanceSquared,
        ),
      );
    return territories.firstOrNull;
  }

  Future<void> walkToEncounter(int id) => walkTo(
    _navigation.nearestWalkable(_point(id) + const Offset(0, 80)) ?? _point(id),
  );

  Future<void> walkTo(Offset destination) async {
    if (!widget.active) return;
    if (!_navigation.walkable(destination)) {
      stop();
      setState(
        () => _message = 'Burası geçilemez. Açık zemine veya köprüye dokun.',
      );
      widget.onMovementChanged();
      return;
    }
    final request = ++_request;
    setState(() {
      _planning = true;
      _route = [];
      _routeIndex = 0;
      _message = null;
    });
    widget.onMovementChanged();
    List<Offset> route;
    try {
      route = await compute(findWorldRoute, (
        widget.seed,
        _position,
        destination,
        widget.legacyEncounterLimit,
        widget.completedSites,
      ));
    } catch (_) {
      route = [];
    }
    if (!mounted || request != _request) return;
    setState(() {
      _planning = false;
      _route = route;
      _follow = true;
      if (route.isEmpty) {
        _message = 'Buraya ulaşılamıyor. Daha yakın bir yol seç.';
      }
    });
    widget.onMovementChanged();
  }

  @override
  void dispose() {
    _encounter.dispose();
    _request++;
    _ticker.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Offset _point(int id) {
    // Bound the geometry cache for arbitrarily long exploration sessions.
    if (_points.length > 2000) _points.clear();
    return _points.putIfAbsent(id, () => worldEncounterPoint(widget.seed, id));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final middle = box.biggest.center(Offset.zero);
      if (_focused != widget.focusToken) {
        _focused = widget.focusToken;
        _center = _position;
        _follow = true;
      }
      final view = Rect.fromCenter(
        center: _center,
        width: box.maxWidth / _scale,
        height: box.maxHeight / _scale,
      );
      final visible = view.inflate(cellSize);
      final ids = <int>[
        for (
          var y = (visible.top / cellSize).floor();
          y <= (visible.bottom / cellSize).ceil();
          y++
        )
          for (
            var x = (visible.left / cellSize).floor();
            x <= (visible.right / cellSize).ceil();
            x++
          )
            encounterAt(x, y),
      ];
      if (_stages.length > 160) {
        final visibleIds = ids.toSet();
        _stages.removeWhere((id, _) => !visibleIds.contains(id));
        _nodes.removeWhere((id, _) => !visibleIds.contains(id));
      }
      final discoveredPoints = [
        for (final id in ids)
          if (_discovered.contains(id)) _point(id),
      ];
      final territories = [
        for (final id in ids)
          if (_discovered.contains(id))
            (_point(id), _stage(id).isDangerous(widget.playerLevel)),
      ];
      final territoryPainter = _Territories(view, _scale, territories);
      final explorationOverlay = _ExplorationOverlay(
        view,
        _scale,
        _position,
        discoveredPoints,
        _route.skip(_routeIndex).toList(),
      );
      return ClipRect(
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: Listener(
                key: const ValueKey('exploration-map'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) {
                  if (e.localPosition.dx > box.maxWidth - 64 &&
                      e.localPosition.dy > box.maxHeight - 130) {
                    return;
                  }
                  if (_planning || _routeIndex < _route.length) stop();
                  _touches[e.pointer] = e.localPosition;
                  if (_touches.length == 2) {
                    _gestureScale = _scale;
                    _pinchDistance =
                        (_touches.values.first - _touches.values.last).distance;
                  }
                  _updateSteering(middle);
                },
                onPointerMove: (e) {
                  if (!_touches.containsKey(e.pointer)) return;
                  _touches[e.pointer] = e.localPosition;
                  if (_touches.length == 2 && _pinchDistance > 0) {
                    setState(
                      () => _scale =
                          (_gestureScale *
                                  (_touches.values.first - _touches.values.last)
                                      .distance /
                                  _pinchDistance)
                              .clamp(.6, 1.5),
                    );
                  }
                  _updateSteering(middle);
                },
                onPointerUp: (e) {
                  _touches.remove(e.pointer);
                  stop();
                },
                onPointerCancel: (e) {
                  _touches.clear();
                  stop();
                },
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned.fill(
                      child: WorldTerrain(
                        seed: widget.seed,
                        view: view,
                        scale: _scale,
                        pointFor: _point,
                        legacyEncounterLimit: widget.legacyEncounterLimit,
                        completedSites: widget.completedSites,
                      ),
                    ),
                    for (final id in ids)
                      if (_discovered.contains(id) &&
                          _stage(id).theme == ArenaTheme.cursedForest &&
                          id.isOdd)
                        Positioned(
                          left: (_point(id).dx - view.left - 102) * _scale,
                          top: (_point(id).dy - view.top - 96) * _scale,
                          width: 70 * _scale,
                          height: 64 * _scale,
                          child: IgnorePointer(
                            child: Image.asset(
                              'assets/world/forest-arch.png',
                              filterQuality: FilterQuality.low,
                            ),
                          ),
                        ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: WorldSitesPainter(
                              widget.seed,
                              view,
                              _scale,
                              {
                                for (final id in ids)
                                  if (_discovered.contains(id)) id: _point(id),
                              },
                              widget.completedSites,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(painter: territoryPainter),
                      ),
                    ),
                    for (final id in ids)
                      if (_discovered.contains(id))
                        Positioned(
                          left:
                              middle.dx +
                              (_point(id).dx - _center.dx) * _scale -
                              72 * _scale,
                          top:
                              middle.dy +
                              (_point(id).dy - _center.dy) * _scale -
                              76 * _scale,
                          width: 144 * _scale,
                          height: 220 * _scale,
                          child: Transform.scale(
                            scale: _scale,
                            alignment: Alignment.topLeft,
                            child: OverflowBox(
                              alignment: Alignment.topLeft,
                              minWidth: 144,
                              maxWidth: 144,
                              minHeight: 220,
                              maxHeight: 220,
                              child: IgnorePointer(
                                child: _nodes.putIfAbsent(
                                  id,
                                  () => widget.nodeBuilder(_stage(id)),
                                ),
                              ),
                            ),
                          ),
                        ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(painter: explorationOverlay),
                      ),
                    ),
                    Positioned(
                      key: const ValueKey('world-player'),
                      left:
                          middle.dx +
                          (_position.dx - _center.dx) * _scale -
                          28 * _scale,
                      top:
                          middle.dy +
                          (_position.dy - _center.dy) * _scale -
                          62 * _scale,
                      width: 56 * _scale,
                      height: 66 * _scale,
                      child: IgnorePointer(
                        child: WorldFighter(
                          fighter: widget.fighter,
                          frame: moving && !_planning
                              ? (_time * 10).floor()
                              : 0,
                          facingLeft: _left,
                        ),
                      ),
                    ),
                    if (_message == null && !_planning)
                      Positioned(
                        left: 12,
                        top: 10,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xc4232927),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              child: Text(
                                valleyNameAt(_position, widget.seed),
                                style: const TextStyle(
                                  color: Color(0xffeee2c2),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_message != null || _planning)
                      Positioned(
                        top: 8,
                        left: 16,
                        right: 16,
                        child: IgnorePointer(
                          child: Text(
                            _planning ? 'Yol bulunuyor…' : _message!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              backgroundColor: Colors.black87,
                            ),
                          ),
                        ),
                      ),
                    if (_encounter.value > 0)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: ColoredBox(
                            color: Colors.black.withValues(
                              alpha: _encounter.value * .75,
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            IconButton(
                              tooltip: 'Yakınlaştır',
                              icon: const Icon(Icons.add, color: Colors.white),
                              onPressed: () => setState(
                                () => _scale = min(1.5, _scale + .15),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Uzaklaştır',
                              icon: const Icon(
                                Icons.remove,
                                color: Colors.white,
                              ),
                              onPressed: () => setState(
                                () => _scale = max(.6, _scale - .15),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Territories extends CustomPainter {
  const _Territories(this.view, this.scale, this.regions);
  final Rect view;
  final double scale;
  final List<(Offset, bool)> regions;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (position, dangerous) in regions) {
      final center = (position - view.topLeft) * scale;
      final radius = WorldNavigation.encounterReach * scale;
      final bounds = Rect.fromCircle(center: center, radius: radius);
      final color = dangerous ? const Color(0xFFE98770) : CombatStyle.gold;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: .02),
              color.withValues(alpha: .12),
            ],
            stops: const [.5, 1],
          ).createShader(bounds),
      );
      final border = Paint()
        ..color = color.withValues(alpha: .7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      for (var segment = 0; segment < 48; segment++) {
        canvas.drawArc(bounds, segment * pi / 24, pi / 36, false, border);
      }
    }
  }

  @override
  bool shouldRepaint(_Territories old) => true;
}

class _ExplorationOverlay extends CustomPainter {
  _ExplorationOverlay(
    this.view,
    this.scale,
    this.player,
    this.discovered,
    this.route,
  );
  final Rect view;
  final double scale;
  final Offset player;
  final List<Offset> discovered, route;
  Offset screen(Offset p) => (p - view.topLeft) * scale;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xEE0A131B),
    );
    for (final p in discovered) {
      final circle = Rect.fromCircle(center: screen(p), radius: 360 * scale);
      canvas.drawRect(
        circle,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = const RadialGradient(
            colors: [Color(0xDDFFFFFF), Colors.transparent],
            stops: [.5, 1],
          ).createShader(circle),
      );
    }
    final light = Rect.fromCircle(center: screen(player), radius: 650 * scale);
    canvas.drawRect(
      light,
      Paint()
        ..blendMode = BlendMode.dstOut
        ..shader = const RadialGradient(
          colors: [Colors.white, Colors.transparent],
          stops: [.45, 1],
        ).createShader(light),
    );
    canvas.restore();
    final paint = Paint()
      ..color = const Color(0xAAD9BC79)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    if (route.isNotEmpty) {
      final path = Path()..moveTo(screen(player).dx, screen(player).dy);
      for (final p in route) {
        path.lineTo(screen(p).dx, screen(p).dy);
      }
      canvas.drawPath(path, paint);
      canvas.drawCircle(screen(route.last), 7 * scale, paint);
    }
    canvas.drawOval(
      Rect.fromCenter(
        center: screen(player),
        width: 34 * scale,
        height: 13 * scale,
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(_ExplorationOverlay old) => true;
}
