import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../mascot.dart';
import '../native/shield_engine.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
import '../home_sections.dart';
import '../shield_widgets.dart';
import 'goal_pages.dart';
import 'intro_pages.dart';

// ===================================================================== NAME

/// "What should Oru call you?" A name is required before going on.
class NamePage extends StatefulWidget {
  const NamePage({super.key});

  @override
  State<NamePage> createState() => _NamePageState();
}

class _NamePageState extends State<NamePage> {
  late final _c = TextEditingController(text: OruvState.i.name);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 450), () {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _ok => _c.text.trim().isNotEmpty;

  void _next() {
    if (!_ok) return;
    HapticFeedback.mediumImpact();
    OruvState.i.name = _c.text.trim();
    FocusScope.of(context).unfocus();
    Navigator.pushReplacement(context, fadeRoute(const PermissionsPage()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OC.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(children: [
            const SizedBox(height: 40),
            const SizedBox(width: 110, height: 124, child: Mascot(pose: MascotPose.cheer)),
            const SizedBox(height: 20),
            Enter(child: Text('What should Oru call you?', textAlign: TextAlign.center, style: oText(26, h: 1.2))),
            const SizedBox(height: 6),
            Enter(
              delay: const Duration(milliseconds: 80),
              child: Text('Just your first name is fine.',
                  style: oText(14, c: OC.inkSoft, w: FontWeight.w600)),
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(color: OC.field, borderRadius: BorderRadius.circular(16)),
              child: TextField(
                controller: _c,
                focusNode: _focus,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _next(),
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.givenName],
                autocorrect: false,
                style: oText(17, w: FontWeight.w800),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  hintText: 'Your name',
                  hintStyle: oText(17, c: OC.muted, w: FontWeight.w600),
                ),
              ),
            ),
            const Spacer(),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: _ok ? 1 : 0.4,
              child: PillButton(
                label: 'Continue',
                color: OC.blue,
                width: double.infinity,
                onTap: _ok ? _next : null,
              ),
            ),
            const SizedBox(height: 16),
          ]),
        ),
      ),
    );
  }
}

// ============================================================== PERMISSIONS

enum _Perm { unknown, allowed, denied }

