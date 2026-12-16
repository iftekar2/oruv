import 'dart:math' as math;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/services.dart';

import 'app_picker.dart';
import 'mascot.dart';
import 'native/shield_engine.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

String fmtClock(int sec) {
  final h = sec ~/ 3600, m = (sec % 3600) ~/ 60, s = sec % 60;
  final mm = m.toString().padLeft(2, '0'), ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

// ---------------------------------------------------------------- app tile

class AppTile extends StatelessWidget {
  const AppTile({super.key, required this.app, this.size = 44, this.locked = false, this.badge});
  final BlockApp app;
  final double size;
  final bool locked;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    // Real app icons are native iOS views, which draw on top of Flutter.
    // While a sheet or page covers this screen they'd show through it, so
    // swap them for a plain tile until this screen is in front again.
    final route = ModalRoute.of(context);
    final native = app.token != null && ShieldEngine.i.supported && (route == null || route.isCurrent);
    final badged = locked || badge != null;
    final pad = size * 0.3;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: app.token != null ? (native ? Colors.white : const Color(0xFFE8EDF3)) : null,
              gradient: app.token != null
                  ? null
                  : LinearGradient(
                      begin: Alignment.bottomLeft,
                      end: Alignment.topRight,
                      colors: app.colors.length == 1 ? [app.colors[0], app.colors[0]] : app.colors,
                    ),
              borderRadius: BorderRadius.circular(size * 0.26),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 8,
                    offset: const Offset(0, 3))
              ],
            ),
            // Rounded natively (`radius`): a Flutter clip around a native view
            // is redrawn every frame.
            child: native && !badged
                ? UiKitView(
                    key: ValueKey('tok-${app.token.hashCode}-$size'),
                    viewType: 'oruv/token_icon',
                    creationParams: {'token': app.token, 'category': app.isCategory, 'radius': size * 0.26},
                    creationParamsCodec: const StandardMessageCodec(),
                  )
                : native
                    ? null
                    : app.svg != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(size * 0.26),
                        child: SvgPicture.string(app.svg!, width: size, height: size, fit: BoxFit.cover),
                      )
                    : Icon(app.icon, color: app.fg, size: size * 0.55),
          ),
          // With a badge, the native view draws icon and badge together (and
          // is larger, to fit it): Flutter painting over a native view costs
          // an extra layer every frame.
          if (native && badged)
            Positioned(
              left: -pad,
              top: -pad,
              width: size + pad * 2,
              height: size + pad * 2,
              child: IgnorePointer(
                child: UiKitView(
                  key: ValueKey('tokb-${app.token.hashCode}-$size-$locked-$badge'),
                  viewType: 'oruv/token_icon',
                  creationParams: {
                    'token': app.token,
                    'category': app.isCategory,
                    'size': size,
                    'radius': size * 0.26,
                    'pad': pad,
                    'locked': locked,
                    if (badge != null) 'badge': badge,
                  },
                  creationParamsCodec: const StandardMessageCodec(),
                ),
              ),
            ),
          // Lock badge pops in when the app gets shielded.
          if (!native)
            Positioned(
            right: -size * 0.14,
            bottom: -size * 0.14,
            child: AnimatedScale(
              scale: locked ? 1 : 0,
              duration: const Duration(milliseconds: 450),
              curve: Curves.elasticOut,
              child: Container(
                width: size * 0.48,
                height: size * 0.48,
                decoration: BoxDecoration(
                  color: OC.ink,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Icon(Icons.lock_rounded, color: Colors.white, size: size * 0.26),
              ),
            ),
          ),
          if (badge != null && !native)
            Positioned(
              right: -size * 0.12,
              top: -size * 0.12,
              child: AnimatedScale(
                scale: locked ? 0 : 1,
                duration: const Duration(milliseconds: 250),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF3B30),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Text('$badge', style: oText(10, c: Colors.white, w: FontWeight.w900)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- shield stage

/// The mascot, the apps tempting it, and the shield dome that closes over
/// it while blocking is on.
class ShieldStage extends StatefulWidget {
  const ShieldStage({super.key, required this.onAppTap});
  final ValueChanged<BlockApp> onAppTap;

  @override
  State<ShieldStage> createState() => _ShieldStageState();
}

class _ShieldStageState extends State<ShieldStage> with TickerProviderStateMixin {
  final s = OruvState.i;
  late final AnimationController _on = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    reverseDuration: const Duration(milliseconds: 600),
    value: s.guarding ? 1 : 0,
  );
  late final AnimationController _slosh = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600), value: 1);
  late final AnimationController _poke = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650), value: 1);
  bool _was = OruvState.i.guarding;

  // Tap-the-mascot bubble: which band (or -1 for the empty part) is shown.
  int? _bubble;
  int _bubbleKey = 0;
  Timer? _bubbleTimer;

  void _tapMascot(Offset local, Size box) {
    final sc = math.min(box.width / MascotPainter.vw, box.height / MascotPainter.vh);
    final oy = (box.height - MascotPainter.vh * sc) / 2;
    final vy = (local.dy - oy) / sc;
    final f = (MascotPainter.fillBottom - vy) /
        (MascotPainter.fillBottom - MascotPainter.fillTop);
    final totals = s.totals;
    final fill = s.progress.clamp(0.0, 1.0);
    int pick = -1;
    if (f <= fill && totals.isNotEmpty) {
      var acc = 0.0;
      pick = totals.length - 1;
      for (var i = 0; i < totals.length; i++) {
        acc += totals[i].minutes / s.goal;
        if (f <= acc) {
          pick = i;
          break;
        }
      }
    }
    HapticFeedback.selectionClick();
    _poke.forward(from: 0);
    _slosh.forward(from: 0);
    setState(() {
      _bubble = pick;
      _bubbleKey++;
    });
    _bubbleTimer?.cancel();
    _bubbleTimer = Timer(const Duration(milliseconds: 3200), () {
      if (mounted) setState(() => _bubble = null);
    });
  }

  Widget _bubbleCard() {
    final totals = s.totals;
    final i = _bubble;
    if (i == null) return const SizedBox.shrink(key: ValueKey('none'));
    Widget card(Color dot, String title, String sub, String trailing) => Container(
          key: ValueKey(_bubbleKey),
          padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 18, offset: const Offset(0, 6)),
            ],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(color: dot, borderRadius: BorderRadius.circular(9)),
              child: const Icon(Icons.shield_rounded, size: 15, color: Colors.white),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: oText(13.5, w: FontWeight.w900)),
              Text(sub, style: oText(11, c: OC.muted, w: FontWeight.w700)),
            ]),
            const SizedBox(width: 12),
            Text(trailing, style: oText(17, c: dot, w: FontWeight.w900)),
          ]),
        );
    if (i < 0 || i >= totals.length) {
      final left = math.max(0, s.goal - s.focused);
      return left == 0
          ? card(const Color(0xFF16A34A), 'Goal reached!', 'Oru is full for today', '🎉')
          : card(const Color(0xFF94A3B8), 'Room to fill',
              'Shield up to reach ${fmtMin(s.goal)}', '${fmtMin(left)} to go');
    }
    final t = totals[i];
    final sub = t.live
        ? 'Running right now'
        : t.when.isEmpty
            ? 'Today'
            : t.when.length == 1
                ? t.when.first
                : '${t.when.length} sessions today';
    return card(t.shield.color, t.shield.name, sub, fmtMin(t.minutes.floor()));
  }

  /// Share of a scheduled window still to go, for the dome's ring.
  double _windowLeft(Shield? sh) {
    if (sh == null) return 1;
    final n = s.now();
    final a = sh.windowStart(n), b = sh.windowEnd(n);
    if (a == null || b == null) return 1;
    final total = b.difference(a).inSeconds;
    return total <= 0 ? 1 : (b.difference(n).inSeconds / total).clamp(0.0, 1.0);
  }

  @override
  void initState() {
    super.initState();
    s.addListener(_sync);
  }

  void _sync() {
    if (s.guarding != _was) {
      _was = s.guarding;
      if (_was) {
        HapticFeedback.heavyImpact();
        _on.forward(from: 0);
      } else {
        _on.reverse();
      }
      _slosh.forward(from: 0);
    }
  }

  @override
  void dispose() {
    s.removeListener(_sync);
    _bubbleTimer?.cancel();
    _on.dispose();
    _slosh.dispose();
    _poke.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shield = s.guardShield;
    final apps = s.session?.apps ?? shield?.apps ?? s.blocklist;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth, h = c.maxHeight;
      final center = Offset(w / 2, h * 0.5);
      final radius = math.min(w, h) * 0.46;
      return AnimatedBuilder(
        animation: Listenable.merge([_on, _slosh, _poke]),
        builder: (context, _) {
          final a = _on.value;
          final dome = _on.status == AnimationStatus.reverse
              ? Curves.easeIn.transform(a)
              : Curves.elasticOut.transform(a);
          final pose = s.onBreak
              ? MascotPose.coffee
              : s.guarding
                  ? (shield?.pose ?? MascotPose.idle)
                  : MascotPose.phone;
          final face = s.guarding ? MascotFace.happy : MascotFace.dizzy;
          final remaining = s.session != null
              ? s.remainingSec / (s.session!.minutes * 60)
              : _windowLeft(shield);

          return PainterClock(builder: (_, clock) {
            return Stack(
              clipBehavior: Clip.none,
              children: [
                // Dome back.
                Positioned.fill(
                  child: CustomPaint(
                    painter: _DomePainter(
                      clock: clock,
                      center: center,
                      radius: radius * (0.6 + 0.4 * dome),
                      opacity: a.clamp(0, 1) * (s.onBreak ? 0.35 : 1),
                      progress: remaining,
                      color: shield?.color ?? OC.blue,
                    ),
                  ),
                ),
                Positioned(
                  left: center.dx - radius * 0.72,
                  top: center.dy - radius * 0.82,
                  width: radius * 1.44,
                  height: radius * 1.62,
                  child: LayoutBuilder(
                    builder: (context, box) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => _tapMascot(d.localPosition, box.biggest),
                      child: Transform.scale(
                        // A quick squish when poked.
                        scaleX: 1 + 0.06 * math.sin(_poke.value * math.pi * 3) * (1 - _poke.value),
                        scaleY: 1 - 0.06 * math.sin(_poke.value * math.pi * 3) * (1 - _poke.value),
                        alignment: Alignment.bottomCenter,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(end: s.progress.clamp(0, 1)),
                          duration: const Duration(milliseconds: 1500),
                          curve: Curves.easeOutCubic,
                          builder: (_, v, __) => Mascot(
                            silhouette: true,
                            pose: pose,
                            face: _bubble != null && _poke.value < 1 ? MascotFace.wow : face,
                            layers: s.layers,
                            fill: v,
                            highlight: _bubble != null && _bubble! >= 0 ? _bubble : null,
                            slosh: 1 - Curves.easeOut.transform(_slosh.value),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Apps: scattered and tempting when off, orbiting and locked when on.
                Positioned.fill(
                  child: _AppSwarm(
                    apps: apps,
                    clock: clock,
                    size: Size(w, h),
                    center: center,
                    radius: radius,
                    on: a,
                    locked: s.guarding && !s.onBreak,
                    dim: s.onBreak,
                    onTap: widget.onAppTap,
                  ),
                ),
                // Bubble that explains the colour you tapped.
                Positioned(
                  left: 0,
                  right: 0,
                  top: math.max(0, center.dy - radius * 0.82 - 30),
                  child: IgnorePointer(
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 380),
                        switchInCurve: Curves.easeOut,
                        switchOutCurve: Curves.easeIn,
                        transitionBuilder: (c, a) => ScaleTransition(
                          scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                          child: FadeTransition(opacity: a, child: c),
                        ),
                        child: _bubbleCard(),
                      ),
                    ),
                  ),
                ),
              ],
            );
          });
        },
      );
    });
  }
}

