import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../home.dart';
import '../auth.dart';
import '../mascot.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';

// ===================================================================== GOAL

/// Waterllama's "Calculate your goal": a sky page that rises in on a wave,
/// with a sleeping mascot drifting among the clouds.
class GoalPage extends StatefulWidget {
  const GoalPage({super.key});

  @override
  State<GoalPage> createState() => _GoalPageState();
}

class _GoalPageState extends State<GoalPage> {
  final s = OruvState.i;
  bool _custom = false;

  bool get _touched =>
      _custom ||
      s.age != null ||
      s.screenTime != null ||
      s.bedtime != null;
  bool get _complete =>
      _custom ||
      (s.age != null && s.screenTime != null && s.mainFocus != null && s.bedtime != null);

  int get _goal => _custom ? s.goal : (_touched ? s.recommendedGoal() : 150);

  void _done() {
    s.goal = _goal;
    Navigator.pushReplacement(context, fadeRoute(const FeelBestPage(), name: 'Feel your best'));
  }

  Future<void> _options(String title, List<(String, IconData)> opts,
      String? current, ValueChanged<String> set) async {
    final r = await showOSheet<String>(context, builder: (ctx) {
      return Column(
        children: [
          Text(title, style: oText(20)),
          const SizedBox(height: 16),
          for (final o in opts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Pressable(
                scale: 0.97,
                onTap: () => Navigator.pop(ctx, o.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: current == o.$1 ? const Color(0xFFE5F0FF) : OC.field,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: current == o.$1 ? OC.blue : Colors.transparent,
                        width: 1.5),
                  ),
                  child: Row(children: [
                    Expanded(child: Text(o.$1, style: oText(15, w: FontWeight.w700))),
                    Icon(o.$2, color: current == o.$1 ? OC.blue : OC.inkSoft, size: 22),
                  ]),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text("Your answers stay on your phone",
              style: oText(11, c: OC.muted, w: FontWeight.w600)),
        ],
      );
    });
    if (r != null) setState(() => set(r));
  }

  Future<void> _age() async {
    var v = s.age ?? 25;
    final ok = await showOSheet<bool>(context, builder: (ctx) {
      return Column(children: [
        Text('Your age', style: oText(20)),
        const SizedBox(height: 10),
        WheelPicker(
          values: List.generate(68, (i) => i + 13),
          initial: v,
          suffix: '  yrs',
          onChanged: (x) => v = x,
        ),
        const SizedBox(height: 6),
        Text("Your answers stay on your phone",
            style: oText(11, c: OC.muted, w: FontWeight.w600)),
        const SizedBox(height: 16),
        PillButton(
            label: 'Done', caps: true, height: 46, fontSize: 14,
            onTap: () => Navigator.pop(ctx, true)),
      ]);
    });
    if (ok == true) setState(() => s.age = v);
  }

  Future<void> _customGoal() async {
    var v = _goal;
    final ok = await showOSheet<bool>(context, builder: (ctx) {
      return Column(children: [
        Text('Custom daily goal', style: oText(20)),
        const SizedBox(height: 10),
        WheelPicker(
          values: List.generate(48, (i) => (i + 1) * 10),
          initial: (v / 10).round() * 10,
          suffix: ' min',
          onChanged: (x) => v = x,
        ),
        const SizedBox(height: 16),
        PillButton(
            label: 'Done', caps: true, height: 46, fontSize: 14,
            onTap: () => Navigator.pop(ctx, true)),
      ]);
    });
    if (ok == true) {
      setState(() {
        _custom = true;
        s.goal = v;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = afterRoute(context);
    final rows = [
      ('Age', s.age == null ? null : '${s.age} years', Icons.cake_rounded, _age),
      (
        'Daily screen time',
        s.screenTime,
        Icons.phone_iphone_rounded,
        () => _options('Daily screen time', const [
              ('Under 2 hours', Icons.sentiment_satisfied_rounded),
              ('2 – 4 hours', Icons.sentiment_neutral_rounded),
              ('4 – 6 hours', Icons.sentiment_dissatisfied_rounded),
              ('6+ hours', Icons.sentiment_very_dissatisfied_rounded),
            ], s.screenTime, (v) => s.screenTime = v)
      ),
      (
        'Main focus',
        s.mainFocus,
        Icons.center_focus_strong_rounded,
        () => _options('Main focus', const [
              ('Deep work & career', Icons.laptop_mac_rounded),
              ('Studying', Icons.school_rounded),
              ('Mornings', Icons.wb_sunny_rounded),
              ('Sleep', Icons.bedtime_rounded),
              ('Family & friends', Icons.favorite_rounded),
            ], s.mainFocus, (v) => s.mainFocus = v)
      ),
      (
        'Phone at bedtime',
        s.bedtime,
        Icons.bedtime_rounded,
        () => _options('Phone at bedtime', const [
              ('Rarely', Icons.nights_stay_outlined),
              ('Sometimes', Icons.nights_stay_rounded),
              ('Often', Icons.phone_iphone_rounded),
              ('Every night', Icons.local_fire_department_rounded),
            ], s.bedtime, (v) => s.bedtime = v)
      ),
    ];

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFD8ECFF), OC.skyDeep],
          ),
        ),
        child: Stack(
          children: [
            const Positioned.fill(child: DriftingClouds()),
            const Positioned(
                left: 0, right: 0, top: 70, height: 150, child: _FloatingMascot()),
            SafeArea(
              child: FadeTransition(
                opacity: content,
                child: Column(
                  children: [
                    SizedBox(
                      height: 40,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 14),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 350),
                            transitionBuilder: (c, a) => ScaleTransition(
                                scale: CurvedAnimation(
                                    parent: a, curve: Curves.easeOutBack),
                                child: c),
                            child: _complete
                                ? PillButton(
                                    key: const ValueKey('done'),
                                    label: 'Done',
                                    caps: true,
                                    height: 32,
                                    fontSize: 11,
                                    onTap: _done)
                                : Pressable(
                                    key: const ValueKey('skip'),
                                    onTap: _done,
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Text('Skip',
                                          style: oText(13,
                                              c: OC.navy.withValues(alpha: 0.5),
                                              w: FontWeight.w900)),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 150),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: Row(
                        key: ValueKey(_touched),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_touched ? 'Recommended goal' : 'Common goal',
                              style: oText(12, c: OC.blueDeep, w: FontWeight.w800)),
                          const SizedBox(width: 4),
                          Icon(
                              _touched
                                  ? Icons.check_circle_rounded
                                  : Icons.info_rounded,
                              size: 14,
                              color: OC.blueDeep),
                        ],
                      ),
                    ),
                    CountMinutes(_goal,
                        ms: 900, style: oText(54, c: OC.navy, w: FontWeight.w900)),
                    Text(_touched ? 'Your daily focus goal' : 'Calculate your goal',
                        style: oText(16, c: OC.navy.withValues(alpha: 0.75))),
                    const SizedBox(height: 26),
                    for (var i = 0; i < rows.length; i++)
                      Enter(
                        delay: Duration(milliseconds: 900 + i * 90),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(56, 0, 56, 10),
                          child: _GoalRow(
                            label: rows[i].$1,
                            value: rows[i].$2,
                            icon: rows[i].$3,
                            onTap: rows[i].$4,
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Pressable(
                      onTap: _customGoal,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text('Custom goal',
                            style: oText(13,
                                c: OC.navy.withValues(alpha: 0.55),
                                w: FontWeight.w900)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalRow extends StatelessWidget {
  const _GoalRow(
      {required this.label, required this.value, required this.icon, required this.onTap});
  final String label;
  final String? value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final set = value != null;
    return Pressable(
      scale: 0.96,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        height: 50,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: set ? 0.92 : 0.45),
          borderRadius: BorderRadius.circular(25),
        ),
        child: Row(children: [
          Expanded(
            child: RollText(value ?? label,
                alignment: Alignment.centerLeft,
                style: oText(14,
                    c: set ? OC.navy : OC.navy.withValues(alpha: 0.6),
                    w: FontWeight.w800)),
          ),
          Icon(icon, size: 20, color: set ? OC.blue : OC.navy.withValues(alpha: 0.5)),
        ]),
      ),
    );
  }
}

class _FloatingMascot extends StatelessWidget {
  const _FloatingMascot();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      return ClockBuilder(builder: (_, t) {
        final x = c.maxWidth / 2 - 60 + math.sin(t * 0.45) * (c.maxWidth * 0.17);
        final y = 10 + math.sin(t * 1.2) * 8;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: x,
              top: y,
              width: 120,
              height: 130,
              child: Transform.rotate(
                angle: math.sin(t * 0.8) * 0.09,
                child: const Mascot(face: MascotFace.sleepy, pose: MascotPose.cheer),
              ),
            ),
            // Floating z's.
            for (var i = 0; i < 3; i++)
              Builder(builder: (_) {
                final p = ((t * 0.5) + i / 3) % 1;
                return Positioned(
                  left: x + 92 + p * 26 + math.sin(p * 6) * 4,
                  top: y + 10 - p * 40,
                  child: Opacity(
                    opacity: math.sin(p * math.pi),
                    child: Text('z',
                        style: oText(12 + p * 8, c: OC.navy.withValues(alpha: 0.6))),
                  ),
                );
              }),
          ],
        );
      });
    });
  }
}

