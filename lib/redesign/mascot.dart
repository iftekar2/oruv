import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// "Oru", the cloud mascot, drawn entirely in code.
///
/// It can render in full colour or as a light silhouette that fills from the
/// feet up with coloured liquid layers (one per focus session), like the
/// Waterllama character fills with drinks.

enum MascotPose { idle, coffee, laptop, envelope, idea, cheer, phone }

enum MascotFace { happy, sleepy, dizzy, wow }

class FillLayer {
  final Color color;
  final double amount; // fraction of the full height
  const FillLayer(this.color, this.amount);
}

class MascotColors {
  static const body = Color(0xFF1273EB);
  static const arm = Color(0xFF0D63DD);
  static const legLight = Color(0xFF3A90F7);
  static const legDark = Color(0xFF0E5FD6);
  static const ink = Color(0xFF0B1B33);
  static const silhouette = Color(0xFFE6EBF2);
  static const silhouetteFace = Color(0xFFC6D0DD);
}

class Mascot extends StatefulWidget {
  const Mascot({
    super.key,
    this.pose = MascotPose.idle,
    this.face = MascotFace.happy,
    this.silhouette = false,
    this.colorReveal,
    this.layers = const [],
    this.fill = 0,
    this.slosh = 0,
    this.animate = true,
    this.flipX = false,
    this.highlight,
  });

  /// Index of a fill layer to spotlight; the others fade back.
  final int? highlight;

  final MascotPose pose;
  final MascotFace face;
  final bool silhouette;

  /// 0 = silhouette, 1 = full colour. Overrides [silhouette] when set.
  final double? colorReveal;
  final List<FillLayer> layers;

  /// Total fill level 0..1, clipped to the sum of [layers].
  final double fill;

  /// 0..1 extra wave height, used right after something is added.
  final double slosh;
  final bool animate;
  final bool flipX;

  @override
  State<Mascot> createState() => _MascotState();
}

class _MascotState extends State<Mascot> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _clock = ValueNotifier<double>(0);
  final double _offset = math.Random().nextDouble() * 10;

  @override
  void initState() {
    super.initState();
    _clock.value = _offset;
    _ticker = createTicker((e) => _clock.value = _offset + e.inMicroseconds / 1e6);
    if (widget.animate) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: MascotPainter(
          clock: _clock,
          pose: widget.pose,
          face: widget.face,
          reveal: widget.colorReveal ?? (widget.silhouette ? 0 : 1),
          layers: widget.layers,
          fill: widget.fill,
          slosh: widget.slosh,
          animate: widget.animate,
          flipX: widget.flipX,
          highlight: widget.highlight,
        ),
      ),
    );
  }
}

class MascotPainter extends CustomPainter {
  MascotPainter({
    required this.clock,
    required this.pose,
    required this.face,
    required this.reveal,
    required this.layers,
    required this.fill,
    required this.slosh,
    required this.animate,
    required this.flipX,
    this.highlight,
  }) : super(repaint: clock);

  final int? highlight;

  final ValueListenable<double> clock;
  final MascotPose pose;
  final MascotFace face;
  final double reveal;
  final List<FillLayer> layers;
  final double fill;
  final double slosh;
  final bool animate;
  final bool flipX;

  static const vw = 200.0, vh = 230.0;
  static const fillBottom = 213.0, fillTop = 24.0;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final s = math.min(size.width / vw, size.height / vh);
    canvas.save();
    canvas.translate((size.width - vw * s) / 2, (size.height - vh * s) / 2);
    canvas.scale(s);
    if (flipX) {
      canvas.translate(vw, 0);
      canvas.scale(-1, 1);
    }

    final bob = animate ? math.sin(t * 2.2) * 2.2 : 0.0;
    final wig = animate ? math.sin(t * 3.1) * 0.13 : 0.0;
    final blink = animate ? _blink(t) : 0.0;
    const bounds = Rect.fromLTWH(-30, -30, vw + 60, vh + 60);