/// The app icons around the mascot. Every frame only moves and scales
/// already-built tiles (no rebuilds), so the motion stays smooth. Orbit slots
/// ease into place when apps are added or removed; new apps pop in and
/// removed ones shrink away.
class _AppSwarm extends StatefulWidget {
  const _AppSwarm({
    required this.apps,
    required this.clock,
    required this.size,
    required this.center,
    required this.radius,
    required this.on,
    required this.locked,
    required this.dim,
    required this.onTap,
  });
  final List<BlockApp> apps;
  final ValueListenable<double> clock;
  final Size size;
  final Offset center;
  final double radius;
  final double on;
  final bool locked;
  final bool dim;
  final ValueChanged<BlockApp> onTap;

  @override
  State<_AppSwarm> createState() => _AppSwarmState();
}

class _AppSwarmState extends State<_AppSwarm> {
  static const maxShown = 12;
  static const tile = 38.0;
  static const _badges = [9, 3, 12, 5, 2, 7, 4, 1, 6, 8, 2, 3];

  // Where each app floats while the shield is off (fractions of the stage).
  static const _scatter = [
    Offset(0.12, 0.18),
    Offset(0.86, 0.14),
    Offset(0.08, 0.62),
    Offset(0.9, 0.58),
    Offset(0.2, 0.9),
    Offset(0.8, 0.9),
    Offset(0.5, 0.02),
    Offset(0.04, 0.4),
    Offset(0.96, 0.36),
    Offset(0.5, 0.99),
    Offset(0.28, 0.02),
    Offset(0.72, 0.02),
  ];

