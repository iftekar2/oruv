import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'mascot.dart';
import 'shield_widgets.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

const _red = Color(0xFFE5484D);
const _pageBg = Color(0xFFF4F6F9);

/// Set by the app shell: signs out and returns to the start.
Future<void> Function()? onSignOut;

/// Set by the app shell: deletes the account. False if it failed.
Future<bool> Function()? onDeleteAccount;

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final s = OruvState.i;

  @override
  void initState() {
    super.initState();
    s.addListener(_on);
  }

  @override
  void dispose() {
    s.removeListener(_on);
    super.dispose();
  }

  void _on() {
    if (mounted) setState(() {});
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: OC.ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 30),
        content: Text(msg, style: oText(14, c: Colors.white, w: FontWeight.w700)),
        duration: const Duration(milliseconds: 1600),
      ));
  }

  void _setGoal(int v) {
    v = v.clamp(30, 480);
    if (v == s.goal) return;
    HapticFeedback.selectionClick();
    s.setSetting(() => s.goal = v);
  }

  Future<void> _confirmReset() async {
    final ok = await showOSheet<bool>(context, builder: (ctx) {
      return Column(children: [
        const SizedBox(width: 130, height: 140, child: Mascot(pose: MascotPose.idle, face: MascotFace.dizzy)),
        const SizedBox(height: 8),
        Text('Reset today?', style: oText(22)),
        const SizedBox(height: 6),
        Text('Clears today’s protected time and urges. Your shields and challenges stay.',
            textAlign: TextAlign.center, style: oText(14, c: OC.inkSoft, w: FontWeight.w600)),
        const SizedBox(height: 18),
        PillButton(
          label: 'Reset today',
          color: _red,
          width: double.infinity,
          onTap: () => Navigator.pop(ctx, true),
        ),
        const SizedBox(height: 4),
        Pressable(
          onTap: () => Navigator.pop(ctx, false),
          child: Padding(padding: const EdgeInsets.all(12), child: Text('Cancel', style: oText(14, c: OC.muted))),
        ),
      ]);
    });
    if (ok == true) {
      await s.resetToday();
      _toast('Today was reset');
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return Scaffold(
      backgroundColor: _pageBg,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, mq.padding.top + 8, 14, 0),
              child: Row(children: [
                CircleIconButton(
                  icon: Icons.arrow_back_rounded,
                  bg: Colors.white,
                  onTap: () => Navigator.pop(context),
                ),
                const SizedBox(width: 12),
                Text('Settings', style: oText(26)),
              ]),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 18, 16, 30 + mq.padding.bottom),
            sliver: SliverList.list(children: [
              Enter(child: _profile()),
              const SizedBox(height: 12),
              Enter(delay: const Duration(milliseconds: 60), child: _goalCard()),

              _header('Blocking'),
              _Group(children: [
                _SwitchRow(
                  icon: Icons.lock_outline_rounded,
                  title: 'Strict mode by default',
                  sub: 'No breaks, and a long hold to end',
                  value: s.defaultStrict,
                  onTap: () => s.setSetting(() => s.defaultStrict = !s.defaultStrict),
                ),
                _Row(
                  icon: Icons.coffee_outlined,
                  title: 'Break length',
                  sub: 'For shields without strict mode',
                  below: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: OC.field, borderRadius: BorderRadius.circular(21)),
                      child: Segments(
                        labels: const ['2m', '5m', '10m', '15m'],
                        index: const [2, 5, 10, 15].indexOf(s.breakMinutes),
                        onTap: (i) {
                          HapticFeedback.selectionClick();
                          s.setSetting(() => s.breakMinutes = const [2, 5, 10, 15][i]);
                        },
                      ),
                    ),
                  ),
                ),
                _SwitchRow(
                  icon: Icons.timer_outlined,
                  title: 'Allow “Open for 1 minute”',
                  sub: 'A quick peek at a blocked app',
                  value: s.allowOneMinute,
                  onTap: () => s.setSetting(() => s.allowOneMinute = !s.allowOneMinute),
                ),
              ]),

              _header('Notifications'),
              _Group(children: [
                _SwitchRow(
                  icon: Icons.notifications_none_rounded,
                  title: 'Before a shield starts',
                  sub: '5 minutes before',
                  value: s.notifyBeforeStart,
                  onTap: () => s.setSetting(() => s.notifyBeforeStart = !s.notifyBeforeStart),
                ),
                _SwitchRow(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'When a shield ends',
                  value: s.notifyOnEnd,
                  onTap: () => s.setSetting(() => s.notifyOnEnd = !s.notifyOnEnd),
                ),
                _SwitchRow(
                  icon: Icons.flag_outlined,
                  title: 'Challenge reminders',
                  sub: 'Short nudges while a 10-day challenge runs',
                  value: s.challengeReminders,
                  onTap: () => s.setSetting(() => s.challengeReminders = !s.challengeReminders),
                ),
                _SwitchRow(
                  icon: Icons.notifications_active_outlined,
                  title: 'Doomscroll alerts',
                  sub: 'A nudge after 30 minutes in a row on social or games, then every 15',
                  value: s.doomscrollAlerts,
                  onTap: () async {
                    final msg = await s.setDoomscrollAlerts(!s.doomscrollAlerts);
                    if (msg != null) _toast(msg);
                  },
                ),
                if (s.doomscrollAlerts && s.live)
                  _Row(
                    icon: Icons.apps_rounded,
                    title: 'Apps to watch',
                    sub: s.doomscrollApps == 0
                        ? 'Pick Social and Games'
                        : s.doomscrollApps == 1 ? '1 app or category' : '${s.doomscrollApps} apps and categories',
                    onTap: () async {
                      await s.pickDoomscrollApps();
                      if (!s.doomscrollAlerts) _toast('Alerts are off: no apps picked');
                    },
                  ),
                _SwitchRow(
                  icon: Icons.bar_chart_rounded,
                  title: 'Daily summary',
                  sub: 'Every evening at 9 PM',
                  value: s.dailySummary,
                  onTap: () => s.setSetting(() => s.dailySummary = !s.dailySummary),
                ),
              ]),

              _header('Permissions'),
              _Group(children: [
                _Row(
                  icon: Icons.hourglass_empty_rounded,
                  title: 'Screen Time access',
                  sub: s.screenTimeAllowed ? 'Oru can block apps' : 'Needed to block apps',
                  trailing: _Status(on: s.screenTimeAllowed),
                  onTap: () async {
                    if (!s.live) {
                      s.setSetting(() => s.screenTimeAllowed = !s.screenTimeAllowed);
                    } else if (!s.screenTimeAllowed) {
                      final ok = await s.requestScreenTime(from: 'settings');
                      if (!ok) _toast('Allow Screen Time in the iOS Settings app');
                    } else {
                      _toast('Turn Screen Time access off in the iOS Settings app');
                    }
                  },
                ),
              ]),

              _header('General'),
              _Group(children: [
                _SwitchRow(
                  icon: Icons.vibration_rounded,
                  title: 'Haptics',
                  value: s.haptics,
                  onTap: () => s.setSetting(() => s.haptics = !s.haptics),
                ),
                _Row(
                  icon: Icons.support_agent_rounded,
                  title: 'Support',
                  onTap: _openSupport,
                ),
                _Row(
                  icon: Icons.star_outline_rounded,
                  title: 'Rate Oruv',
                  onTap: _openReview,
                ),
                _Row(
                  icon: Icons.shield_outlined,
                  title: 'Privacy & terms',
                  onTap: () => _toast('Opens privacy policy'),
                ),
              ]),
              const SizedBox(height: 24),
              _Group(children: [
                _Row(
                  icon: Icons.restart_alt_rounded,
                  iconColor: _red,
                  title: 'Reset today',
                  titleColor: _red,
                  showChevron: false,
                  onTap: _confirmReset,
                ),
                _Row(
                  icon: Icons.delete_outline_rounded,
                  iconColor: _red,
                  title: 'Delete account',
                  titleColor: _red,
                  showChevron: false,
                  onTap: _deleteAccount,
                ),
              ]),
              const SizedBox(height: 22),
              Center(child: Text(s.live ? 'Oruv' : 'Oruv · preview build', style: oText(12, c: OC.muted, w: FontWeight.w700))),
            ]),
          ),
        ],
      ),
    );
  }

  static final _supportUrl = Uri.parse('https://oruvsupportwebsite.netlify.app/');

  // Opens Oruv's page in the App Store app, straight on "Write a Review".
  static final _reviewUrl =
      Uri.parse('https://apps.apple.com/us/app/oruv-screen-time-control/id6835261989?action=write-review');

  Future<void> _openReview() async {
    final ok = await launchUrl(_reviewUrl, mode: LaunchMode.externalApplication)
        .catchError((_) => false);
    if (!ok) _toast("Couldn't open the App Store");
  }

  Future<void> _openSupport() async {
    final ok = await launchUrl(_supportUrl, mode: LaunchMode.inAppBrowserView)
        .catchError((_) => false);
    if (!ok) _toast("Couldn't open the support page");
  }

  Widget _header(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 26, 0, 8),
        child: Text(t, style: oText(14, c: OC.inkSoft, w: FontWeight.w800)),
      );

  Future<void> _deleteAccount() async {
    final ok = await showOSheet<bool>(context, builder: (ctx) {
      return Column(children: [
        Text('Delete your account?', style: oText(22)),
        const SizedBox(height: 6),
        Text(
            'Your shields, history, streak and challenges are deleted for good, and Oru stops '
            'blocking on this iPhone. This can’t be undone.',
            textAlign: TextAlign.center,
            style: oText(14, c: OC.inkSoft, w: FontWeight.w600, h: 1.35)),
        const SizedBox(height: 18),
        PillButton(label: 'Delete account', color: _red, width: double.infinity, onTap: () => Navigator.pop(ctx, true)),
        const SizedBox(height: 4),
        Pressable(
          onTap: () => Navigator.pop(ctx, false),
          child: Padding(padding: const EdgeInsets.all(12), child: Text('Keep my account', style: oText(14, c: OC.muted))),
        ),
      ]);
    });
    if (ok != true || !mounted) return;
    final delete = onDeleteAccount;
    if (!s.live || delete == null) return _toast('Account deleted (preview)');
    final done = await delete();
    if (!done && mounted) _toast('Couldn’t delete your account. Check your connection and try again.');
  }

  Future<void> _signOut() async {
    final ok = await showOSheet<bool>(context, builder: (ctx) {
      return Column(children: [
        Text('Sign out?', style: oText(22)),
        const SizedBox(height: 6),
        Text('Your shields stop blocking on this iPhone until you sign back in.',
            textAlign: TextAlign.center, style: oText(14, c: OC.inkSoft, w: FontWeight.w600)),
        const SizedBox(height: 18),
        PillButton(label: 'Sign out', color: OC.ink, width: double.infinity, onTap: () => Navigator.pop(ctx, true)),
        const SizedBox(height: 4),
        Pressable(
          onTap: () => Navigator.pop(ctx, false),
          child: Padding(padding: const EdgeInsets.all(12), child: Text('Cancel', style: oText(14, c: OC.muted))),
        ),
      ]);
    });
    if (ok == true) await onSignOut?.call();
  }

  Widget _profile() {
    final signedIn = s.live || s.name.isNotEmpty;
    final email = s.live ? (Supabase.instance.client.auth.currentUser?.email ?? '') : '';
    return _Card(
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        Container(
          width: 52,
          height: 52,
          decoration: const BoxDecoration(color: OC.sky, shape: BoxShape.circle),
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: const Mascot(face: MascotFace.happy),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.name.isNotEmpty ? s.name : (signedIn ? 'You' : 'Guest'),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: oText(17)),
            const SizedBox(height: 1),
            Text(email.isNotEmpty ? email : '${s.streak}-day streak',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: oText(13, c: OC.muted, w: FontWeight.w700)),
          ]),
        ),
        Pressable(
          onTap: () {
            if (s.live) {
              _signOut();
              return;
            }
            s.setSetting(() => s.name = signedIn ? '' : 'Alex');
            _toast(signedIn ? 'Signed out' : 'Signed in · progress backed up');
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: signedIn ? OC.field : OC.blue,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(signedIn ? 'Sign out' : 'Sign in',
                style: oText(13, c: signedIn ? OC.inkSoft : Colors.white, w: FontWeight.w800)),
          ),
        ),
      ]),
    );
  }

  Widget _goalCard() {
    return _Card(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: Row(children: [
        SizedBox(
          width: 48,
          height: 56,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: s.progress.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => Mascot(silhouette: true, layers: s.layers, fill: v),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Daily goal', style: oText(13, c: OC.muted, w: FontWeight.w700)),
            RollText(fmtMin(s.goal), alignment: Alignment.centerLeft, style: oText(24, w: FontWeight.w900)),
          ]),
        ),
        CircleIconButton(icon: Icons.remove_rounded, size: 36, onTap: () => _setGoal(s.goal - 15)),
        const SizedBox(width: 8),
        CircleIconButton(icon: Icons.add_rounded, size: 36, onTap: () => _setGoal(s.goal + 15)),
      ]),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = EdgeInsets.zero});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _Card(
        child: Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Container(height: 1, color: OC.line, margin: const EdgeInsets.only(left: 52)),
            children[i],
          ],
        ]),
      );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.sub,
    this.trailing,
    this.below,
    this.onTap,
    this.iconColor = OC.inkSoft,
    this.titleColor = OC.ink,
    this.showChevron = true,
  });
  final IconData icon;
  final String title;
  final String? sub;
  final Widget? trailing;
  final Widget? below;
  final VoidCallback? onTap;
  final Color iconColor;
  final Color titleColor;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      child: Column(children: [
        Row(children: [
          SizedBox(width: 24, child: Icon(icon, size: 22, color: iconColor)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: oText(15, c: titleColor, w: FontWeight.w700)),
              if (sub != null) ...[
                const SizedBox(height: 1),
                Text(sub!, style: oText(12.5, c: OC.muted, w: FontWeight.w600, h: 1.3)),
              ],
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!]
          else if (onTap != null && showChevron)
            const Icon(Icons.chevron_right_rounded, color: Color(0xFFC3CBD6)),
        ]),
        if (below != null) Padding(padding: const EdgeInsets.only(left: 36), child: below!),
      ]),
    );
    return onTap == null ? row : Pressable(scale: 0.98, onTap: onTap, child: row);
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    this.sub,
    required this.value,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String? sub;
  final bool value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Row(
        icon: icon,
        title: title,
        sub: sub,
        trailing: OSwitch(value: value),
        onTap: onTap,
      );
}

/// Plain "On" / "Off" status text, like iOS Settings.
class _Status extends StatelessWidget {
  const _Status({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(on ? 'On' : 'Off', style: oText(14, c: on ? OC.muted : _red, w: FontWeight.w700)),
        const Icon(Icons.chevron_right_rounded, color: Color(0xFFC3CBD6)),
      ]);
}
