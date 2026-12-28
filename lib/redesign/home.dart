import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_picker.dart';
import 'challenges.dart';
import 'home_sections.dart';
import 'mascot.dart';
import 'native/native_home.dart';
import 'native/shield_engine.dart';
import 'screen_time_page.dart';
import 'settings.dart';
import 'shield_widgets.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Home is built around one job: blocking distracting apps.
///
/// Shield off: the mascot is surrounded by tempting apps with notification
/// badges, and the main action is "Start blocking".
/// Shield on: a dome closes over the mascot, the apps orbit it with locks,
/// a ring counts down, and the mascot fills with protected time.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final s = OruvState.i;
  final _scroll = ScrollController();
  // Scheduled windows open and close on their own; look every few seconds.
  late final Timer _windows = Timer.periodic(const Duration(seconds: 10), (_) => s.checkWindows());

  /// On iPhone, home is drawn natively underneath this (transparent) page;
  /// see native/native_home.dart. This page keeps the logic and the toasts.
  late final bool _native = NativeHome.i.enabled;

  @override
  void initState() {
    super.initState();
    s.addListener(_onState);
    s.results.addListener(_onResult);
    _windows;
    if (_native) {
      NativeHome.i.attach(_onNative);
      NativeHome.i.update(s);
    }
    s.checkWindows();
  }

  @override
  void dispose() {
    _windows.cancel();
    s.removeListener(_onState);
    s.results.removeListener(_onResult);
    if (_native) NativeHome.i.detach();
    _scroll.dispose();
    super.dispose();
  }

  void _onState() {
    if (!mounted) return;
    if (_native) {
      NativeHome.i.update(s);
    } else {
      setState(() {});
    }
  }

  /// Something was tapped on the native home.
  void _onNative(String action, Map<String, Object?> args) {
    if (!mounted) return;
    Shield? shieldById() => s.shields.where((x) => x.id == args['id']).firstOrNull;
    switch (action) {
      case 'streak':
        _toast('🔥 ${s.streak}-day focus streak');
      case 'status':
        if (s.shieldOn) {
          _editBlocked();
        } else if (s.guardShield != null) {
          _editShield(s.guardShield!);
        }
      case 'settings':
        Navigator.push(context, MaterialPageRoute(
            settings: const RouteSettings(name: 'Settings'), builder: (_) => const SettingsPage()));
      case 'app':
        final apps = s.session?.apps ?? s.guardShield?.apps ?? s.blocklist;
        final app = apps.where((a) => a.id == args['id']).firstOrNull;
        if (app != null) _tapApp(app);
      case 'start':
        showStartShield(context);
      case 'schedEdit':
        final g = s.guardShield;
        if (g != null) _editShield(g);
      case 'resume':
        s.endBreak();
      case 'break':
        final sess = s.session;
        if (sess == null) return;
        if (sess.strict) {
          _toast('Strict mode: breaks are off for this shield');
        } else {
          s.takeBreak(s.breakMinutes);
        }
      case 'end':
        if (s.session != null) s.endEarly();
      case 'screenTime':
        if (s.screenTimeAllowed) {
          ShieldEngine.i.showScreenTime();
        } else {
          Navigator.of(context).push(waveRoute(const ScreenTimePage(), name: 'Screen time'));
        }
      case 'shieldEdit':
        final sh = shieldById();
        if (sh != null) _editShield(sh);
      case 'shieldToggle':
        final sh = shieldById();
        if (sh != null) _toggleShield(sh);
      case 'newShield':
        _newShield();
      case 'challenge':
        final c = s.challenges.where((x) => x.id == args['id']).firstOrNull;
        if (c != null) Navigator.push(context, waveRoute(ChallengeDetailPage(c: c), name: 'Challenge'));
    }
  }

  void _onResult() {
    final r = s.results.value;
    if (r == null || !mounted) return;
    s.results.value = null;
    if (r.completed) {
      HapticFeedback.heavyImpact();
      Navigator.push(
        context,
        waveRoute(
          CelebrationPage(
            kicker: 'Shield complete',
            title: 'You protected ${fmtMin(r.minutes)}.\nZero doomscrolling!',
          ),
          name: 'Celebration',
        ),
      );
    } else {
      _toast('Shield ended · ${fmtMin(r.minutes)} protected');
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: OC.ink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 30),
          content: Text(
            msg,
            style: oText(14, c: Colors.white, w: FontWeight.w700),
          ),
          duration: const Duration(milliseconds: 1800),
        ),
      );
  }

  void _tapApp(BlockApp app) {
    if (s.guarding && !s.onBreak) {
      // Simulates opening a shielded app.
      Navigator.push(context, fadeRoute(BlockedAppScreen(app: app), ms: 350, name: 'Blocked app'));
    } else if (s.onBreak) {
      _toast('${app.name} is open during your break');
    } else {
      _toast('${app.name} isn’t blocked yet. Start a shield!');
    }
  }

  Future<void> _editBlocked() async {
    final sess = s.session;
    final strict = sess != null && sess.strict;
    final before = (sess?.apps ?? s.blocklist).map((a) => a.id).toSet();
    final picked = await showAppPicker(
      context,
      initial: sess?.apps ?? s.blocklist,
      shieldId: sess?.shield.id ?? s.quick.id,
      title: sess == null ? 'Your blocklist' : 'Blocked right now',
      locked: strict ? before : const {},
      lockedNote: strict
          ? 'Strict mode is on: you can add apps, but can’t remove them until this shield ends.'
          : null,
    );
    if (picked == null || !mounted) return;
    final added = picked.where((a) => !before.contains(a.id)).length;
    final removed = before.length - (picked.length - added);
    s.setBlockedApps(picked);
    if (added == 0 && removed == 0) return;
    final parts = [
      if (added > 0) '$added added',
      if (removed > 0) '$removed removed',
    ].join(' · ');
    _toast(
      sess == null ? 'Blocklist updated · $parts' : 'Shield updated · $parts',
    );
  }

  /// Switching off a shield a challenge runs on misses that challenge's day.
  Future<bool> _okToStopChallenges(Shield sh) async {
    final using = s.challengesUsing(sh);
    if (using.isEmpty) return true;
    final c = using.first;
    final ok = await showOSheet<bool>(context, builder: (ctx) {
      return Column(children: [
        const SizedBox(
          width: 130,
          height: 140,
          child: Mascot(pose: MascotPose.idle, face: MascotFace.sleepy),
        ),
        const SizedBox(height: 10),
        Text('Turn off ${sh.name}?', textAlign: TextAlign.center, style: oText(22)),
        const SizedBox(height: 6),
        Text('${c.title} runs on it. While it’s off, your challenge days can’t count.',
            textAlign: TextAlign.center, style: oText(14, c: OC.inkSoft, w: FontWeight.w600)),
        const SizedBox(height: 20),
        PillButton(
          label: 'Keep it on',
          color: c.color,
          width: double.infinity,
          onTap: () => Navigator.pop(ctx, false),
        ),
        const SizedBox(height: 6),
        Pressable(
          onTap: () => Navigator.pop(ctx, true),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Turn it off', style: oText(14, c: const Color(0xFFEF4444))),
          ),
        ),
      ]);
    });
    return ok == true;
  }

  Future<void> _editShield(Shield sh) async {
    final r = await showShieldEditor(context, shield: sh);
    if (r == null || !mounted) return;
    _toast(r);
  }

  Future<void> _newShield() async {
    final r = await showShieldEditor(context);
    if (r == null || !mounted) return;
    _toast(r);
  }

  Future<void> _toggleShield(Shield sch) async {
    if (sch.blockedCount == 0) {
      // Nothing to block yet: pick apps first, then switch it on.
      await _editShield(sch);
      if (!mounted || sch.blockedCount == 0) return;
      if (!sch.enabled) s.toggleShield(sch);
      _toast('${sch.name} will block ${sch.blockedCount} apps · ${sch.time}');
      return;
    }
    if (sch.enabled && sch.strict && sch.blockedCount > 0 && s.activeScheduled.contains(sch)) {
      _toast('Strict mode: ${sch.name} stays on until ${sch.time?.split('–').last.trim() ?? 'it ends'}');
      return;
    }
    if (sch.enabled && !await _okToStopChallenges(sch)) return;
    s.toggleShield(sch);
    _toast(
      sch.enabled
          ? '${sch.name} will block ${sch.apps.length} apps · ${sch.time}'
          : '${sch.name} is off',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_native) {
      // Transparent: the native home shows through. While a sheet or page is
      // over home, touches go to Flutter and home's animations pause.
      NativeHome.i.setFront(ModalRoute.of(context)?.isCurrent ?? true);
      return const Scaffold(backgroundColor: Colors.transparent, body: SizedBox.expand());
    }
    final mq = MediaQuery.of(context);
    final top = mq.padding.top;
    final sess = s.session;
    final stageH = math.max(
      280.0,
      mq.size.height - top - mq.padding.bottom - 380,
    );

    return Scaffold(
      backgroundColor: OC.bg,
      body: SingleChildScrollView(
        controller: _scroll,
        physics: const BouncingScrollPhysics(),
        child: Column(
          children: [
            SizedBox(height: top + 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  _StreakBadge(
                    streak: s.streak,
                    onTap: () => _toast('🔥 ${s.streak}-day focus streak'),
                  ),
                  Expanded(
                    child: Center(
                      child: Pressable(
                        onTap: s.shieldOn
                            ? _editBlocked
                            : s.guardShield != null
                                ? () => _editShield(s.guardShield!)
                                : null,
                        child: _StatusPill(s: s),
                      ),
                    ),
                  ),
                  CircleIconButton(
                    icon: Icons.settings_rounded,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          settings: const RouteSettings(name: 'Settings'), builder: (_) => const SettingsPage()),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // Headline: countdown while blocking, protected time otherwise.
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 450),
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: ScaleTransition(
                  scale: Tween(begin: 0.85, end: 1.0).animate(
                    CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                  ),
                  child: c,
                ),
              ),
              child: sess == null && s.guardShield != null
                  ? ClockBuilder(
                      key: ValueKey('sched-${s.guardShield!.id}'),
                      builder: (_, __) {
                        final sh = s.guardShield;
                        final end = s.guardEnds;
                        if (sh == null || end == null) return const SizedBox(height: 70);
                        final left = end.difference(s.now()).inSeconds.clamp(0, 86400);
                        return Column(children: [
                          Text(
                            fmtClock(left),
                            style: oText(46, c: sh.color, w: FontWeight.w900, h: 1.1)
                                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                          Text(
                            'left in ${sh.name} · ends ${TimeOfDay.fromDateTime(end).format(context)}',
                            style: oText(13, c: OC.muted, w: FontWeight.w700),
                          ),
                        ]);
                      },
                    )
                  : sess != null
                  ? Column(
                      key: const ValueKey('on'),
                      children: [
                        Text(
                          s.onBreak
                              ? fmtClock(s.breakRemainingSec)
                              : fmtClock(s.remainingSec),
                          style:
                              oText(
                                46,
                                c: s.onBreak
                                    ? const Color(0xFF9A6644)
                                    : sess.shield.color,
                                w: FontWeight.w900,
                                h: 1.1,
                              ).copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                        if (s.onBreak)
                          Text(
                            'break left · apps unlocked',
                            style: oText(13, c: OC.muted, w: FontWeight.w700),
                          ),
                      ],
                    )
                  : Column(
                      key: const ValueKey('off'),
                      children: [
                        CountMinutes(
                          s.focused,
                          style: oText(
                            46,
                            c: OC.blue,
                            w: FontWeight.w900,
                            h: 1.1,
                          ),
                        ),
                        Text(
                          'protected today · ${(s.progress * 100).round()}% of your ${fmtMin(s.goal)} goal',
                          style: oText(13, c: OC.muted, w: FontWeight.w700),
                        ),
                      ],
                    ),
            ),
            SizedBox(
              height: stageH,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 12),
                child: Enter(
                  scale: 0.85,
                  curve: Curves.easeOutBack,
                  child: ShieldStage(onAppTap: _tapApp),
                ),
              ),
            ),
            // Primary actions.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 380),
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position:
                        Tween(
                          begin: const Offset(0, 0.4),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                        ),
                    child: c,
                  ),
                ),
                child: _actions(sess),
              ),
            ),
            const SizedBox(height: 40),
            StatsSection(s: s),
            const SizedBox(height: 30),
            _SectionTitle(
              'Scheduled shields',
              trailing: '${s.shields.where((x) => x.enabled).length} on',
            ),
            for (final sch in s.shields)
              _RevealOnScroll(
                controller: _scroll,
                child: ShieldCard(
                  sch: sch,
                  onEdit: () => _editShield(sch),
                  onToggle: () => _toggleShield(sch),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
              child: Pressable(
                scale: 0.97,
                onTap: _newShield,
                child: Container(
                  height: 54,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFFDCE4EE),
                      width: 1.5,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.add_rounded, color: OC.blue),
                      const SizedBox(width: 6),
                      Text('New shield', style: oText(14, c: OC.blue)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 30),
            _SectionTitle(
              '10-day challenges',
              trailing: '${s.challenges.where((c) => c.started).length} active',
            ),
            for (var i = 0; i < s.challenges.length; i++)
              _RevealOnScroll(
                controller: _scroll,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: ChallengeCard(
                    c: s.challenges[i],
                    onTap: () => Navigator.push(
                      context,
                      waveRoute(ChallengeDetailPage(c: s.challenges[i]), name: 'Challenge'),
                    ),
                  ),
                ),
              ),
            SizedBox(height: 30 + mq.padding.bottom),
          ],
        ),
      ),
    );
  }

  Widget _actions(ShieldSession? sess) {
    final sched = sess == null ? s.guardShield : null;
    if (sched != null) {
      // A scheduled shield is already blocking: say so, and keep starting
      // another one a quieter, secondary choice.
      final until = s.guardEnds;
      return Column(
        key: ValueKey('sched-${sched.id}'),
        children: [
          PillButton(
            label: until == null
                ? '${sched.name} is on'
                : '${sched.name} is on · until ${TimeOfDay.fromDateTime(until).format(context)}',
            icon: Icons.shield_rounded,
            color: sched.color,
            width: double.infinity,
            height: 58,
            fontSize: 16,
            onTap: () => _editShield(sched),
          ),
        ],
      );
    }
    if (sess == null) {
      return PillButton(
        key: const ValueKey('start'),
        label: 'Start blocking',
        icon: Icons.shield_rounded,
        color: OC.blue,
        width: double.infinity,
        height: 58,
        fontSize: 17,
        onTap: () => showStartShield(context),
      );
    }
    if (s.onBreak) {
      return PillButton(
        key: const ValueKey('resume'),
        label: 'Resume shield now',
        icon: Icons.shield_rounded,
        color: sess.shield.color,
        width: double.infinity,
        onTap: s.endBreak,
      );
    }
    return Row(
      key: const ValueKey('active'),
      children: [
        Expanded(
          child: Pressable(
            onTap: sess.strict
                ? () => _toast('Strict mode: breaks are off for this shield')
                : () => s.takeBreak(s.breakMinutes),
            child: Container(
              height: 50,
              decoration: BoxDecoration(
                color: OC.field,
                borderRadius: BorderRadius.circular(25),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.coffee_rounded,
                    size: 18,
                    color: sess.strict ? OC.muted : const Color(0xFF9A6644),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${s.breakMinutes}-min break',
                    style: oText(
                      14,
                      c: sess.strict ? OC.muted : OC.ink,
                      w: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: HoldButton(
            label: sess.strict ? 'Hold to end' : 'End shield',
            icon: Icons.lock_open_rounded,
            holdMs: sess.strict ? 3000 : 800,
            onDone: s.endEarly,
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ pieces

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.s});
  final OruvState s;

  @override
  Widget build(BuildContext context) {
    final on = s.guarding, brk = s.onBreak;
    final sched = s.session == null ? s.guardShield : null;
    final color = brk
        ? const Color(0xFF9A6644)
        : on
        ? const Color(0xFF16A34A)
        : const Color(0xFFEF4444);
    String label;
    if (brk) {
      label = 'On a break';
    } else if (on) {
      final until = s.guardEnds;
      final who = sched == null ? 'Shield' : sched.name;
      label = until == null
          ? '$who on'
          : '$who on · until ${TimeOfDay.fromDateTime(until).format(context)}';
    } else {
      label = 'Shield off';
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClockBuilder(
            builder: (_, t) {
              final p = on ? 0.5 + 0.5 * math.sin(t * 4) : 1.0;
              return Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.4 + 0.6 * p),
                  shape: BoxShape.circle,
                ),
              );
            },
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: oText(12, c: color, w: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}

/// Which apps the shield blocks, always one tap away from editing.
class _StreakBadge extends StatelessWidget {
  const _StreakBadge({required this.streak, required this.onTap});
  final int streak;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    child: SizedBox(
      width: 42,
      height: 40,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: 4,
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: OC.blue,
                shape: BoxShape.circle,
              ),
              child: Text(
                '$streak',
                style: oText(15, c: Colors.white, w: FontWeight.w900),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: -2,
            child: ClockBuilder(
              builder: (_, t) => Transform.rotate(
                angle: math.sin(t * 6) * 0.12,
                child: const Icon(
                  Icons.local_fire_department_rounded,
                  size: 18,
                  color: Color(0xFFFF8A1F),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.trailing});
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
    child: Row(
      children: [
        Text(title, style: oText(20)),
        const SizedBox(width: 8),
        if (trailing != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: OC.field,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              trailing!,
              style: oText(11, c: OC.muted, w: FontWeight.w900),
            ),
          ),
      ],
    ),
  );
}

class _RevealOnScroll extends StatefulWidget {
  const _RevealOnScroll({required this.controller, required this.child});
  final ScrollController controller;
  final Widget child;

  @override
  State<_RevealOnScroll> createState() => _RevealOnScrollState();
}

class _RevealOnScrollState extends State<_RevealOnScroll> {
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (_shown || !mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return;
    final y = box.localToGlobal(Offset.zero).dy;
    final h = MediaQuery.of(context).size.height;
    if (y < h - 40) {
      setState(() => _shown = true);
      widget.controller.removeListener(_check);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedSlide(
    offset: Offset(0, _shown ? 0 : 0.6),
    duration: const Duration(milliseconds: 600),
    curve: Curves.easeOutBack,
    child: AnimatedOpacity(
      opacity: _shown ? 1 : 0,
      duration: const Duration(milliseconds: 400),
      child: widget.child,
    ),
  );
}

// ============================================================= CELEBRATION

class CelebrationPage extends StatelessWidget {
  const CelebrationPage({
    super.key,
    this.kicker = 'Nice! Goal reached',
    this.title,
  });
  final String kicker;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final s = OruvState.i;
    final content = afterRoute(context, start: 0.5);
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
            SafeArea(
              child: FadeTransition(
                opacity: content,
                child: Column(
                  children: [
                    const Spacer(),
                    SizedBox(
                      height: 330,
                      child: ClockBuilder(
                        builder: (_, t) {
                          final bob = math.sin(t * 2) * 8;
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              Positioned(
                                bottom: 20 + bob,
                                child: const CustomPaint(
                                  size: Size(260, 80),
                                  painter: _BigCloudPainter(),
                                ),
                              ),
                              Positioned(
                                bottom: 58 + bob,
                                width: 200,
                                height: 230,
                                child: Transform.rotate(
                                  angle: math.sin(t * 1.5) * 0.05,
                                  child: const Mascot(
                                    pose: MascotPose.cheer,
                                    face: MascotFace.wow,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      kicker,
                      style: oText(
                        14,
                        c: OC.blueDeep,
                        w: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      title ??
                          'You protected ${fmtMin(s.focused)} today.\nOru is proud of you!',
                      textAlign: TextAlign.center,
                      style: oText(22, c: OC.navy, h: 1.25, w: FontWeight.w900),
                    ),
                    const SizedBox(height: 30),
                    PillButton(
                      label: 'High five!',
                      caps: true,
                      icon: Icons.back_hand_rounded,
                      onTap: () => Navigator.pop(context),
                    ),
                    const Spacer(),
                  ],
                ),
              ),
            ),
            const Positioned.fill(child: _DelayedConfetti()),
          ],
        ),
      ),
    );
  }
}

class _DelayedConfetti extends StatefulWidget {
  const _DelayedConfetti();

  @override
  State<_DelayedConfetti> createState() => _DelayedConfettiState();
}

class _DelayedConfettiState extends State<_DelayedConfetti> {
  bool _on = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _on = true);
    });
  }

  @override
  Widget build(BuildContext context) =>
      _on ? const Confetti() : const SizedBox();
}

class _BigCloudPainter extends CustomPainter {
  const _BigCloudPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.white;
    final w = size.width, h = size.height;
    canvas.drawCircle(Offset(w * 0.3, h * 0.5), h * 0.45, p);
    canvas.drawCircle(Offset(w * 0.55, h * 0.38), h * 0.55, p);
    canvas.drawCircle(Offset(w * 0.78, h * 0.55), h * 0.4, p);
    canvas.drawRRect(
      RRect.fromLTRBR(w * 0.08, h * 0.5, w * 0.95, h, Radius.circular(h * 0.5)),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
