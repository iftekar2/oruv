import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../mascot.dart';
import '../native/shield_engine.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets.dart';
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
    Navigator.pushReplacement(context, fadeRoute(const PermissionsPage(), name: 'Permissions'));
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
/// before and after shields, doomscroll alerts), asked together with a
/// reason for each. Both are required: Continue stays off until both are
/// allowed. iOS asks for notifications only once, so after a "Don't Allow"
/// the row opens Settings, and the page checks again on return.
class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key});

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> with WidgetsBindingObserver {
  final _engine = ShieldEngine.i;
  _Perm _screen = _Perm.unknown;
  _Perm _notifs = _Perm.unknown;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from Settings (or a system prompt): read both again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    if (!_engine.supported) return;
    final st = await _engine.authorized();
    final n = await _engine.notificationStatus();
    if (!mounted) return;
    setState(() {
      // Keep a "denied" shown so the row still offers Try again.
      _screen = st ? _Perm.allowed : (_screen == _Perm.denied ? _Perm.denied : _Perm.unknown);
      _notifs = switch (n) { 'allowed' => _Perm.allowed, 'denied' => _Perm.denied, _ => _Perm.unknown };
    });
    OruvState.i.screenTimeAllowed = st;
  }

  Future<void> _openSettings() async {
    HapticFeedback.selectionClick();
    await launchUrl(Uri.parse('app-settings:'));
  }

  Future<void> _askScreen() async {
    HapticFeedback.selectionClick();
    final ok = _engine.supported ? await OruvState.i.requestScreenTime(from: 'onboarding') : true;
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
    Navigator.pushReplacement(context, fadeRoute(const FirstFocusPage(), name: 'Choose shields'));
  }

  @override
  Widget build(BuildContext context) {
    final ready = _screen == _Perm.allowed && _notifs == _Perm.allowed;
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
              body: 'A heads-up before a shield starts, and a nudge when you’ve been scrolling a while.',
              state: _notifs,
              onTap: _askNotifs,
              onDenied: _openSettings,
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
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(ready ? ' ' : 'Allow both to continue',
                  style: oText(14, c: OC.muted, w: FontWeight.w800)),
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
    this.onDenied,
  });
  final bool retry;
  /// When set, a denied row shows "Open Settings" and calls this.
  final VoidCallback? onDenied;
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
      _Perm.denied when onDenied != null => Pressable(
          onTap: onDenied!,
          child: Text('Open Settings',
              textAlign: TextAlign.right, style: oText(14, c: OC.blue, w: FontWeight.w900)),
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