  final _slot = <String, double>{}; // current orbit position, 0..1
  final _born = <String, double>{}; // clock time an app was added
  final _pendingBorn = <String>{};
  final _lastPos = <String, Offset>{};
  final _leaving = <String, (BlockApp, double)>{}; // app, clock time removed
  final _pendingLeave = <String>{};
  double _lastT = -1;

  List<BlockApp> get _shown => widget.apps.take(maxShown).toList();

  @override
  void didUpdateWidget(_AppSwarm old) {
    super.didUpdateWidget(old);
    final before = {for (final a in old.apps.take(maxShown)) a.id: a};
    final now = {for (final a in _shown) a.id};
    for (final id in now) {
      if (!before.containsKey(id)) {
        _pendingBorn.add(id);
        _leaving.remove(id);
      }
    }
    for (final e in before.entries) {
      if (!now.contains(e.key)) {
        _leaving[e.key] = (e.value, -1);
        _pendingLeave.add(e.key);
        _slot.remove(e.key);
      }
    }
  }

  Widget _tile(BlockApp app, int i, {bool interactive = true}) => RepaintBoundary(
        child: Pressable(
          onTap: interactive ? () => widget.onTap(app) : null,
          child: AppTile(
            app: app,
            size: tile,
            locked: widget.locked,
            badge: widget.on > 0.5 ? null : _badges[i % _badges.length],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final apps = _shown;
    final tiles = [for (var i = 0; i < apps.length; i++) _tile(apps[i], i)];
    final ghosts = {
      for (final e in _leaving.entries) e.key: _tile(e.value.$1, 0, interactive: false)
    };
    final w = widget.size.width, h = widget.size.height;

    return AnimatedBuilder(
      animation: widget.clock,
      builder: (context, _) {
        final t = widget.clock.value;
        final dt = _lastT < 0 ? 0.0 : (t - _lastT).clamp(0.0, 0.1);
        _lastT = t;
        final ease = 1 - math.exp(-dt * 5);
        final n = apps.length;
        final children = <Widget>[];

        for (var i = 0; i < n; i++) {
          final id = apps[i].id;
          if (_pendingBorn.remove(id)) _born[id] = t;

          // Glide this app's orbit slot towards its even spacing.
          final target = i / n;
          var cur = _slot[id] ?? target;
          final diff = ((target - cur + 1.5) % 1) - 0.5;
          cur = (cur + diff * ease) % 1;
          _slot[id] = cur;

          final sc = _scatter[i % _scatter.length];
          final off = Offset(sc.dx * w, sc.dy * h) +
              Offset(math.sin(t * 1.3 + i) * 5, math.cos(t * 1.7 + i * 2) * 6);
          final ang = -math.pi / 2 + cur * math.pi * 2 + t * 0.12;
          final orbit =
              widget.center + Offset(math.cos(ang), math.sin(ang)) * widget.radius;
          // Each app flies in slightly after the one before.
          final k = Curves.easeInOutBack
              .transform(((widget.on * 1.3) - i * 0.04).clamp(0.0, 1.0));
          final p = Offset.lerp(off, orbit, k)!;
          _lastPos[id] = p;

          final born = _born[id];
          final pop = born == null
              ? 1.0
              : Curves.elasticOut.transform(((t - born) / 0.8).clamp(0.0, 1.0));
          final scale = (1 - 0.16 * k) * pop;
          final wobble = math.sin(t * 2.4 + i * 1.3) * 0.1 * (1 - k);

          children.add(_place(p, scale, wobble, widget.dim ? 0.5 : 1, tiles[i]));
        }

        // Apps that were just removed shrink away where they were.
        for (final id in _leaving.keys.toList()) {
          if (_pendingLeave.remove(id)) _leaving[id] = (_leaving[id]!.$1, t);
          final e = ((t - _leaving[id]!.$2) / 0.35).clamp(0.0, 1.0);
          if (e >= 1) {
            _leaving.remove(id);
            continue;
          }
          final p = (_lastPos[id] ?? widget.center) + Offset(0, -18 * e);
          children.add(_place(p, 1 - Curves.easeIn.transform(e), 0, 1 - e, ghosts[id]!));
        }
        return Stack(clipBehavior: Clip.none, children: children);
      },
    );
  }

  Widget _place(Offset p, double scale, double rot, double opacity, Widget child) =>
      Positioned(
        left: 0,
        top: 0,
        child: Transform(
          transform: Matrix4.identity()
            ..translate(p.dx, p.dy)
            ..rotateZ(rot)
            ..scale(scale, scale)
            ..translate(-tile / 2, -tile / 2),
          child: Opacity(opacity: opacity.clamp(0.0, 1.0), child: child),
        ),
      );
}

class _DomePainter extends CustomPainter {
  _DomePainter({
    required this.clock,
    required this.center,
    required this.radius,
    required this.opacity,
    required this.progress,
    required this.color,
  }) : super(repaint: clock);
  final ValueListenable<double> clock;
  final Offset center;
  final double radius;
  final double opacity;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0.01) return;
    final t = clock.value;
    final r = radius + math.sin(t * 1.6) * 2;
    final rect = Rect.fromCircle(center: center, radius: r);

    // Track.
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = color.withValues(alpha: 0.12 * opacity),
    );
    // Time remaining.
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * progress,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: opacity),
    );
    // Sheen sweeping along the outside of the ring.
    final sweep = t * 0.9;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r + 9),
      sweep,
      0.6,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: 0.35 * opacity),
    );
    // Twinkles.
    for (var i = 0; i < 5; i++) {
      final ang = i * 1.26 + 0.4;
      final tw = 0.5 + 0.5 * math.sin(t * 3 + i * 1.7);
      final p = center + Offset(math.cos(ang), math.sin(ang)) * (r + 22);
      final st = 2 + tw * 3;
      final paint = Paint()
        ..color = color.withValues(alpha: tw * 0.6 * opacity)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(p - Offset(st, 0), p + Offset(st, 0), paint);
      canvas.drawLine(p - Offset(0, st), p + Offset(0, st), paint);
    }
  }

  @override
  bool shouldRepaint(_DomePainter old) => true;
}