/// Screen Time (needed to block anything) and notifications (heads-ups
/// before and after shields), asked together with a reason for each.
class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key});

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> {
  final _engine = ShieldEngine.i;
  _Perm _screen = _Perm.unknown;
  _Perm _notifs = _Perm.unknown;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_engine.supported) return;
    final st = await _engine.authorized();
    final n = await _engine.notificationStatus();
    if (!mounted) return;
    setState(() {
      _screen = st ? _Perm.allowed : _Perm.unknown;
      _notifs = switch (n) { 'allowed' => _Perm.allowed, 'denied' => _Perm.denied, _ => _Perm.unknown };
    });
    OruvState.i.screenTimeAllowed = st;
  }

  Future<void> _askScreen() async {
    HapticFeedback.selectionClick();
    final ok = _engine.supported ? await OruvState.i.requestScreenTime() : true;
    if (!_engine.supported) OruvState.i.screenTimeAllowed = true;
    if (mounted) setState(() => _screen = ok ? _Perm.allowed : _Perm.denied);
  }

  Future<void> _askNotifs() async {
    HapticFeedback.selectionClick();
    final ok = _engine.supported ? await _engine.requestNotifications() : true;
    if (mounted) setState(() => _notifs = ok ? _Perm.allowed : _Perm.denied);
  }

  void _next() {
    HapticFeedback.mediumImpact();
    Navigator.pushReplacement(context, fadeRoute(const FirstFocusPage()));
  }

  @override
  Widget build(BuildContext context) {
    final ready = _screen == _Perm.allowed;
    return Scaffold(
      backgroundColor: OC.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(children: [
            // Equal space above and below keeps the heading and the two rows
            // in the middle of the screen, with the buttons at the bottom.
            const Spacer(),
            Enter(
              child: Text(
                OruvState.i.name.isEmpty ? 'Two quick things' : 'Two quick things, ${OruvState.i.name}',
                textAlign: TextAlign.center,
                style: oText(26, h: 1.2),
              ),
            ),
            const SizedBox(height: 6),
            Enter(
              delay: const Duration(milliseconds: 80),
              child: Text('Oru needs these to block apps and keep you on track.',
                  textAlign: TextAlign.center, style: oText(14, c: OC.inkSoft, w: FontWeight.w600, h: 1.35)),
            ),
            const SizedBox(height: 28),
            _PermRow(
              icon: Icons.hourglass_empty_rounded,
              title: 'Screen Time access',
              body: 'Lets Oru block the apps you choose. What you use stays on this iPhone.',
              state: _screen,
              retry: true,
              onTap: _askScreen,
            ),
            const SizedBox(height: 12),
            _PermRow(
              icon: Icons.notifications_none_rounded,
              title: 'Notifications',
              body: 'A heads-up before a shield starts, and a note when it ends.',
              state: _notifs,
              onTap: _askNotifs,
            ),
            const Spacer(),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: ready ? 1 : 0.4,
              child: PillButton(
                label: 'Continue',
                color: OC.blue,
                width: double.infinity,
                onTap: ready ? _next : null,
              ),
            ),
            Pressable(
              onTap: ready ? null : _next,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(ready ? ' ' : 'Not now',
                    style: oText(14, c: OC.muted, w: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _PermRow extends StatelessWidget {
  const _PermRow({
    required this.icon,
    required this.title,
    required this.body,
    required this.state,
    required this.onTap,
    this.retry = false,
  });
  final bool retry;
  final IconData icon;
  final String title, body;
  final _Perm state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Widget trailing = switch (state) {
      _Perm.allowed => Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.check_rounded, size: 18, color: Color(0xFF16A34A)),
          const SizedBox(width: 4),
          Text('Allowed', style: oText(14, c: const Color(0xFF16A34A), w: FontWeight.w800)),
        ]),
      _Perm.denied when retry => Pressable(
          onTap: onTap,
          child: Text('Try again', style: oText(14, c: OC.blue, w: FontWeight.w900)),
        ),
      _Perm.denied => Text('Turn on in Settings',
          textAlign: TextAlign.right, style: oText(12.5, c: OC.muted, w: FontWeight.w700)),
      _Perm.unknown => Pressable(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(color: OC.blue, borderRadius: BorderRadius.circular(18)),
            child: Text('Allow', style: oText(14, c: Colors.white, w: FontWeight.w900)),
          ),
        ),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE3E9F1), width: 1.5),
      ),
      child: Row(children: [
        Icon(icon, color: OC.inkSoft, size: 22),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: oText(15.5, w: FontWeight.w900)),
            const SizedBox(height: 2),
            Text(body, style: oText(12.5, c: OC.muted, w: FontWeight.w700, h: 1.3)),
          ]),
        ),
        const SizedBox(width: 10),
        SizedBox(width: 92, child: Align(alignment: Alignment.centerRight, child: trailing)),
      ]),
    );
  }
}

// ================================================================= YOUR DAY

/// "When does your day start and end?" Wake-up and bedtime become the
/// Morning and Wind down shields, so a new account starts with real
/// schedules instead of an empty list.
class YourDayPage extends StatefulWidget {
  const YourDayPage({super.key});

  @override
  State<YourDayPage> createState() => _YourDayPageState();
}

class _YourDayPageState extends State<YourDayPage> {
  final s = OruvState.i;

  void _next({bool skip = false}) {
    HapticFeedback.mediumImpact();
    s.dayPlanned = !skip && (s.wantMorning || s.wantWindDown);
    Navigator.pushReplacement(context, waveRoute(const GoalPage()));
  }

  Future<void> _pick(bool wake) async {
    final v = await showTimeWheel(
        context, wake ? 'Wake up' : 'Bedtime', wake ? s.wakeMinute : s.bedMinute, OC.blue);
    if (v == null || !mounted) return;
    HapticFeedback.selectionClick();
    setState(() => wake ? s.wakeMinute = v : s.bedMinute = v);
  }

