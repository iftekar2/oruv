import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

// ----------------------------------------------------------------- clocks

/// Rebuilds [builder] every frame with elapsed seconds. Use for small
/// subtrees with continuous motion (floating, drifting, pulsing).
class ClockBuilder extends StatefulWidget {
  const ClockBuilder({super.key, required this.builder});
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<ClockBuilder> createState() => _ClockBuilderState();
}

class _ClockBuilderState extends State<ClockBuilder>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  double _t = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((e) => setState(() => _t = e.inMicroseconds / 1e6))
      ..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _t);
}

/// A ticking clock for painters, without rebuilding widgets.
class PainterClock extends StatefulWidget {
  const PainterClock({super.key, required this.builder});
  final Widget Function(BuildContext context, ValueListenable<double> clock)
      builder;

  @override
  State<PainterClock> createState() => _PainterClockState();
}

class _PainterClockState extends State<PainterClock>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _clock = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((e) => _clock.value = e.inMicroseconds / 1e6)
      ..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _clock);
}

// --------------------------------------------------------------- buttons

/// Squishes on press and springs back on release.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.93,
    this.haptic = true,
  });
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final bool haptic;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTap: enabled
          ? () {
              if (widget.haptic) HapticFeedback.lightImpact();
              widget.onTap!();
            }
          : null,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 90 : 420),
        curve: _down ? Curves.easeOut : Curves.elasticOut,
        child: widget.child,
      ),
    );
  }
}

class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    this.onTap,
    this.color = OC.ink,
    this.textColor = Colors.white,
    this.icon,
    this.caps = false,
    this.height = 54,
    this.width,
    this.fontSize = 16,
  });

  final String label;
  final VoidCallback? onTap;
  final Color color;
  final Color textColor;
  final IconData? icon;
  final bool caps;
  final double height;
  final double? width;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 350),
        height: height,
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 28),
        decoration: BoxDecoration(
          color: enabled ? color : const Color(0xFFB9C1CC),
          borderRadius: BorderRadius.circular(height / 2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, color: textColor, size: fontSize + 3),
              const SizedBox(width: 8),
            ],
            Text(
              label,
              style: oText(fontSize,
                  c: textColor, w: FontWeight.w900, ls: 0),
            ),
          ],
        ),
      ),
    );
  }
}

class CircleIconButton extends StatelessWidget {
  const CircleIconButton(
      {super.key, required this.icon, this.onTap, this.size = 36, this.bg});
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final Color? bg;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
              color: bg ?? const Color(0xFFF1F4F8), shape: BoxShape.circle),
          child: Icon(icon, size: size * 0.5, color: OC.ink),
        ),
      );
}

// ---------------------------------------------------------------- entrance

/// Fades and slides its child up once, after [delay].
class Enter extends StatefulWidget {
  const Enter({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = const Offset(0, 24),
    this.duration = const Duration(milliseconds: 520),
    this.curve = Curves.easeOutCubic,
    this.scale = 1,
  });
  final Widget child;
  final Duration delay;
  final Offset offset;
  final Duration duration;
  final Curve curve;
  final double scale;

  @override
  State<Enter> createState() => _EnterState();
}

class _EnterState extends State<Enter> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.duration);

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final v = widget.curve.transform(_c.value);
        final o = Curves.easeOut.transform(_c.value);
        return Opacity(
          opacity: o.clamp(0, 1),
          child: Transform.translate(
            offset: widget.offset * (1 - v),
            child: Transform.scale(
                scale: widget.scale + (1 - widget.scale) * v, child: child),
          ),
        );
      },
    );
  }
}

