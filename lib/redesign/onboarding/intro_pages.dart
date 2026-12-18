import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../home_sections.dart';
import '../mascot.dart';
import '../native/shield_engine.dart';
import '../shield_widgets.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import '../app_picker.dart';
import 'goal_pages.dart';
import 'setup_pages.dart';

class _TopBar extends StatelessWidget {
  const _TopBar({this.onSkip});
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 40,
        child: Align(
          alignment: Alignment.centerRight,
          child: onSkip == null
              ? null
              : Pressable(
                  onTap: onSkip,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Text('Skip',
                        style: oText(13, c: OC.inkSoft, w: FontWeight.w800)),
                  ),
                ),
        ),
      );
}

// =================================================================== SPLASH

/// Waterllama's "Track your intake": the character drains to a silhouette,
/// fills up layer by layer in each mode's colour, then shows off its poses.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with TickerProviderStateMixin {
  static const total = 8200.0;
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 8200))
    ..forward();
  bool _confetti = false;

  static const _bands = [
    Modes.mindful,
    Modes.read,
    Modes.family,
    Modes.create,
    Modes.study,
    Modes.deep,
  ];
  static const _poses = [
    (MascotPose.coffee, Icons.coffee_rounded, Color(0xFF9A6644)),
    (MascotPose.laptop, Icons.laptop_mac_rounded, OC.blue),
    (MascotPose.envelope, Icons.mail_rounded, Color(0xFFF59E0B)),
    (MascotPose.idea, Icons.lightbulb_rounded, Color(0xFFF5B800)),
  ];
  static final _layers = [
    for (final m in _bands) FillLayer(m.color, 1 / _bands.length)
  ];

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (!_confetti && _c.value * total > 7500) {
        HapticFeedback.mediumImpact();
        setState(() => _confetti = true);
      }
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _seg(double ms, double a, double b) => ((ms - a) / (b - a)).clamp(0, 1);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OC.bg,
      body: Stack(
        children: [
          SafeArea(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final ms = _c.value * total;
                final intro = _seg(ms, 0, 900);
                final drain = _seg(ms, 900, 1500);
                final fill = Curves.easeInOut.transform(_seg(ms, 1500, 5600));
                final pop = _seg(ms, 5600, 6000);
                final inPoses = ms >= 6000 && ms < 7500;
                final poseIdx = inPoses ? ((ms - 6000) ~/ 375).clamp(0, 3) : -1;
                final done = ms >= 7500;

                // The icon above the title tracks what's filling.
                Widget icon;
                Object iconKey;
                if (done) {
                  iconKey = 'done';
                  icon = const Icon(Icons.celebration_rounded, color: OC.blue, size: 40);
                } else if (inPoses) {
                  final p = _poses[poseIdx];
                  iconKey = 'pose$poseIdx';
                  icon = Icon(p.$2, color: p.$3, size: 40);
                } else if (ms >= 1500 && ms < 5600) {
                  final b = (fill * _bands.length).floor().clamp(0, _bands.length - 1);
                  iconKey = 'band$b';
                  icon = Icon(_bands[b].icon, color: _bands[b].color, size: 40);
                } else {
                  iconKey = 'none';
                  icon = const SizedBox(width: 40, height: 40);
                }

                final mascotScale = 0.7 + 0.3 * Curves.elasticOut.transform(intro);
                final popScale = 1 + math.sin(pop * math.pi) * 0.06;

                final MascotPose pose = done
                    ? MascotPose.cheer
                    : inPoses
                        ? _poses[poseIdx].$1
                        : MascotPose.idle;
                final reveal = ms < 1500 ? 1 - drain : pop;

                return Column(
                  children: [
                    const SizedBox(height: 40),
                    SizedBox(
                      height: 50,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        transitionBuilder: (c, a) => ScaleTransition(
                          scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                          child: FadeTransition(opacity: a, child: c),
                        ),
                        child: KeyedSubtree(key: ValueKey(iconKey), child: icon),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Opacity(
                      opacity: intro,
                      child: Text('Reclaim your focus',
                          style: oText(26, c: OC.ink.withValues(alpha: 0.85))),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(40, 20, 40, 10),
                        child: Transform.scale(
                          scale: mascotScale * popScale,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, a) {
                              final incoming = child.key == ValueKey(pose);
                              final begin = incoming
                                  ? const Offset(0.9, 0)
                                  : const Offset(-0.9, 0);
                              if (poseIdx < 0 && !done) return child;
                              return SlideTransition(
                                position:
                                    Tween(begin: begin, end: Offset.zero).animate(a),
                                child: FadeTransition(opacity: a, child: child),
                              );
                            },
                            child: Mascot(
                              key: ValueKey(pose),
                              pose: pose,
                              face: done ? MascotFace.wow : MascotFace.happy,
                              colorReveal: reveal,
                              layers: _layers,
                              fill: fill,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Opacity(
                      opacity: intro,
                      child: Column(
                        children: [
                          PillButton(
                            label: 'Get started',
                            caps: true,
                            height: 48,
                            fontSize: 14,
                            onTap: ms < 700
                                ? null
                                : () => Navigator.pushReplacement(
                                    context, fadeRoute(const NamePage())),
                          ),
                          const SizedBox(height: 14),
                          Pressable(
                            onTap: () => Navigator.push(
                                context, fadeRoute(const SaveProgressPage(signIn: true))),
                            child: Text.rich(
                              TextSpan(children: [
                                const TextSpan(text: 'Already have an account? '),
                                TextSpan(
                                    text: 'Sign in',
                                    style: oText(13, c: OC.blue, w: FontWeight.w800)),
                              ]),
                              style: oText(13, c: OC.muted, w: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (_confetti) const Positioned.fill(child: Confetti()),
        ],
      ),
    );
  }
}

// ============================================================== FIRST FOCUS

/// Waterllama's "Add your first sip": pick what to protect, open the big
/// card, add it, and the mascot's feet fill up.
class FirstFocusPage extends StatefulWidget {
  const FirstFocusPage({super.key});

  @override
  State<FirstFocusPage> createState() => _FirstFocusPageState();
}

enum _FF { choose, configure, tryNow, locking }

/// "Your first shields": pick everything worth protecting, set each one's
/// time, days and apps (starting from a ready-made schedule), then
/// optionally lock the apps right away and watch Oru guard them.
class _FirstFocusPageState extends State<FirstFocusPage> with SingleTickerProviderStateMixin {
  final s = OruvState.i;
  _FF _stage = _FF.choose;
  final Set<String> _picks = {};
  List<StarterPlan> _plans = [];
  int _step = 0;
  int _dur = 1;
  bool _sheetUp = false;
  late final AnimationController _lock =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  static const _durations = [25, 50, 90];
  static const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  StarterPlan? get _plan => _plans.isEmpty ? null : _plans[_stage == _FF.configure ? _step : 0];
  ShieldTemplate? get _t => _plan?.template;
  List<BlockApp> get _apps => _plan?.apps ?? const [Apps.instagram, Apps.tiktok, Apps.youtube];

  /// On the phone the stand-in logos can't be blocked, so each shield needs
  /// the user's own picks.
  bool get _needsPicks => ShieldEngine.i.supported && !(_plan?.picked ?? false);

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 450), () {
      if (mounted) setState(() => _sheetUp = true);
    });
  }

  @override
  void dispose() {
    _lock.dispose();
    super.dispose();
  }

  void _next() => Navigator.pushReplacement(context, fadeRoute(const ShieldsPage()));

  /// From the question sheet to the first shield's setup.
  void _continue() {
    HapticFeedback.mediumImpact();
    _plans = [
      for (final t in ShieldTemplate.all)
        if (_picks.contains(t.key)) StarterPlan(t),
    ];
    s.mainFocus = _plans.first.template.focus;
    setState(() {
      _sheetUp = false;
      _step = 0;
      _stage = _FF.configure;
    });
  }

  /// Why this shield can't be saved yet, if anything.
  String? _problem(int i) {
    final p = _plans[i];
    if (p.days.isEmpty) return 'Pick at least one day';
    if (p.start == p.end) return 'Start and end can’t be the same time';
    for (var j = 0; j < _plans.length; j++) {
      final q = _plans[j];
      if (j == i || q.days.isEmpty) continue;
      if (schedulesOverlap(p.start, p.end, p.dayList, q.start, q.end, q.dayList)) {
        return 'Overlaps your ${q.template.name} (${fmtRange(q.start, q.end)}). Change the time or days.';
      }
    }
    final other = s.overlapping(
      start: p.start,
      end: p.end,
      days: p.dayList,
      ignoreNames: {for (final q in _plans) q.template.name},
    );
    if (other != null) return 'Overlaps your ${other.name} (${other.time}). Change the time or days.';
    return null;
  }

  Future<void> _pickTime(bool start) async {
    final p = _plan!;
    final v = await showTimeWheel(context, start ? 'Starts' : 'Ends', start ? p.start : p.end, p.template.color);
    if (v == null || !mounted) return;
    HapticFeedback.selectionClick();
    setState(() => start ? p.start = v : p.end = v);
  }

  Future<void> _chooseApps() async {
    HapticFeedback.selectionClick();
    final p = _plan!;
    if (ShieldEngine.i.supported && !await ShieldEngine.i.authorized()) {
      final ok = await s.requestScreenTime();
      if (!ok || !mounted) return;
    }
    if (!mounted) return;
    final picked = await showAppPicker(
      context,
      initial: p.apps,
      title: '${p.template.name} blocks',
      cta: 'Done',
      shieldId: OruvState.planSelectionId(p.template.key),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() {
      p.apps = picked;
      p.picked = true;
    });
  }

  /// Next shield, or on to "Try it now" after the last one.
  Future<void> _saveStep() async {
    if (_needsPicks) return _chooseApps();
    if (_problem(_step) != null) return;
    HapticFeedback.mediumImpact();
    if (_step + 1 < _plans.length) {
      final prev = _plans[_step], next = _plans[_step + 1];
      // Start the next shield with the same apps; most people block the same few.
      if (!next.picked && prev.picked) {
        next
          ..apps = prev.apps
          ..picked = true;
        if (ShieldEngine.i.supported) {
          await ShieldEngine.i.copySelection(
              OruvState.planSelectionId(prev.template.key), OruvState.planSelectionId(next.template.key));
        }
      }
      if (mounted) setState(() => _step++);
      return;
    }
    s.starterPlans = _plans;
    // The Quick shield starts with the first shield's apps.
    final first = _plans.first;
    s.onboardingApps = first.apps;
    if (ShieldEngine.i.supported) {
      await ShieldEngine.i.copySelection(OruvState.planSelectionId(first.template.key), OruvState.onboardingShieldId);
    }
    if (mounted) setState(() => _stage = _FF.tryNow);
  }

  void _back() {
    if (_stage == _FF.tryNow) return setState(() => _stage = _FF.configure);
    if (_step > 0) return setState(() => _step--);
    setState(() {
      _stage = _FF.choose;
      _sheetUp = true;
    });
  }

  void _start() {
    HapticFeedback.heavyImpact();
    s.lockFirstShield(_durations[_dur]);
    setState(() => _stage = _FF.locking);
    _lock.forward(from: 0);
    Future.delayed(const Duration(milliseconds: 3400), () {
      if (mounted) _next();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    final color = t?.color ?? OC.blue;
    final minutes = _durations[_dur];
    return Scaffold(
      backgroundColor: OC.bg,
      body: Stack(children: [
        SafeArea(
          child: Column(children: [
            Row(children: [
              if (_stage == _FF.configure || _stage == _FF.tryNow)
                Pressable(
                  onTap: _back,
                  child: const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 8, 8),
                    child: Icon(Icons.arrow_back_rounded, size: 22, color: OC.inkSoft),
                  ),
                ),
              Expanded(child: _TopBar(onSkip: _stage == _FF.locking ? null : _next)),
            ]),
            SizedBox(
              height: 84,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 380),
                transitionBuilder: (w, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
                    child: w,
                  ),
                ),
                child: switch (_stage) {
                  _FF.choose => Column(key: const ValueKey('a'), children: [
                      Text('Your first shields', style: oText(26)),
                    ]),
                  _FF.configure => Column(key: ValueKey('b$_step'), children: [
                      Text(t!.name, style: oText(26)),
                      const SizedBox(height: 4),
                      Text(
                          _plans.length == 1
                              ? 'When should Oru guard it?'
                              : 'Shield ${_step + 1} of ${_plans.length} · when should Oru guard it?',
                          style: oText(14, c: OC.inkSoft, w: FontWeight.w700)),
                    ]),
                  _FF.tryNow => Column(key: const ValueKey('c'), children: [
                      Text('Try it now?', style: oText(26)),
                      const SizedBox(height: 4),
                      Text('Lock ${appSummary(_apps)} for a bit.',
                          style: oText(14, c: OC.inkSoft, w: FontWeight.w700)),
                    ]),
                  _FF.locking => Column(key: const ValueKey('d'), children: [
                      CountMinutes(minutes, style: oText(34, c: color, w: FontWeight.w900, h: 1.1)),
                      Text('of focus, protected by Oru',
                          style: oText(14, c: OC.inkSoft, w: FontWeight.w700)),
                    ]),
                },
              ),
            ),
            Expanded(child: _stageArea(t, color, minutes)),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              child: switch (_stage) {
                _FF.configure => _configure(),
                _FF.tryNow => _tryNow(color, minutes),
                _ => const SizedBox(key: ValueKey('none'), height: 16),
              },
            ),
          ]),
        ),
        // Light backdrop + the question sheet.
        IgnorePointer(
          ignoring: !_sheetUp,
          child: AnimatedOpacity(
            opacity: _sheetUp ? 1 : 0,
            duration: const Duration(milliseconds: 300),
            child: Container(color: const Color(0xFF0B1B33).withValues(alpha: 0.12)),
          ),
        ),
        AnimatedSlide(
          offset: Offset(0, _sheetUp ? 0 : 1.05),
          duration: const Duration(milliseconds: 420),
          curve: _sheetUp ? Curves.easeOutCubic : Curves.easeInCubic,
          child: Align(alignment: Alignment.bottomCenter, child: _sheet()),
        ),
      ]),
    );
  }

  /// Time, days and apps for the shield at [_step].
  Widget _configure() {
    final p = _plan!;
    final color = p.template.color;
    final problem = _problem(_step);
    final last = _step + 1 == _plans.length;
    final ready = problem == null;
    Widget timeChip(String label, int v, bool start) => Expanded(
          child: Pressable(
            scale: 0.97,
            onTap: () => _pickTime(start),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              decoration: BoxDecoration(color: OC.field, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: oText(12, c: OC.inkSoft, w: FontWeight.w800)),
                Text(fmtClockMin(v), style: oText(18, w: FontWeight.w900)),
              ]),
            ),
          ),
        );
    return Padding(
      key: ValueKey('cfg$_step'),
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Column(children: [
        Row(children: [
          timeChip('Starts', p.start, true),
          const SizedBox(width: 10),
          timeChip(p.end <= p.start ? 'Ends (next day)' : 'Ends', p.end, false),
        ]),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var d = 1; d <= 7; d++)
              Pressable(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => p.days.contains(d) ? p.days.remove(d) : p.days.add(d));
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.days.contains(d) ? color : OC.field,
                    shape: BoxShape.circle,
                  ),
                  child: Text(_dayLetters[d - 1],
                      style: oText(13, c: p.days.contains(d) ? Colors.white : OC.inkSoft, w: FontWeight.w900)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Pressable(
          onTap: _chooseApps,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.apps_rounded, size: 18, color: OC.blue),
              const SizedBox(width: 6),
              Text(
                  _needsPicks
                      ? 'Choose the apps it blocks'
                      : '${p.picked ? appSummary(p.apps) : 'Social & video apps'} · Change',
                  style: oText(14, c: OC.blue, w: FontWeight.w800)),
            ]),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: problem == null
              ? const SizedBox(width: double.infinity, height: 8)
              : Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Text(problem,
                      textAlign: TextAlign.center,
                      style: oText(12.5, c: const Color(0xFFE5484D), w: FontWeight.w800, h: 1.3)),
                ),
        ),
        const SizedBox(height: 8),
        AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: ready || _needsPicks ? 1 : 0.4,
          child: PillButton(
            label: _needsPicks
                ? 'Choose apps'
                : last
                    ? (_plans.length == 1 ? 'Save shield' : 'Save my shields')
                    : 'Next: ${_plans[_step + 1].template.name}',
            icon: _needsPicks ? Icons.apps_rounded : null,
            color: color,
            width: double.infinity,
            height: 56,
            onTap: ready || _needsPicks ? _saveStep : null,
          ),
        ),
      ]),
    );
  }

  /// Optional: lock the first shield's apps right now.
  Widget _tryNow(Color color, int minutes) => Padding(
        key: const ValueKey('try'),
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
        child: Column(children: [
          Text('For how long?', style: oText(13, c: OC.inkSoft, w: FontWeight.w800)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: OC.field, borderRadius: BorderRadius.circular(22)),
            child: Segments(
              labels: [for (final d in _durations) fmtMin(d)],
              index: _dur,
              color: color,
              onTap: (i) {
                HapticFeedback.selectionClick();
                setState(() => _dur = i);
              },
            ),
          ),
          const SizedBox(height: 16),
          PillButton(
            label: 'Lock them for ${fmtMin(minutes)}',
            icon: Icons.shield_rounded,
            color: color,
            width: double.infinity,
            height: 56,
            onTap: _start,
          ),
          Pressable(
            onTap: _next,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('Not now, the schedules are enough',
                  style: oText(14, c: OC.muted, w: FontWeight.w800)),
            ),
          ),
        ]),
      );

  Widget _sheet() {
    final mq = MediaQuery.of(context);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(20, 12, 20, 18 + mq.padding.bottom),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 24, offset: const Offset(0, -6)),
        ],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 40,
          height: 5,
          decoration: BoxDecoration(color: const Color(0xFFDDE3EA), borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(height: 16),
        Text('What do you want to protect?', textAlign: TextAlign.center, style: oText(20, h: 1.2)),
        const SizedBox(height: 4),
        Text('Pick all that apply. Each one gets its own shield.',
            style: oText(13, c: OC.muted, w: FontWeight.w700)),
        const SizedBox(height: 16),
        for (final t in ShieldTemplate.all) _choiceCard(t),
        const SizedBox(height: 8),
        AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: _picks.isEmpty ? 0.4 : 1,
          child: PillButton(
            label: _picks.length < 2 ? 'Continue' : 'Set up ${_picks.length} shields',
            color: OC.blue,
            width: double.infinity,
            onTap: _picks.isEmpty ? null : _continue,
          ),
        ),
      ]),
    );
  }

  Widget _choiceCard(ShieldTemplate t) {
    final on = _picks.contains(t.key);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => on ? _picks.remove(t.key) : _picks.add(t.key));
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: on ? t.color.withValues(alpha: 0.07) : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: on ? t.color : const Color(0xFFE3E9F1), width: on ? 2 : 1.5),
          ),
          child: Row(children: [
            Icon(t.icon, color: on ? t.color : OC.inkSoft, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.focus, style: oText(15, w: FontWeight.w800)),
                  Text('${t.tagline} · ${fmtRange(t.start, t.end)}',
                      style: oText(12, c: OC.muted, w: FontWeight.w700)),
                ],
              ),
            ),
            // Square checkbox: several can be picked.
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: on ? t.color : Colors.white,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: on ? t.color : const Color(0xFFCFD8E3), width: 2),
              ),
              child: on ? const Icon(Icons.check_rounded, size: 15, color: Colors.white) : null,
            ),
          ]),
        ),
      ),
    );
  }

  Widget _stageArea(ShieldTemplate? c, Color color, int minutes) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final center = Offset(w / 2, h * 0.5);
      final radius = math.min(w * 0.4, h * 0.44);
      const float = [Offset(0.16, 0.18), Offset(0.84, 0.26), Offset(0.2, 0.8)];
      const angles = [-math.pi / 2, math.pi / 6, math.pi * 5 / 6];
      final picked = _plan?.picked ?? false;
      return AnimatedBuilder(
        animation: _lock,
        builder: (context, _) {
          final k = Curves.easeInOutBack.transform(_lock.value);
          final ring = Curves.easeOutCubic.transform(((_lock.value - 0.3) / 0.7).clamp(0.0, 1.0));
          final fill = _stage == _FF.locking ? (minutes / 150).clamp(0.0, 0.92) * ring : 0.0;
          return ClockBuilder(builder: (_, t) {
            return Stack(clipBehavior: Clip.none, children: [
              // Shield ring that draws itself around Oru.
              Positioned.fill(
                child: CustomPaint(painter: _ShieldRingPainter(center, radius, ring, color)),
              ),
              Positioned(
                left: center.dx - radius * 0.7,
                top: center.dy - radius * 0.8,
                width: radius * 1.4,
                height: radius * 1.6,
                child: Mascot(
                  silhouette: true,
                  pose: c?.pose ?? MascotPose.idle,
                  face: _stage == _FF.locking ? MascotFace.happy : (c == null ? MascotFace.happy : MascotFace.dizzy),
                  layers: [FillLayer(color, 1)],
                  fill: fill,
                  slosh: 1 - ring,
                ),
              ),
              if (_stage != _FF.choose)
                for (var i = 0; i < math.min(3, _apps.length); i++)
                  () {
                    final from = Offset(float[i].dx * w, float[i].dy * h) +
                        Offset(math.sin(t * 1.4 + i) * 5, math.cos(t * 1.8 + i * 2) * 6);
                    final ang = angles[i] + t * 0.12 * k;
                    final to = center + Offset(math.cos(ang), math.sin(ang)) * radius;
                    final p = Offset.lerp(from, to, k)!;
                    const size = 44.0;
                    return Positioned(
                      left: 0,
                      top: 0,
                      child: Transform(
                        transform: Matrix4.identity()
                          ..translate(p.dx - size / 2, p.dy - size / 2)
                          ..rotateZ(math.sin(t * 2.4 + i) * 0.1 * (1 - k)),
                        child: Enter(
                          key: ValueKey('${_t?.key}-$i-${_apps[i].id}'),
                          delay: Duration(milliseconds: 150 + i * 120),
                          scale: 0.3,
                          curve: Curves.easeOutBack,
                          child: AppTile(
                            app: _apps[i],
                            size: size - 8 * k,
                            locked: _lock.value > 0.55,
                            badge: picked ? null : [9, 3, 12][i],
                          ),
                        ),
                      ),
                    );
                  }(),
              if (_stage == _FF.locking && _lock.value > 0.6)
                Positioned(
                  left: center.dx,
                  top: center.dy - radius * 0.55,
                  child: SplashBurst(color: color),
                ),
            ]);
          });
        },
      );
    });
  }
}