// --------------------------------------------------------------- hold button

/// Press and hold to confirm. The pill fills while held; letting go early
/// drains it again.
class HoldButton extends StatefulWidget {
  const HoldButton({
    super.key,
    required this.label,
    required this.onDone,
    this.holdMs = 1500,
    this.color = OC.ink,
    this.icon,
  });
  final String label;
  final VoidCallback onDone;
  final int holdMs;
  final Color color;
  final IconData? icon;

  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: Duration(milliseconds: widget.holdMs))
    ..addStatusListener((st) {
      if (st == AnimationStatus.completed) {
        HapticFeedback.heavyImpact();
        widget.onDone();
      }
    });

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) {
        HapticFeedback.selectionClick();
        _c.forward();
      },
      onTapUp: (_) => _c.isCompleted ? null : _c.reverse(),
      onTapCancel: () => _c.isCompleted ? null : _c.reverse(),
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Transform.scale(
          scale: 1 - _c.value * 0.04,
          child: Container(
            height: 50,
            decoration: BoxDecoration(
              color: widget.color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(25),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(children: [
              FractionallySizedBox(
                widthFactor: _c.value,
                child: Container(color: widget.color.withValues(alpha: 0.85)),
              ),
              Center(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon,
                        size: 18,
                        color: Color.lerp(widget.color, Colors.white, _c.value > 0.5 ? 1 : 0)),
                    const SizedBox(width: 6),
                  ],
                  Text(_c.value > 0 ? 'Keep holding…' : widget.label,
                      style: oText(14,
                          c: Color.lerp(widget.color, Colors.white, _c.value > 0.5 ? 1 : 0)!,
                          w: FontWeight.w900)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------- start shield sheet

Future<bool?> showStartShield(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (_) => const _StartShieldSheet(),
  );
}

class _StartShieldSheet extends StatefulWidget {
  const _StartShieldSheet();

  @override
  State<_StartShieldSheet> createState() => _StartShieldSheetState();
}

class _StartShieldSheetState extends State<_StartShieldSheet> {
  final s = OruvState.i;
  late List<BlockApp> _apps = List.of(s.blocklist);
  late Shield _shield = s.quick;
  int _min = 50;
  late bool _strict = s.defaultStrict;
  bool _up = true;
  bool _labelOpen = false;

  static const _presets = [25, 50, 90, 120];

  void _setMin(int v) {
    v = v.clamp(5, 240);
    if (v == _min) return;
    HapticFeedback.selectionClick();
    setState(() {
      _up = v > _min;
      _min = v;
    });
  }

  Future<void> _pickApps() async {
    final picked = await showAppPicker(context,
        initial: _apps, title: 'Apps to block', cta: 'Done', shieldId: _shield.id);
    if (picked != null && mounted) setState(() => _apps = picked);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final endsAt = TimeOfDay.fromDateTime(s.now().add(Duration(minutes: _min)));
    const border = Color(0xFFE3E9F1);

    Widget section(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 0, 8),
          child: Text(t, style: oText(13, c: OC.inkSoft, w: FontWeight.w800)),
        );

    return Container(
      constraints: BoxConstraints(maxHeight: mq.size.height - mq.padding.top - 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 5,
            decoration: BoxDecoration(
                color: const Color(0xFFDDE3EA), borderRadius: BorderRadius.circular(3)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 16, 0),
            child: Row(children: [
              Expanded(child: Text('New shield', style: oText(24))),
              CircleIconButton(
                  icon: Icons.close_rounded, size: 32, onTap: () => Navigator.pop(context)),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ---- Apps
                  section('Block'),
                  Pressable(
                    scale: 0.97,
                    onTap: _pickApps,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: border, width: 1.5),
                      ),
                      child: Row(children: [
                        if (_apps.isEmpty)
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                                color: OC.field, borderRadius: BorderRadius.circular(11)),
                            child: const Icon(Icons.add_rounded, color: OC.muted),
                          )
                        else
                          AppStack(apps: _apps, size: 34, max: 4),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_apps.isEmpty ? 'Choose apps' : '${_apps.length} apps',
                                style: oText(16, w: FontWeight.w900)),
                            Text(appSummary(_apps),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: oText(12, c: OC.muted, w: FontWeight.w700)),
                          ]),
                        ),
                        Text('Change', style: oText(13, c: OC.blue, w: FontWeight.w900)),
                        const Icon(Icons.chevron_right_rounded, color: OC.blue, size: 20),
                      ]),
                    ),
                  ),

                  // ---- Duration
                  section('For'),
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
                    decoration: BoxDecoration(
                        color: OC.field, borderRadius: BorderRadius.circular(22)),
                    child: Column(children: [
                      Row(children: [
                        CircleIconButton(
                            icon: Icons.remove_rounded,
                            size: 42,
                            bg: Colors.white,
                            onTap: () => _setMin(_min - 5)),
                        Expanded(
                          child: Column(children: [
                            RollText(fmtMin(_min),
                                up: _up, style: oText(38, w: FontWeight.w900, h: 1.1)),
                            Text('ends at ${endsAt.format(context)}',
                                style: oText(12.5, c: OC.muted, w: FontWeight.w700)),
                          ]),
                        ),
                        CircleIconButton(
                            icon: Icons.add_rounded,
                            size: 42,
                            bg: Colors.white,
                            onTap: () => _setMin(_min + 5)),
                      ]),
                      const SizedBox(height: 14),
                      Segments(
                        labels: [for (final p in _presets) fmtMin(p)],
                        index: _presets.indexOf(_min),
                        onTap: (i) => _setMin(_presets[i]),
                      ),
                    ]),
                  ),

                  // ---- Options
                  section('Options'),
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: border, width: 1.5),
                    ),
                    child: Column(children: [
                      Pressable(
                        scale: 0.98,
                        onTap: () => setState(() => _labelOpen = !_labelOpen),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                          child: Row(children: [
                            _OptIcon(icon: Icons.shield_rounded, color: _shield.color),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('Shield', style: oText(14.5, w: FontWeight.w800)),
                                Text('Its color fills Oru',
                                    style: oText(11.5, c: OC.muted, w: FontWeight.w700)),
                              ]),
                            ),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              child: Text(_shield.name,
                                  key: ValueKey(_shield.id),
                                  style: oText(13.5, c: _shield.color, w: FontWeight.w900)),
                            ),
                            AnimatedRotation(
                              turns: _labelOpen ? 0.25 : 0,
                              duration: const Duration(milliseconds: 250),
                              child: const Icon(Icons.chevron_right_rounded, color: OC.muted),
                            ),
                          ]),
                        ),
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        child: !_labelOpen
                            ? const SizedBox(width: double.infinity)
                            : Padding(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                child: Wrap(spacing: 8, runSpacing: 8, children: [
                                  for (final sh in s.allShields)
                                    Pressable(
                                      onTap: () => setState(() {
                                        _shield = sh;
                                        _apps = List.of(sh.apps);
                                        _labelOpen = false;
                                      }),
                                      child: AnimatedContainer(
                                        duration: const Duration(milliseconds: 200),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: _shield == sh
                                              ? sh.color
                                              : sh.color.withValues(alpha: 0.1),
                                          borderRadius: BorderRadius.circular(16),
                                        ),
                                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                                          Container(
                                            width: 9,
                                            height: 9,
                                            decoration: BoxDecoration(
                                              color: _shield == sh ? Colors.white : sh.color,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(sh.name,
                                              style: oText(12.5,
                                                  c: _shield == sh ? Colors.white : sh.color,
                                                  w: FontWeight.w800)),
                                        ]),
                                      ),
                                    ),
                                ]),
                              ),
                      ),
                      Container(height: 1.5, color: border, margin: const EdgeInsets.only(left: 58)),
                      Pressable(
                        scale: 0.98,
                        onTap: () => setState(() => _strict = !_strict),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                          child: Row(children: [
                            const _OptIcon(icon: Icons.lock_rounded, color: OC.ink),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Strict mode', style: oText(14.5, w: FontWeight.w800)),
                                    Text('No breaks, no removing apps. Ending needs a long hold.',
                                        style: oText(11.5,
                                            c: OC.muted, w: FontWeight.w700, h: 1.3)),
                                  ]),
                            ),
                            const SizedBox(width: 8),
                            OSwitch(value: _strict),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(18, 12, 18, 14 + mq.padding.bottom),
            child: PillButton(
              label: _apps.isEmpty ? 'Choose apps to block' : 'Start shield · ${fmtMin(_min)}',
              icon: Icons.shield_rounded,
              color: OC.blue,
              width: double.infinity,
              height: 56,
              onTap: _apps.isEmpty
                  ? _pickApps
                  : () {
                      s.startShield(shield: _shield, apps: _apps, minutes: _min, strict: _strict);
                      Navigator.pop(context, true);
                    },
            ),
          ),
        ],
      ),
    );
  }
}