/// A ring that pulses outward, to hint "tap me".
class PulseRing extends StatelessWidget {
  const PulseRing({super.key, required this.child, this.color = OC.blue, this.size = 70});
  final Widget child;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClockBuilder(builder: (context, t) {
      final p = (t % 1.6) / 1.6;
      return Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          for (final off in [0.0, 0.5])
            Builder(builder: (_) {
              final q = (p + off) % 1;
              return Container(
                width: size * (0.9 + q * 0.7),
                height: size * (0.9 + q * 0.7),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.22 * (1 - q)),
                ),
              );
            }),
          child,
        ],
      );
    });
  }
}

// ---------------------------------------------------------------- confetti

class Confetti extends StatefulWidget {
  const Confetti({super.key, this.count = 140, this.duration = const Duration(milliseconds: 4200)});
  final int count;
  final Duration duration;

  @override
  State<Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<Confetti> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.duration)..forward();
  late final List<_Piece> _pieces;

  static const _colors = [
    Color(0xFF1273EB),
    Color(0xFF5FB2FF),
    Color(0xFFF062A8),
    Color(0xFFFFC83D),
    Color(0xFF34C759),
    Color(0xFF8B7CF6),
    Color(0xFFF97316),
  ];

  @override
  void initState() {
    super.initState();
    final r = math.Random();
    _pieces = List.generate(widget.count, (i) {
      return _Piece(
        x: r.nextDouble(),
        y: -0.05 - r.nextDouble() * 0.6,
        vy: 0.28 + r.nextDouble() * 0.35,
        sway: 0.01 + r.nextDouble() * 0.03,
        swayF: 2 + r.nextDouble() * 4,
        rot: r.nextDouble() * math.pi,
        vr: (r.nextDouble() - 0.5) * 12,
        w: 4 + r.nextDouble() * 4,
        h: 7 + r.nextDouble() * 7,
        color: _colors[r.nextInt(_colors.length)],
      );
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: CustomPaint(
          size: Size.infinite,
          painter: _ConfettiPainter(_c, _pieces, widget.duration),
        ),
      );
}

class _Piece {
  final double x, y, vy, sway, swayF, rot, vr, w, h;
  final Color color;
  _Piece({
    required this.x,
    required this.y,
    required this.vy,
    required this.sway,
    required this.swayF,
    required this.rot,
    required this.vr,
    required this.w,
    required this.h,
    required this.color,
  });
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.anim, this.pieces, this.duration) : super(repaint: anim);
  final Animation<double> anim;
  final List<_Piece> pieces;
  final Duration duration;

  @override
  void paint(Canvas canvas, Size size) {
    final sec = anim.value * duration.inMilliseconds / 1000;
    final fade = anim.value > 0.8 ? (1 - anim.value) / 0.2 : 1.0;
    for (final p in pieces) {
      final y = (p.y + p.vy * sec) * size.height;
      if (y < -20 || y > size.height + 20) continue;
      final x = (p.x + math.sin(sec * p.swayF + p.rot) * p.sway) * size.width;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.rot + p.vr * sec);
      // Flip on the X axis to fake a 3D tumble.
      canvas.scale(math.cos(sec * p.swayF * 1.3 + p.rot), 1);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: p.w, height: p.h),
        Paint()..color = p.color.withValues(alpha: fade),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => false;
}

// ------------------------------------------------------------ splash burst

/// Droplets that jump out of a point, for "something was just added".
class SplashBurst extends StatefulWidget {
  const SplashBurst({super.key, required this.color});
  final Color color;

  @override
  State<SplashBurst> createState() => _SplashBurstState();
}