class _ShieldRingPainter extends CustomPainter {
  _ShieldRingPainter(this.center, this.radius, this.p, this.color);
  final Offset center;
  final double radius;
  final double p;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (p <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = color.withValues(alpha: 0.12 * p),
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * p,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_ShieldRingPainter old) => old.p != p || old.color != color;
}

// ================================================================== SHIELDS

/// Waterllama's "Smart Reminders": a little scene with rotating
/// notifications, then the permission prompt.
class ShieldsPage extends StatefulWidget {
  const ShieldsPage({super.key});

  @override
  State<ShieldsPage> createState() => _ShieldsPageState();
}

class _ShieldsPageState extends State<ShieldsPage> {
  int _msg = 0;
  bool _ask = false;
  late final Timer _timer;

  static const _msgs = [
    ('Instagram is shielded', 'Deep work until 11:00', '9:00 AM'),
    ('1 hour left. You got this!', 'Oru is keeping watch', '10:00 AM'),
    ('Time to wind down', 'Bedtime shield starts in 10 min', '9:50 PM'),
  ];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 2800), (_) {
      if (mounted) setState(() => _msg = (_msg + 1) % _msgs.length);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  void _next(bool allowed) {
    OruvState.i.screenTimeAllowed = allowed;
    Navigator.pushReplacement(context, waveRoute(const GoalPage()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OC.bg,
      body: Stack(
        children: [
          SafeArea(
            child: Column(
              children: [
                _TopBar(onSkip: () => _next(false)),
                Enter(child: Text('Smart Shields', style: oText(26))),
                const SizedBox(height: 6),
                Enter(
                  delay: const Duration(milliseconds: 80),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 50),
                    child: Text(
                      'Gentle nudges and automatic shields when distractions creep in',
                      textAlign: TextAlign.center,
                      style: oText(13, c: OC.inkSoft, w: FontWeight.w600, h: 1.35),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Expanded(
                  child: Enter(
                    delay: const Duration(milliseconds: 160),
                    offset: const Offset(0, 40),
                    scale: 0.92,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 44),
                      child: _Scene(msg: _msg, msgs: _msgs),
                    ),
                  ),
                ),
                const SizedBox(height: 34),
                PillButton(
                  label: 'Shield my distractions',
                  onTap: () async {
                    // On the phone, ask iOS for real; the mock dialog is for the preview.
                    if (ShieldEngine.i.supported) {
                      final ok = await OruvState.i.requestScreenTime();
                      if (mounted) _next(ok);
                    } else {
                      setState(() => _ask = true);
                    }
                  },
                ),
                const SizedBox(height: 30),
              ],
            ),
          ),
          IgnorePointer(
            ignoring: !_ask,
            child: AnimatedOpacity(
              opacity: _ask ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: Container(
                color: Colors.black.withValues(alpha: 0.35),
                alignment: Alignment.center,
                child: AnimatedScale(
                  scale: _ask ? 1 : 1.15,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  child: _PermissionDialog(
                    onDeny: () => _next(false),
                    onAllow: () => _next(true),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Scene extends StatelessWidget {
  const _Scene({required this.msg, required this.msgs});
  final int msg;
  final List<(String, String, String)> msgs;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFBFE1FF), Color(0xFFE6F3FF)],
                      ),
                    ),
                  ),
                ),
                const Positioned.fill(child: CustomPaint(painter: _CityPainter())),
                Positioned.fill(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 600),
                    child: KeyedSubtree(key: ValueKey(msg), child: _Actor(msg)),
                  ),
                ),
                const Positioned(
                    left: 0, right: 0, bottom: 0, height: 90,
                    child: CustomPaint(painter: _HillsPainter())),
                Positioned(
                  top: 14,
                  left: 12,
                  right: 12,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 450),
                    switchInCurve: Curves.easeOutBack,
                    transitionBuilder: (c, a) {
                      // New banner drops in from the top; the old one
                      // shrinks away behind it.
                      if (c.key != ValueKey(msg)) {
                        return FadeTransition(
                          opacity: CurvedAnimation(
                              parent: a, curve: const Interval(0.6, 1)),
                          child: ScaleTransition(
                              scale: Tween(begin: 0.85, end: 1.0).animate(a),
                              child: c),
                        );
                      }
                      return SlideTransition(
                        position: Tween(begin: const Offset(0, -0.6), end: Offset.zero)
                            .animate(a),
                        child: FadeTransition(opacity: a, child: c),
                      );
                    },
                    child: _Banner(key: ValueKey(msg), m: msgs[msg]),
                  ),
                ),
              ],
            ),
          ),
        ),
        // Speech-bubble tail.
        CustomPaint(size: const Size(34, 16), painter: _TailPainter()),
      ],
    );
  }
}