class _OptIcon extends StatelessWidget {
  const _OptIcon({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 18, color: color),
      );
}

/// Preset picker with a highlight that slides between options.
class Segments extends StatelessWidget {
  const Segments({super.key, required this.labels, required this.index, required this.onTap, this.color = OC.blue});
  final Color color;
  final List<String> labels;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final segW = c.maxWidth / labels.length;
      return Container(
        height: 40,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Stack(children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutBack,
            left: (index < 0 ? 0 : index) * segW,
            top: 0,
            bottom: 0,
            width: segW,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: index < 0 ? 0 : 1,
              child: Container(
                margin: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(17),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 8,
                        offset: const Offset(0, 2)),
                  ],
                ),
              ),
            ),
          ),
          Row(children: [
            for (var i = 0; i < labels.length; i++)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTap(i),
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: oText(13.5, c: i == index ? color : OC.inkSoft, w: FontWeight.w900),
                      child: Text(labels[i]),
                    ),
                  ),
                ),
              ),
          ]),
        ]),
      );
    });
  }
}

class OSwitch extends StatelessWidget {
  const OSwitch({super.key, required this.value, this.color = OC.blue, this.onTap});
  final bool value;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final sw = AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      width: 46,
      height: 28,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: value ? color : const Color(0xFFD5DCE5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutBack,
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
        ),
      ),
    );
    return onTap == null ? sw : Pressable(onTap: onTap, child: sw);
  }
}