class _SplashBurstState extends State<SplashBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..forward();
  final _r = math.Random();
  late final _drops = List.generate(11, (i) {
    final a = -math.pi / 2 + (i / 10 - 0.5) * 2.2 + (_r.nextDouble() - 0.5) * 0.2;
    return (a, 70 + _r.nextDouble() * 70, 2.5 + _r.nextDouble() * 2.5);
  });

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          size: const Size(1, 1),
          painter: _BurstPainter(_c.value, _drops, widget.color),
        ),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.v, this.drops, this.color);
  final double v;
  final List<(double, double, double)> drops;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Curves.easeOut.transform(v);
    canvas.drawCircle(
      Offset.zero,
      8 + ring * 34,
      Paint()
        ..color = color.withValues(alpha: (1 - ring) * 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * (1 - ring) + 0.5,
    );
    for (final d in drops) {
      final sec = v * 0.9;
      final x = math.cos(d.$1) * d.$2 * sec;
      final y = math.sin(d.$1) * d.$2 * sec + 260 * sec * sec;
      canvas.drawCircle(Offset(x, y), d.$3 * (1 - v * 0.6),
          Paint()..color = color.withValues(alpha: 1 - v));
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.v != v;
}

// ------------------------------------------------------------------ routes

class WaveClipper extends CustomClipper<Path> {
  WaveClipper(this.p);
  final double p;

  @override
  Path getClip(Size size) {
    final amp = 18 * (1 - p * 0.7);
    final top = (size.height + amp * 2 + 10) * (1 - p) - amp - 5;
    final path = Path()..moveTo(0, size.height);
    for (var x = 0.0; x <= size.width + 8; x += 8) {
      path.lineTo(
          x, top + math.sin(x / size.width * math.pi * 2.4 + p * 7) * amp);
    }
    path
      ..lineTo(size.width, size.height)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(WaveClipper old) => old.p != p;
}

/// [name] is the screen name analytics records.
Route<T> fadeRoute<T>(Widget page, {int ms = 500, String? name}) => PageRouteBuilder<T>(
      settings: RouteSettings(name: name),
      transitionDuration: Duration(milliseconds: ms),
      reverseTransitionDuration: Duration(milliseconds: ms),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, a, __, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: c,
          child: ScaleTransition(
            scale: Tween(begin: 1.04, end: 1.0).animate(c),
            child: child,
          ),
        );
      },
    );

/// The new page rises from the bottom behind a wavy edge, like water.
Route<T> waveRoute<T>(Widget page, {int ms = 1100, String? name}) => PageRouteBuilder<T>(
      settings: RouteSettings(name: name),
      transitionDuration: Duration(milliseconds: ms),
      reverseTransitionDuration: const Duration(milliseconds: 500),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, a, __, child) => AnimatedBuilder(
        animation: a,
        child: child,
        builder: (_, child) => ClipPath(
          clipper: WaveClipper(Curves.easeInOutCubic.transform(a.value)),
          child: child,
        ),
      ),
    );

/// For content inside a page pushed with [waveRoute]: fades in once the
/// wave has covered the screen.
Animation<double> afterRoute(BuildContext context, {double start = 0.6}) {
  final a = ModalRoute.of(context)?.animation ?? kAlwaysCompleteAnimation;
  return CurvedAnimation(
      parent: a, curve: Interval(start, 1, curve: Curves.easeOut));
}

// ------------------------------------------------------------------ sheets

Future<T?> showOSheet<T>(BuildContext context,
    {required Widget Function(BuildContext) builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (ctx) => Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      padding: EdgeInsets.fromLTRB(
          20, 14, 20, 20 + MediaQuery.of(ctx).padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: CircleIconButton(
                icon: Icons.close_rounded,
                size: 30,
                onTap: () => Navigator.pop(ctx)),
          ),
          builder(ctx),
        ],
      ),
    ),
  );
}

class WheelPicker extends StatefulWidget {
  const WheelPicker({
    super.key,
    required this.values,
    required this.initial,
    required this.onChanged,
    this.suffix = '',
  });
  final List<int> values;
  final int initial;
  final ValueChanged<int> onChanged;
  final String suffix;

  @override
  State<WheelPicker> createState() => _WheelPickerState();
}

class _WheelPickerState extends State<WheelPicker> {
  late final FixedExtentScrollController _c;
  late int _sel;