class _Actor extends StatelessWidget {
  const _Actor(this.i);
  final int i;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutBack,
        builder: (_, v, __) {
          switch (i) {
            case 0:
              // Walks in from the left with a laptop.
              return Stack(children: [
                Positioned(
                  left: -120 + v * (c.maxWidth * 0.5),
                  bottom: 40,
                  width: 130,
                  height: 150,
                  child: const Mascot(pose: MascotPose.laptop),
                ),
              ]);
            case 1:
              // Big close-up rising from the bottom right with coffee.
              return Stack(children: [
                Positioned(
                  right: -40,
                  bottom: -120 + v * 70,
                  width: 260,
                  height: 300,
                  child: const Mascot(pose: MascotPose.coffee, face: MascotFace.wow),
                ),
              ]);
            default:
              // Pops up sleepily from behind the hills.
              return Stack(children: [
                Positioned(
                  left: c.maxWidth / 2 - 60,
                  bottom: -90 + v * 115,
                  width: 120,
                  height: 140,
                  child: const Mascot(face: MascotFace.sleepy),
                ),
              ]);
          }
        },
      );
    });
  }
}

class _Banner extends StatelessWidget {
  const _Banner({super.key, required this.m});
  final (String, String, String) m;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 12)
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0xFFE3F0FF),
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Mascot(animate: false),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.$1, style: oText(12.5, w: FontWeight.w900)),
                Text(m.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: oText(11, c: OC.inkSoft, w: FontWeight.w600)),
              ],
            ),
          ),
          Text(m.$3, style: oText(10, c: OC.muted, w: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _PermissionDialog extends StatelessWidget {
  const _PermissionDialog({required this.onDeny, required this.onAllow});
  final VoidCallback onDeny;
  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) {
    Widget btn(String s, VoidCallback f, {bool bold = false}) => Expanded(
          child: Pressable(
            onTap: f,
            child: Container(
              height: 44,
              alignment: Alignment.center,
              child: Text(s,
                  style: oText(16,
                      c: const Color(0xFF0A7AFF),
                      w: bold ? FontWeight.w800 : FontWeight.w600)),
            ),
          ),
        );
    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: const Color(0xFFF2F2F7).withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
            child: Column(
              children: [
                Text('“Oruv” Would Like to Access Screen Time',
                    textAlign: TextAlign.center, style: oText(16, h: 1.25)),
                const SizedBox(height: 6),
                Text(
                  'Providing access lets Oruv shield the apps you choose and show '
                  'your screen time. Your data stays on this iPhone.',
                  textAlign: TextAlign.center,
                  style: oText(12.5, c: OC.inkSoft, w: FontWeight.w600, h: 1.35),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFD5D5DC)),
          Row(children: [
            btn("Don't Allow", onDeny),
            Container(width: 1, height: 44, color: const Color(0xFFD5D5DC)),
            btn('Allow', onAllow, bold: true),
          ]),
        ],
      ),
    );
  }
}