    if (reveal < 1) {
      canvas.saveLayer(bounds, Paint());
      _figure(canvas, bob, wig, sil: true);
      _fill(canvas, t);
      canvas.restore();
      final fy = fillBottom - _total() * (fillBottom - fillTop);
      final faceColor = fy < 82
          ? MascotColors.ink.withValues(alpha: 0.8)
          : MascotColors.silhouetteFace;
      _face(canvas, bob, blink, faceColor);
    }
    if (reveal > 0) {
      canvas.saveLayer(
          bounds, Paint()..color = Color.fromRGBO(0, 0, 0, reveal.clamp(0, 1)));
      _figure(canvas, bob, wig, sil: false);
      _face(canvas, bob, blink, MascotColors.ink);
      canvas.restore();
    }
    canvas.restore();
  }

  double _total() {
    if (layers.isEmpty) return fill.clamp(0, 1);
    final sum = layers.fold<double>(0, (a, l) => a + l.amount);
    return math.min(fill, sum).clamp(0, 1);
  }

  double _blink(double t) {
    const period = 4.1;
    final p = t % period;
    if (p < 0.16) return math.sin(p / 0.16 * math.pi);
    if ((t ~/ period) % 3 == 0 && p > 0.3 && p < 0.46) {
      return math.sin((p - 0.3) / 0.16 * math.pi);
    }
    return 0;
  }

  Paint _p(Color c, bool sil) => Paint()
    ..color = sil ? MascotColors.silhouette : c
    ..isAntiAlias = true;

  // ---------------------------------------------------------------- figure

  void _figure(Canvas canvas, double bob, double wig, {required bool sil}) {
    // Legs stay planted; everything above them breathes.
    _legs(canvas, sil);

    canvas.save();
    canvas.translate(0, bob);

    // Arms that hang at the sides sit behind the body.
    for (final a in _sideArms(sil)) {
      _arm(canvas, a.$1, a.$2, sil);
    }

    final body = _p(MascotColors.body, sil);
    for (final c in _bodyCircles) {
      canvas.drawCircle(Offset(c.$1, c.$2), c.$3, body);
    }

    _antenna(canvas, wig, sil);
    // In the filled silhouette a held prop and its hand sink into the body
    // colour, so Oru just lets both arms hang instead of losing one.
    if (!sil || pose == MascotPose.cheer) _prop(canvas, sil);
    canvas.restore();
  }

  static const _bodyCircles = [
    (100.0, 62.0, 36.0),
    (69.0, 74.0, 31.0),
    (132.0, 70.0, 31.0),
    (55.0, 104.0, 29.0),
    (146.0, 101.0, 29.0),
    (74.0, 130.0, 29.0),
    (126.0, 129.0, 29.0),
    (100.0, 100.0, 44.0),
    (100.0, 136.0, 26.0),
  ];

  void _legs(Canvas canvas, bool sil) {
    final l = _p(MascotColors.legLight, sil);
    final d = _p(MascotColors.legDark, sil);
    canvas.drawRRect(
        RRect.fromLTRBR(72, 135, 101, 205, const Radius.circular(10)), l);
    canvas.drawRRect(
        RRect.fromLTRBR(63, 194, 101, 213, const Radius.circular(9)), l);
    canvas.drawRRect(
        RRect.fromLTRBR(100, 135, 129, 205, const Radius.circular(10)), d);
    canvas.drawRRect(
        RRect.fromLTRBR(99, 194, 137, 213, const Radius.circular(9)), d);
  }

  List<(Offset, Offset)> _sideArms(bool sil) {
    const lDown = (Offset(52, 112), Offset(27, 160));
    const rDown = (Offset(148, 112), Offset(173, 160));
    if (sil && pose != MascotPose.cheer) return [lDown, rDown];
    switch (pose) {
      case MascotPose.idle:
        return [lDown, rDown];
      case MascotPose.coffee:
      case MascotPose.phone:
        return [lDown];
      case MascotPose.laptop:
      case MascotPose.envelope:
        return [rDown];
      case MascotPose.idea:
        return [];
      case MascotPose.cheer:
        return [
          (const Offset(56, 100), const Offset(22, 56)),
          (const Offset(144, 100), const Offset(178, 56)),
        ];
    }
  }

  void _arm(Canvas canvas, Offset from, Offset to, bool sil) {
    canvas.drawLine(
      from,
      to,
      _p(MascotColors.arm, sil)
        ..strokeWidth = 13
        ..strokeCap = StrokeCap.round,
    );
    _hand(canvas, to, (to - from) / (to - from).distance, sil);
  }

  void _hand(Canvas canvas, Offset at, Offset dir, bool sil, {double r = 10}) {
    canvas.drawCircle(at, r, _p(MascotColors.arm, sil));
    if (sil) return;
    final n = Offset(-dir.dy, dir.dx);
    final f = Paint()
      ..color = MascotColors.ink
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var k = -1; k <= 1; k++) {
      final st = at + n * (k * 4.2) + dir * 2;
      canvas.drawLine(st, st + dir * 7, f);
    }
  }

  void _antenna(Canvas canvas, double wig, bool sil) {
    canvas.save();
    canvas.translate(118, 31);
    canvas.rotate(wig);
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(6, -8, 18, -12, 26, -8)
      ..cubicTo(34, -4, 30, 8, 24, 4)
      ..cubicTo(18, 0, 26, -14, 42, -12);
    canvas.drawPath(
      path,
      Paint()
        ..color = sil ? MascotColors.silhouette : MascotColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = sil ? 3.4 : 2.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  void _prop(Canvas canvas, bool sil) {
    switch (pose) {
      case MascotPose.idle:
      case MascotPose.cheer:
        return;
      case MascotPose.coffee:
        final mug = RRect.fromLTRBR(116, 104, 146, 142, const Radius.circular(7));
        canvas.drawRRect(mug, _p(const Color(0xFFD9E8F1), sil));
        if (!sil) {
          canvas.drawRRect(
              RRect.fromLTRBR(120, 107, 142, 113, const Radius.circular(3)),
              Paint()..color = const Color(0xFF1D2433));
          // steam
          final steam = Paint()
            ..color = const Color(0xFFB9CBE0)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round;
          final t = clock.value;
          for (var i = 0; i < 2; i++) {
            final x = 126.0 + i * 9;
            final dy = (t * 12 + i * 6) % 12;
            final p = Path()
              ..moveTo(x, 100 - dy)
              ..quadraticBezierTo(x - 4, 95 - dy, x, 90 - dy)
              ..quadraticBezierTo(x + 4, 85 - dy, x, 80 - dy);
            canvas.drawPath(
                p,
                steam
                  ..color = const Color(0xFFB9CBE0)
                      .withValues(alpha: (1 - dy / 12) * 0.9));
          }
        }
        _hand(canvas, const Offset(146, 125), const Offset(-1, 0), sil, r: 12);
      case MascotPose.laptop:
        final lid = Path()
          ..moveTo(52, 94)
          ..lineTo(108, 90)
          ..lineTo(112, 124)
          ..lineTo(56, 128)
          ..close();
        canvas.drawPath(lid, _p(const Color(0xFF1C3557), sil));
        canvas.drawRRect(
            RRect.fromLTRBR(56, 124, 132, 131, const Radius.circular(3.5)),
            _p(const Color(0xFF1C3557), sil));
        if (!sil) {
          canvas.drawCircle(
              const Offset(82, 109), 5.5, Paint()..color = const Color(0xFF5FB2FF));
        }
        _hand(canvas, const Offset(56, 122), const Offset(1, 0), sil, r: 12);
      case MascotPose.envelope:
        canvas.save();
        canvas.translate(58, 140);
        canvas.rotate(-0.16);
        final r = Rect.fromCenter(center: Offset.zero, width: 54, height: 36);
        canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(4)),
            _p(const Color(0xFFF59E0B), sil));
        if (!sil) {
          final flap = Path()
            ..moveTo(r.left, r.top)
            ..lineTo(0, 4)
            ..lineTo(r.right, r.top)
            ..close();
          canvas.drawPath(flap, Paint()..color = const Color(0xFFFBC54A));
          final bottom = Path()
            ..moveTo(r.left, r.bottom)
            ..lineTo(-4, 0)
            ..lineTo(4, 0)
            ..lineTo(r.right, r.bottom)
            ..close();
          canvas.drawPath(bottom, Paint()..color = const Color(0xFFF7B32B));
        }
        canvas.restore();
        _hand(canvas, const Offset(64, 154), const Offset(0, -1), sil, r: 12);
      case MascotPose.idea:
        canvas.drawCircle(const Offset(100, 126), 18, _p(const Color(0xFFFFC83D), sil));
        canvas.drawRRect(
            RRect.fromLTRBR(93, 141, 107, 150, const Radius.circular(3)),
            _p(const Color(0xFF4A5568), sil));
        if (!sil) {
          canvas.drawPath(
            Path()
              ..moveTo(96, 140)
              ..lineTo(96, 128)
              ..cubicTo(90, 118, 104, 116, 100, 126)
              ..cubicTo(96, 132, 110, 122, 104, 128)
              ..lineTo(104, 140),
            Paint()
              ..color = MascotColors.ink
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..strokeCap = StrokeCap.round,
          );
          // glow pulse
          final g = 0.5 + 0.5 * math.sin(clock.value * 4);
          canvas.drawCircle(
              const Offset(100, 126),
              24 + g * 4,
              Paint()
                ..color = const Color(0xFFFFE27A).withValues(alpha: 0.25 * g));
        }
        _hand(canvas, const Offset(80, 130), const Offset(1, 0), sil, r: 11);
        _hand(canvas, const Offset(120, 130), const Offset(-1, 0), sil, r: 11);
      case MascotPose.phone:
        canvas.drawRRect(
            RRect.fromLTRBR(114, 104, 138, 146, const Radius.circular(5)),
            _p(const Color(0xFF1F2937), sil));
        if (!sil) {
          canvas.drawRRect(
              RRect.fromLTRBR(117, 108, 135, 140, const Radius.circular(3)),
              Paint()..color = const Color(0xFFFF6FB5));
        }
        _hand(canvas, const Offset(127, 142), const Offset(0, -1), sil, r: 11);
    }
  }

  // ------------------------------------------------------------------ face

  void _face(Canvas canvas, double bob, double blink, Color color) {
    canvas.save();
    canvas.translate(0, bob);
    final fill = Paint()..color = color;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round;
    const le = Offset(90, 74), re = Offset(109, 74);

    switch (face) {
      case MascotFace.happy:
        for (final e in [le, re]) {
          canvas.drawOval(
              Rect.fromCenter(
                  center: e, width: 5.6, height: math.max(1.2, 7.6 * (1 - blink))),
              fill);
        }
        canvas.drawPath(
            Path()
              ..moveTo(91, 86)
              ..quadraticBezierTo(100, 94, 111, 83),
            stroke);
      case MascotFace.sleepy:
        for (final e in [le, re]) {
          canvas.drawPath(
              Path()
                ..moveTo(e.dx - 4, e.dy)
                ..quadraticBezierTo(e.dx, e.dy + 4, e.dx + 4, e.dy),
              stroke..strokeWidth = 2.4);
        }
        canvas.drawPath(
            Path()
              ..moveTo(95, 87)
              ..quadraticBezierTo(100, 90, 105, 87),
            stroke);
      case MascotFace.dizzy:
        for (final e in [le, re]) {
          canvas.drawLine(e + const Offset(-3.5, -3.5), e + const Offset(3.5, 3.5),
              stroke..strokeWidth = 2.4);
          canvas.drawLine(e + const Offset(3.5, -3.5), e + const Offset(-3.5, 3.5),
              stroke);
        }
        canvas.drawPath(
            Path()
              ..moveTo(91, 88)
              ..quadraticBezierTo(94, 84, 97, 88)
              ..quadraticBezierTo(100, 92, 103, 88)
              ..quadraticBezierTo(106, 84, 109, 88),
            stroke);
      case MascotFace.wow:
        for (final e in [le, re]) {
          canvas.drawOval(
              Rect.fromCenter(
                  center: e, width: 7, height: math.max(1.2, 9 * (1 - blink))),
              fill);
          if (blink < 0.5) {
            canvas.drawCircle(e + const Offset(1.3, -1.6), 1.3,
                Paint()..color = Colors.white.withValues(alpha: 0.9));
          }
        }
        canvas.drawOval(
            Rect.fromCenter(center: const Offset(100, 89), width: 8, height: 10),
            fill);
    }
    canvas.restore();
  }

  // ------------------------------------------------------------------ fill

  void _fill(Canvas canvas, double t) {
    final total = _total();
    if (total <= 0.001) return;
    final list = layers.isEmpty ? [FillLayer(MascotColors.body, total)] : layers;
    final amp = 2.0 + slosh * 6;
    var acc = 0.0;
    for (var li = 0; li < list.length; li++) {
      final layer = list[li];
      final dim = highlight != null && highlight != li;
      final a0 = acc;
      final a1 = math.min(acc + layer.amount, total);
      acc += layer.amount;
      if (a1 <= a0) break;
      final yBottom = fillBottom - a0 * (fillBottom - fillTop) + 0.6;
      final yTop = fillBottom - a1 * (fillBottom - fillTop);
      final isTop = a1 >= total - 1e-6;
      final paint = Paint()
        ..color = dim ? layer.color.withValues(alpha: 0.25) : layer.color
        ..blendMode = BlendMode.srcATop;
      if (!isTop) {
        canvas.drawRect(Rect.fromLTRB(-20, yTop, vw + 20, yBottom), paint);
        continue;
      }
      final path = Path()..moveTo(-20, yBottom);
      for (var x = -20.0; x <= vw + 20; x += 4) {
        final y = yTop +
            math.sin(x / 18 + t * 3.2) * amp * 0.6 +
            math.sin(x / 9 - t * 2.1) * amp * 0.4;
        path.lineTo(x, y);
      }
      path
        ..lineTo(vw + 20, yBottom)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(MascotPainter old) =>
      old.pose != pose ||
      old.face != face ||
      old.reveal != reveal ||
      old.layers != layers ||
      old.fill != fill ||
      old.slosh != slosh ||
      old.highlight != highlight ||
      old.flipX != flipX;
}