  @override
  Widget build(BuildContext context) {
    final any = s.wantMorning || s.wantWindDown;
    final m = s.morningWindow, w = s.windDownWindow;
    return Scaffold(
      backgroundColor: OC.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(children: [
            SizedBox(
              height: 40,
              child: Align(
                alignment: Alignment.centerRight,
                child: Pressable(
                  onTap: () => _next(skip: true),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
                    child: Text('Skip', style: oText(13, c: OC.inkSoft, w: FontWeight.w800)),
                  ),
                ),
              ),
            ),
            const Spacer(),
            const SizedBox(width: 100, height: 112, child: Mascot(pose: MascotPose.coffee)),
            const SizedBox(height: 16),
            Enter(
              child: Text('When does your day start and end?',
                  textAlign: TextAlign.center, style: oText(26, h: 1.2)),
            ),
            const SizedBox(height: 6),
            Enter(
              delay: const Duration(milliseconds: 80),
              child: Text('Oru will guard your first hour awake and your last hour before bed.',
                  textAlign: TextAlign.center, style: oText(14, c: OC.inkSoft, w: FontWeight.w600, h: 1.35)),
            ),
            const SizedBox(height: 24),
            Row(children: [
              Expanded(
                child: _TimeField(
                  icon: Icons.wb_sunny_outlined,
                  label: 'Wake up',
                  value: fmtClockMin(s.wakeMinute),
                  onTap: () => _pick(true),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _TimeField(
                  icon: Icons.bedtime_outlined,
                  label: 'Bedtime',
                  value: fmtClockMin(s.bedMinute),
                  onTap: () => _pick(false),
                ),
              ),
            ]),
            const SizedBox(height: 22),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Your shields', style: oText(14, c: OC.inkSoft, w: FontWeight.w800)),
            ),
            const SizedBox(height: 8),
            _StarterRow(
              color: shieldPalette[1],
              name: 'Morning shield',
              when: '${fmtRange(m.$1, m.$2)} · Every day',
              on: s.wantMorning,
              onTap: () => setState(() => s.wantMorning = !s.wantMorning),
            ),
            const SizedBox(height: 10),
            _StarterRow(
              color: shieldPalette[3],
              name: 'Wind down',
              when: '${fmtRange(w.$1, w.$2)} · Every night',
              on: s.wantWindDown,
              onTap: () => setState(() => s.wantWindDown = !s.wantWindDown),
            ),
            const SizedBox(height: 8),
            Text('They block the apps you picked. Change anything later.',
                textAlign: TextAlign.center, style: oText(12, c: OC.muted, w: FontWeight.w700)),
            const Spacer(),
            PillButton(
              label: any ? 'Set up my shields' : 'Continue',
              color: OC.blue,
              width: double.infinity,
              onTap: _next,
            ),
            const SizedBox(height: 16),
          ]),
        ),
      ),
    );
  }
}

class _TimeField extends StatelessWidget {
  const _TimeField({required this.icon, required this.label, required this.value, required this.onTap});
  final IconData icon;
  final String label, value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        scale: 0.97,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: OC.field, borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, size: 16, color: OC.inkSoft),
              const SizedBox(width: 6),
              Text(label, style: oText(12.5, c: OC.inkSoft, w: FontWeight.w800)),
            ]),
            const SizedBox(height: 4),
            Text(value, style: oText(20, w: FontWeight.w900)),
          ]),
        ),
      );
}

class _StarterRow extends StatelessWidget {
  const _StarterRow({
    required this.color,
    required this.name,
    required this.when,
    required this.on,
    required this.onTap,
  });
  final Color color;
  final String name, when;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        scale: 0.98,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE3E9F1), width: 1.5),
          ),
          child: Row(children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: oText(15.5, w: FontWeight.w900)),
                const SizedBox(height: 2),
                Text(when, style: oText(12.5, c: OC.muted, w: FontWeight.w700)),
              ]),
            ),
            OSwitch(value: on, onTap: onTap),
          ]),
        ),
      );
}