  @override
  void initState() {
    super.initState();
    _sel = math.max(0, widget.values.indexOf(widget.initial));
    _c = FixedExtentScrollController(initialItem: _sel);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 170,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 170,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFFE8F2FF),
              borderRadius: BorderRadius.circular(22),
            ),
          ),
          ListWheelScrollView.useDelegate(
            controller: _c,
            itemExtent: 44,
            perspective: 0.004,
            diameterRatio: 1.6,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: (i) {
              HapticFeedback.selectionClick();
              setState(() => _sel = i);
              widget.onChanged(widget.values[i]);
            },
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: widget.values.length,
              builder: (_, i) => Center(
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 150),
                  style: oText(i == _sel ? 22 : 18,
                      c: i == _sel ? OC.blue : const Color(0xFFB0BCCB)),
                  child: Text('${widget.values[i]}${widget.suffix}'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- numbers

/// Counts smoothly to [minutes] whenever it changes.
class CountMinutes extends StatelessWidget {
  const CountMinutes(this.minutes, {super.key, required this.style, this.ms = 1200});
  final int minutes;
  final TextStyle style;
  final int ms;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: minutes.toDouble()),
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => Text(fmtMin(v), style: style),
      );
}

/// Swaps text with a short vertical roll.
class RollText extends StatelessWidget {
  const RollText(this.text,
      {super.key, required this.style, this.up = true, this.alignment = Alignment.center});
  final String text;
  final TextStyle style;
  final bool up;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        layoutBuilder: (current, previous) => Stack(
          alignment: alignment,
          children: [...previous, if (current != null) current],
        ),
        transitionBuilder: (child, a) {
          final incoming = child.key == ValueKey(text);
          final dy = (incoming ? 0.5 : -0.5) * (up ? 1 : -1);
          return ClipRect(
            child: SlideTransition(
              position: Tween(begin: Offset(0, dy), end: Offset.zero).animate(a),
              child: FadeTransition(opacity: a, child: child),
            ),
          );
        },
        child: Text(text, key: ValueKey(text), style: style),
      );
}

// ------------------------------------------------------------------ clouds

/// Soft white clouds drifting across a sky background.
class DriftingClouds extends StatelessWidget {
  const DriftingClouds({super.key, this.opacity = 1});
  final double opacity;

  @override
  Widget build(BuildContext context) => PainterClock(
        builder: (_, clock) => CustomPaint(
          size: Size.infinite,
          painter: _CloudsPainter(clock, opacity),
        ),
      );
}

class _CloudsPainter extends CustomPainter {
  _CloudsPainter(this.clock, this.opacity) : super(repaint: clock);
  final ValueListenable<double> clock;
  final double opacity;

  static const _clouds = [
    // y (fraction), scale, speed, x offset, alpha
    (0.12, 0.9, 9.0, 0.1, 0.55),
    (0.30, 0.6, 14.0, 0.7, 0.45),
    (0.48, 1.2, 6.0, 0.35, 0.4),
    (0.66, 0.7, 11.0, 0.9, 0.5),
    (0.82, 1.0, 8.0, 0.05, 0.45),
    (0.95, 0.8, 12.0, 0.55, 0.5),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    for (final c in _clouds) {
      final w = size.width + 240;
      final x = ((c.$4 * w + t * c.$3) % w) - 120;
      final y = c.$1 * size.height + math.sin(t * 0.6 + c.$4 * 9) * 4;
      final p = Paint()..color = Colors.white.withValues(alpha: c.$5 * opacity);
      final s = c.$2 * 34;
      canvas.drawCircle(Offset(x, y), s, p);
      canvas.drawCircle(Offset(x - s * 1.1, y + s * 0.35), s * 0.7, p);
      canvas.drawCircle(Offset(x + s * 1.1, y + s * 0.3), s * 0.75, p);
      canvas.drawRRect(
        RRect.fromLTRBR(x - s * 1.7, y + s * 0.2, x + s * 1.8, y + s * 1.05,
            Radius.circular(s)),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_CloudsPainter old) => false;
}