// =============================================================== FEEL BEST

class FeelBestPage extends StatelessWidget {
  const FeelBestPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OC.bg,
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 40),
            Enter(
              child: Text('Feel your best\nevery day',
                  textAlign: TextAlign.center, style: oText(28, h: 1.15)),
            ),
            const SizedBox(height: 26),
            Expanded(
              child: LayoutBuilder(builder: (context, c) {
                final w = c.maxWidth / 2 + 6;
                final h = math.min(c.maxHeight - 20, 400.0);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 14,
                      top: 28,
                      width: w,
                      height: h - 28,
                      child: Enter(
                        delay: const Duration(milliseconds: 150),
                        offset: const Offset(-120, 0),
                        curve: Curves.easeOutBack,
                        child: const _CompareCard(
                          title: 'When\ndistracted',
                          items: ['Doomscrolling at night', 'Scattered attention', 'Guilt over lost hours'],
                          good: false,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 14,
                      top: 0,
                      width: w,
                      height: h,
                      child: Enter(
                        delay: const Duration(milliseconds: 320),
                        offset: const Offset(140, 0),
                        curve: Curves.easeOutBack,
                        child: const _CompareCard(
                          title: 'When\nfocused',
                          items: ['Wake up rested', 'Deep, calm work', 'More time for people'],
                          good: true,
                        ),
                      ),
                    ),
                    Positioned(
                      left: c.maxWidth / 2 - 30,
                      top: h * 0.62,
                      child: Enter(
                        delay: const Duration(milliseconds: 700),
                        scale: 0.3,
                        curve: Curves.elasticOut,
                        duration: const Duration(milliseconds: 900),
                        child: ClockBuilder(
                          builder: (_, t) => Transform.translate(
                            offset: Offset(math.sin(t * 4) * 3, 0),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.12),
                                      blurRadius: 10)
                                ],
                              ),
                              child: const Icon(Icons.arrow_forward_rounded,
                                  color: OC.ink, size: 22),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }),
            ),
            const SizedBox(height: 24),
            PillButton(
              label: 'Feel my best!',
              onTap: () => Navigator.pushReplacement(
                  context, fadeRoute(const AnalyzingPage(), name: 'Analyzing')),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}

class _CompareCard extends StatelessWidget {
  const _CompareCard({required this.title, required this.items, required this.good});
  final String title;
  final List<String> items;
  final bool good;

  @override
  Widget build(BuildContext context) {
    final fg = good ? OC.blue : Colors.white;
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: good
                ? const [Color(0xFFE3F2FF), Color(0xFFB4DCFF)]
                : const [Color(0xFF9D8CFB), Color(0xFFC9BEFF)],
          ),
        ),
        child: Stack(
          children: [
            Padding(
              // The focused card overlaps the right edge of the distracted one.
              padding: EdgeInsets.fromLTRB(14, 18, good ? 12 : 46, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: oText(19, c: fg, h: 1.1, w: FontWeight.w900)),
                  const SizedBox(height: 12),
                  for (var i = 0; i < items.length; i++)
                    Enter(
                      delay: Duration(milliseconds: (good ? 650 : 450) + i * 120),
                      offset: const Offset(0, 10),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 18,
                              height: 18,
                              margin: const EdgeInsets.only(top: 1),
                              decoration: BoxDecoration(
                                color: good ? OC.blue : Colors.transparent,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(good ? Icons.check_rounded : Icons.close_rounded,
                                  size: good ? 13 : 16,
                                  color: good ? Colors.white : OC.ink.withValues(alpha: 0.6)),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(items[i],
                                  style: oText(12.5,
                                      c: good ? OC.ink : Colors.white,
                                      w: FontWeight.w700,
                                      h: 1.25)),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              left: good ? 10 : -34,
              right: good ? -30 : 44,
              bottom: -26,
              height: 170,
              child: good
                  ? const Mascot(pose: MascotPose.idea, face: MascotFace.wow)
                  : const Mascot(pose: MascotPose.phone, face: MascotFace.dizzy),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================== ANALYZING

class AnalyzingPage extends StatefulWidget {
  const AnalyzingPage({super.key});

  @override
  State<AnalyzingPage> createState() => _AnalyzingPageState();
}

class _AnalyzingPageState extends State<AnalyzingPage> with TickerProviderStateMixin {
  static const _steps = [
    ('Analyzing your habits', Color(0xFF3AA0FF)),
    ('Personalizing your shields', OC.blue),
    ('Waking up Oru', OC.pink),
  ];
  late final _cs = [
    for (final ms in [1900, 2100, 1500])
      AnimationController(vsync: this, duration: Duration(milliseconds: ms))
  ];

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    await Future.delayed(const Duration(milliseconds: 500));
    for (final c in _cs) {
      if (!mounted) return;
      await c.forward();
      HapticFeedback.lightImpact();
    }
    await Future.delayed(const Duration(milliseconds: 700));
    if (mounted) {
      Navigator.pushReplacement(context, fadeRoute(const SaveProgressPage(), name: 'Save progress'));
    }
  }

  @override
  void dispose() {
    for (final c in _cs) {
      c.dispose();
    }
    super.dispose();
  }

  /// Progress that hesitates in the middle, like it's really thinking.
  double _ease(double v) {
    if (v < 0.35) return Curves.easeOut.transform(v / 0.35) * 0.45;
    if (v < 0.55) return 0.45 + (v - 0.35) / 0.2 * 0.05;
    return 0.5 + Curves.easeInOut.transform((v - 0.55) / 0.45) * 0.5;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OC.bg,
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 60),
            SizedBox(
              width: 300,
              height: 300,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  PainterClock(
                    builder: (_, clock) => CustomPaint(
                        size: const Size(300, 300), painter: _DotRingPainter(clock)),
                  ),
                  const SizedBox(width: 92, height: 100, child: Mascot(face: MascotFace.wow)),
                ],
              ),
            ),
            const SizedBox(height: 50),
            for (var i = 0; i < _steps.length; i++)
              Padding(
                padding: const EdgeInsets.fromLTRB(44, 0, 44, 22),
                child: AnimatedBuilder(
                  animation: _cs[i],
                  builder: (_, __) {
                    final v = _ease(_cs[i].value);
                    final done = _cs[i].isCompleted;
                    final color = _steps[i].$2;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_steps[i].$1,
                            style: oText(13, c: color, w: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Row(children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: Stack(children: [
                                Container(height: 9, color: color.withValues(alpha: 0.13)),
                                FractionallySizedBox(
                                  widthFactor: v,
                                  child: Container(height: 9, color: color),
                                ),
                              ]),
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 30,
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 350),
                              transitionBuilder: (c, a) => ScaleTransition(
                                  scale: CurvedAnimation(
                                      parent: a, curve: Curves.elasticOut),
                                  child: c),
                              child: done
                                  ? Container(
                                      key: const ValueKey('ok'),
                                      width: 20,
                                      height: 20,
                                      decoration: BoxDecoration(
                                          color: color, shape: BoxShape.circle),
                                      child: const Icon(Icons.check_rounded,
                                          size: 14, color: Colors.white),
                                    )
                                  : Text('${(v * 100).round()}%',
                                      key: const ValueKey('pct'),
                                      style: oText(10, c: OC.muted, w: FontWeight.w800)),
                            ),
                          ),
                        ]),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DotRingPainter extends CustomPainter {
  _DotRingPainter(this.clock) : super(repaint: clock);
  final ValueListenable<double> clock;

  static const _palette = [
    Color(0xFF7CC4FF),
    Color(0xFF1273EB),
    Color(0xFF8B7CF6),
    Color(0xFFF062A8),
  ];

  Color _at(double p) {
    p = p % 1;
    final i = (p * _palette.length).floor();
    final f = p * _palette.length - i;
    return Color.lerp(_palette[i], _palette[(i + 1) % _palette.length], f)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final c = size.center(Offset.zero);
    const rings = [(66.0, 12), (90.0, 16), (114.0, 20), (138.0, 24)];
    for (var r = 0; r < rings.length; r++) {
      final (radius, n) = rings[r];
      for (var i = 0; i < n; i++) {
        final a = i / n * math.pi * 2 + r * 0.3 + t * 0.22 * (r.isEven ? 1 : -1);
        final wave = 0.5 + 0.5 * math.sin(a * 3 - t * 2.4 + r);
        final dot = 2.2 + wave * (2.4 + r * 0.7);
        final breathe = radius + math.sin(t * 2 + r) * 3;
        canvas.drawCircle(
          c + Offset(math.cos(a) * breathe, math.sin(a) * breathe),
          dot,
          Paint()
            ..color = _at(a / (math.pi * 2) + t * 0.12 + r * 0.08)
                .withValues(alpha: 0.45 + wave * 0.55),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_DotRingPainter old) => false;
}

// ============================================================ SAVE PROGRESS

class SaveProgressPage extends StatefulWidget {
  const SaveProgressPage({super.key, this.signIn = false});

  /// Opened from "Already have an account? Sign in" on the splash.
  final bool signIn;

  @override
  State<SaveProgressPage> createState() => _SaveProgressPageState();
}

class _SaveProgressPageState extends State<SaveProgressPage> {
  bool _busy = false;

  /// The preview has no accounts: go straight home.
  Future<void> _previewGo() async {
    await OruvState.i.createStarterShields();
    OruvState.i.startPendingFirstShield();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(context, fadeRoute(const HomePage(), ms: 700, name: 'Home'), (_) => false);
  }

  /// Signing in is all this page does. The app root notices the new session,
  /// saves onboarding answers, loads the user's data and opens home.
  Future<void> _run(Future<void> Function() signIn) async {
    if (!OruvAuth.available) return _previewGo();
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await signIn();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget btn(String label, IconData icon, Color bg, Color fg, VoidCallback onTap, {bool outline = false}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Pressable(
            scale: 0.96,
            onTap: _busy ? null : onTap,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: _busy ? 0.5 : 1,
              child: Container(
                height: 52,
                margin: const EdgeInsets.symmetric(horizontal: 30),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(26),
                  border: outline ? Border.all(color: const Color(0xFFDDE3EA), width: 1.5) : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: fg, size: 22),
                    const SizedBox(width: 10),
                    Text(label, style: oText(15, c: fg, w: FontWeight.w800)),
                  ],
                ),
              ),
            ),
          ),
        );

    return Scaffold(
      backgroundColor: OC.bg,
      body: SafeArea(
        child: Column(
          children: [
            if (widget.signIn)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 0, 0),
                  child: CircleIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.pop(context)),
                ),
              )
            else
              const SizedBox(height: 30),
            const Expanded(
              child: Enter(
                scale: 0.8,
                curve: Curves.easeOutBack,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 70),
                  child: Mascot(pose: MascotPose.envelope),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Enter(
              delay: const Duration(milliseconds: 150),
              child: Text(widget.signIn ? 'Welcome back' : 'Save your progress', style: oText(26)),
            ),
            const SizedBox(height: 8),
            Enter(
              delay: const Duration(milliseconds: 220),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 50),
                child: Text(
                  widget.signIn
                      ? 'Sign in to pick up your shields and streak.'
                      : 'Create a free account so Oru can keep your streak and shields safe.',
                  textAlign: TextAlign.center,
                  style: oText(14, c: OC.inkSoft, w: FontWeight.w600, h: 1.35),
                ),
              ),
            ),
            const SizedBox(height: 28),
            Enter(
              delay: const Duration(milliseconds: 300),
              child: Column(children: [
                btn('Continue with Apple', Icons.apple, Colors.black, Colors.white,
                    () => _run(() => OruvAuth.apple(context))),
                btn('Continue with Google', Icons.g_mobiledata_rounded, Colors.white, OC.ink,
                    () => _run(() => OruvAuth.google(context)),
                    outline: true),
                btn('Continue with Email', Icons.mail_rounded, OC.blue, Colors.white,
                    () => _run(() => showEmailAuth(context, startWithSignIn: widget.signIn))),
              ]),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(10),
                child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
              )
            else
              const SizedBox(height: 42),
            const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }
}