// ------------------------------------------------------- blocked app screen

/// What the user sees when they open a shielded app. On iOS this is the
/// Screen Time shield, styled through a ShieldConfiguration extension.
class BlockedAppScreen extends StatefulWidget {
  const BlockedAppScreen({super.key, required this.app});
  final BlockApp app;

  @override
  State<BlockedAppScreen> createState() => _BlockedAppScreenState();
}

class _BlockedAppScreenState extends State<BlockedAppScreen> {
  final s = OruvState.i;

  @override
  void initState() {
    super.initState();
    s.urge(widget.app);
    HapticFeedback.heavyImpact();
  }

  @override
  Widget build(BuildContext context) {
    final sess = s.session;
    final left = sess == null ? '' : fmtMin((s.remainingSec / 60).ceil());
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0F2A5E), Color(0xFF1B4FA8)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              const Spacer(),
              SizedBox(
                height: 260,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    ClockBuilder(builder: (_, t) {
                      final p = (t % 2) / 2;
                      return Container(
                        width: 200 + p * 60,
                        height: 200 + p * 60,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: 0.08 * (1 - p)),
                        ),
                      );
                    }),
                    Container(
                      width: 200,
                      height: 200,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.08),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 2),
                      ),
                    ),
                    const Enter(
                      scale: 0.5,
                      curve: Curves.elasticOut,
                      duration: Duration(milliseconds: 900),
                      child: SizedBox(
                        width: 170,
                        height: 190,
                        child: Mascot(pose: MascotPose.cheer, face: MascotFace.wow),
                      ),
                    ),
                    Positioned(
                      right: 40,
                      bottom: 20,
                      child: Enter(
                        delay: const Duration(milliseconds: 300),
                        scale: 0.3,
                        curve: Curves.elasticOut,
                        child: AppTile(app: widget.app, size: 56, locked: true),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              Enter(
                delay: const Duration(milliseconds: 150),
                child: Text('Not now!',
                    style: oText(34, c: Colors.white, w: FontWeight.w900)),
              ),
              const SizedBox(height: 8),
              Enter(
                delay: const Duration(milliseconds: 220),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 46),
                  child: Text(
                    sess == null
                        ? '${widget.app.name} is shielded by your schedule.'
                        : '${widget.app.name} is shielded for $left more.\n'
                            'Your ${sess.shield.name} is on. Oru’s got your back.',
                    textAlign: TextAlign.center,
                    style: oText(15,
                        c: Colors.white.withValues(alpha: 0.8), w: FontWeight.w700, h: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Enter(
                delay: const Duration(milliseconds: 300),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text('${s.urgesBlocked} urges blocked today',
                      style: oText(12, c: Colors.white, w: FontWeight.w800)),
                ),
              ),
              const Spacer(),
              PillButton(
                label: 'Back to focus',
                color: Colors.white,
                textColor: OC.navy,
                width: 300,
                onTap: () => Navigator.pop(context),
              ),
              const SizedBox(height: 12),
              if (s.allowOneMinute) Opacity(
                opacity: sess?.strict == true ? 0.4 : 1,
                child: Pressable(
                  onTap: sess?.strict == true ? null : () => Navigator.pop(context),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      sess?.strict == true ? 'Strict mode is on' : 'Open for 1 minute',
                      style: oText(14, c: Colors.white.withValues(alpha: 0.85)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