class _CityPainter extends CustomPainter {
  const _CityPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFFA9D2FB);
    final rnd = math.Random(4);
    var x = -10.0;
    while (x < size.width) {
      final w = 22 + rnd.nextDouble() * 26;
      final h = 50 + rnd.nextDouble() * 90;
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(x, size.height - 70 - h, x + w, size.height,
            topLeft: const Radius.circular(4), topRight: const Radius.circular(4)),
        p,
      );
      x += w + 4;
    }
    // Tower.
    canvas.drawRect(
        Rect.fromLTWH(size.width * 0.7, size.height - 260, 6, 200), p);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(size.width * 0.7 + 3, size.height - 220),
            width: 30,
            height: 14),
        p);
    // Glass sheen.
    final sheen = Paint()..color = Colors.white.withValues(alpha: 0.25);
    canvas.save();
    canvas.rotate(-0.6);
    canvas.drawRect(Rect.fromLTWH(-40, size.height * 0.35, size.width * 1.6, 18), sheen);
    canvas.drawRect(Rect.fromLTWH(-40, size.height * 0.35 + 30, size.width * 1.6, 8), sheen);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _HillsPainter extends CustomPainter {
  const _HillsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final back = Path()
      ..moveTo(0, size.height * 0.35)
      ..quadraticBezierTo(size.width * 0.25, -5, size.width * 0.55, size.height * 0.3)
      ..quadraticBezierTo(size.width * 0.8, size.height * 0.55, size.width, size.height * 0.2)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(back, Paint()..color = const Color(0xFF7DDB8F));
    final front = Path()
      ..moveTo(0, size.height * 0.7)
      ..quadraticBezierTo(size.width * 0.3, size.height * 0.35, size.width * 0.6, size.height * 0.65)
      ..quadraticBezierTo(size.width * 0.85, size.height * 0.85, size.width, size.height * 0.55)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(front, Paint()..color = const Color(0xFF3FBF6B));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TailPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(size.width / 2, size.height)
        ..lineTo(size.width, 0)
        ..close(),
      Paint()..color = const Color(0xFF3FBF6B),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
