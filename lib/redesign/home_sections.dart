import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_picker.dart';
import 'mascot.dart';
import 'native/shield_engine.dart';
import 'screen_time_page.dart';
import 'shield_widgets.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

// ================================================================== STATS

/// Today at a glance. The protected-time bar uses the same shield colours as
/// the mascot, so it doubles as the mascot's legend.
class StatsSection extends StatelessWidget {
  const StatsSection({super.key, required this.s});
  final OruvState s;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(children: [
        _ProtectedCard(s: s),
        const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: _UrgesCard(s: s)),
            const SizedBox(width: 10),
            Expanded(
              child: Pressable(
                scale: 0.97,
                onTap: () => ShieldEngine.i.supported && s.live && s.screenTimeAllowed
                    ? ShieldEngine.i.showScreenTime()
                    : Navigator.of(context).push(waveRoute(const ScreenTimePage(), name: 'Screen time')),
                child: _ScreenTimeCard(s: s),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _ProtectedCard extends StatefulWidget {
  const _ProtectedCard({required this.s});
  final OruvState s;

  @override
  State<_ProtectedCard> createState() => _ProtectedCardState();
}

class _ProtectedCardState extends State<_ProtectedCard> {
  bool _showRest = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final totals = s.totals;
    final shares = s.shares;
    final pct = s.progress.clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFEAF3FF), Color(0xFFF6F9FF)],
        ),
        border: Border.all(color: const Color(0xFFDCE9FB), width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Protected today',
                  style: oText(12.5, c: OC.blue, w: FontWeight.w900)),
              const SizedBox(height: 2),
              CountMinutes(s.focused, style: oText(30, c: OC.ink, w: FontWeight.w900, h: 1.1)),
              Text('of your ${fmtMin(s.goal)} goal',
                  style: oText(12, c: OC.inkSoft, w: FontWeight.w700)),
            ]),
          ),
          _Ring(value: pct, color: OC.blue),
        ]),
        const SizedBox(height: 14),
        // Segmented bar: one colour per shield, same order as on the mascot.
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 14,
            child: LayoutBuilder(builder: (context, c) {
              return Stack(children: [
                Container(color: Colors.white),
                Row(children: [
                  for (var i = 0; i < totals.length; i++)
                    TweenAnimationBuilder<double>(
                      tween: Tween(end: shares[i] * c.maxWidth),
                      duration: const Duration(milliseconds: 900),
                      curve: Curves.easeOutCubic,
                      builder: (_, w, __) => Container(
                        width: w,
                        decoration: BoxDecoration(
                          color: totals[i].shield.color,
                          border: const Border(right: BorderSide(color: Colors.white, width: 2)),
                        ),
                      ),
                    ),
                ]),
              ]);
            }),
          ),
        ),
        const SizedBox(height: 12),
        if (totals.isEmpty)
          Text('No protected time yet. Start a shield and Oru starts filling up.',
              style: oText(12.5, c: OC.inkSoft, w: FontWeight.w700))
        else
          ..._rows(totals),
      ]),
    );
  }

  // Biggest shield first; with three or more, the rest fold into one row.
  // Keep in step with ProtectedCard in ios/Runner/OruvHome.swift.
  List<Widget> _rows(List<ShieldTotal> totals) {
    final ranked = [...totals]..sort((a, b) => b.minutes.compareTo(a.minutes));
    final rest = ranked.skip(1).toList();
    final restMin = rest.fold<double>(0, (a, t) => a + t.minutes);
    return [
      _TotalRow(t: ranked.first, note: rest.isEmpty ? null : 'Most protected'),
      if (rest.length == 1) _TotalRow(t: rest.first),
      if (rest.length > 1) ...[
        Container(height: 1, color: const Color(0xFFDCE9FB), margin: const EdgeInsets.only(top: 10)),
        Pressable(
          scale: 0.98,
          onTap: () => setState(() => _showRest = !_showRest),
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(children: [
              SizedBox(
                width: 12.0 + 8 * (rest.take(3).length - 1),
                height: 12,
                child: Stack(children: [
                  for (var i = 0; i < rest.take(3).length; i++)
                    Positioned(
                      left: 8.0 * i,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: rest[i].shield.color,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFEEF5FF), width: 1.5),
                        ),
                      ),
                    ),
                ]),
              ),
              const SizedBox(width: 10),
              Text('${rest.length} more shields', style: oText(13.5, w: FontWeight.w800)),
              if (rest.any((t) => t.live)) ...[const SizedBox(width: 8), const _LiveTag()],
              const Spacer(),
              Text(fmtMin(restMin.floor()), style: oText(13.5, w: FontWeight.w900)),
              const SizedBox(width: 6),
              AnimatedRotation(
                turns: _showRest ? 0.5 : 0,
                duration: const Duration(milliseconds: 250),
                child: const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: OC.muted),
              ),
            ]),
          ),
        ),
        if (_showRest) for (final t in rest) _TotalRow(t: t),
      ],
    ];
  }
}

/// One shield in the Protected today card, with when it ran underneath.
class _TotalRow extends StatelessWidget {
  const _TotalRow({required this.t, this.note});
  final ShieldTotal t;
  final String? note;

  String get _times => switch (t.when.length) {
        0 => '',
        1 => t.when.first,
        _ => '${t.when.length} times · latest ${t.when.first}',
      };

  @override
  Widget build(BuildContext context) {
    final sub = [?note, if (_times.isNotEmpty) _times].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: t.shield.color, shape: BoxShape.circle)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(
                child: Text(t.shield.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: oText(13.5, w: FontWeight.w800)),
              ),
              if (t.live) ...[const SizedBox(width: 8), const _LiveTag()],
            ]),
            if (sub.isNotEmpty)
              Text(sub,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: oText(11.5, c: OC.muted, w: FontWeight.w700)),
          ]),
        ),
        const SizedBox(width: 8),
        Text(fmtMin(t.minutes.floor()), style: oText(13.5, w: FontWeight.w900)),
      ]),
    );
  }
}

class _LiveTag extends StatelessWidget {
  const _LiveTag();
  @override
  Widget build(BuildContext context) => ClockBuilder(builder: (_, t) {
        final p = 0.5 + 0.5 * math.sin(t * 4);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFF16A34A).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: const Color(0xFF16A34A).withValues(alpha: 0.4 + 0.6 * p),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 4),
            Text('Live', style: oText(11, c: const Color(0xFF16A34A), w: FontWeight.w900)),
          ]),
        );
      });
}

class _Ring extends StatelessWidget {
  const _Ring({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: const Duration(milliseconds: 1200),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => SizedBox(
          width: 62,
          height: 62,
          child: CustomPaint(
            painter: _RingPainter(v, color),
            child: Center(
              child: Text('${(v * 100).round()}%',
                  style: oText(15, c: color, w: FontWeight.w900)),
            ),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.color);
  final double v;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(4, 4, size.width - 8, size.height - 8);
    canvas.drawArc(r, 0, math.pi * 2, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..color = Colors.white);
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * v, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round
          ..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.v != v || old.color != color;
}

class _GradientCard extends StatelessWidget {
  const _GradientCard({required this.colors, required this.icon, required this.child});
  final List<Color> colors;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.passthrough, children: [
        // Only the background is clipped. The content can hold native views
        // (app icons, the screen time report), and Flutter clips those with a
        // mask redrawn every frame; the padding keeps them inside anyway.
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(children: [
              // Big faint icon drifting in the corner.
              Positioned(
                right: -18,
                top: -14,
                child: ClockBuilder(
                  builder: (_, t) => Transform.rotate(
                    angle: -0.3 + math.sin(t * 0.8) * 0.08,
                    child: Icon(icon, size: 96, color: Colors.white.withValues(alpha: 0.16)),
                  ),
                ),
              ),
            ]),
          ),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(16, 16, 14, 14), child: child),
      ]);
}

class _UrgesCard extends StatelessWidget {
  const _UrgesCard({required this.s});
  final OruvState s;

  @override
  Widget build(BuildContext context) {
    final top = s.topUrgeApp;
    final topCount = top == null ? 0 : s.urgesByApp[top.id] ?? 0;
    return _GradientCard(
      colors: const [Color(0xFFFF7A59), Color(0xFFF43F5E)],
      icon: Icons.front_hand_rounded,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Urges blocked',
            style: oText(12.5, c: Colors.white.withValues(alpha: 0.85), w: FontWeight.w900)),
        const SizedBox(height: 4),
        RollText('${s.urgesBlocked}',
            alignment: Alignment.centerLeft,
            style: oText(34, c: Colors.white, w: FontWeight.w900, h: 1.05)),
        Text(s.urgesBlocked == 1 ? 'time you reached\nfor an app' : 'times Oru stopped\na scroll',
            style: oText(11.5, c: Colors.white.withValues(alpha: 0.9), w: FontWeight.w700, h: 1.25)),
        const SizedBox(height: 12),
        if (top != null)
          Container(
            padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              AppTile(app: top, size: 22),
              const SizedBox(width: 6),
              Flexible(
                child: Text('${top.name} ×$topCount',
                    overflow: TextOverflow.ellipsis,
                    style: oText(11.5, c: Colors.white, w: FontWeight.w900)),
              ),
            ]),
          )
        else
          Text('None yet', style: oText(11.5, c: Colors.white, w: FontWeight.w800)),
      ]),
    );
  }
}

class _ScreenTimeCard extends StatelessWidget {
  const _ScreenTimeCard({required this.s});
  final OruvState s;

  @override
  Widget build(BuildContext context) {
    final has = s.screenTimeMin > 0;
    final down = s.usualScreenTimeMin == 0
        ? 0
        : ((1 - s.screenTimeMin / s.usualScreenTimeMin) * 100).round();
    final week = s.screenWeek;
    final maxV = week.isEmpty ? 1 : week.reduce(math.max);
    // A lighter take on Oru's blue.
    const blues = [Color(0xFF6AAEFF), Color(0xFF3D8FF5)];
    final title = Row(mainAxisSize: MainAxisSize.min, children: [
      Text('Screen time',
          style: oText(12.5, c: Colors.white.withValues(alpha: 0.85), w: FontWeight.w900)),
      Icon(Icons.chevron_right_rounded, size: 16, color: Colors.white.withValues(alpha: 0.85)),
    ]);
    if (ShieldEngine.i.supported && s.live) {
      // iOS only shows usage inside its report extension, so the number and
      // bars are a native view. Like the app icons, it would draw over a
      // sheet, so it waits while home is covered.
      final route = ModalRoute.of(context);
      final front = route == null || route.isCurrent;
      return _GradientCard(
        colors: blues,
        icon: Icons.phone_iphone_rounded,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          title,
          const SizedBox(height: 4),
          SizedBox(
            height: 96,
            child: !s.screenTimeAllowed
                ? Text('Allow Screen Time in settings to see it here',
                    style: oText(11.5, c: Colors.white.withValues(alpha: 0.9), w: FontWeight.w700, h: 1.25))
                : front
                    // Taps go to the card (which opens the full page), not the report.
                    ? const IgnorePointer(child: UiKitView(viewType: 'oruv/screen_time_card'))
                    : const SizedBox.shrink(),
          ),
        ]),
      );
    }
    return _GradientCard(
      colors: blues,
      icon: Icons.phone_iphone_rounded,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        title,
        const SizedBox(height: 4),
        Text(has ? fmtMin(s.screenTimeMin) : '—',
            style: oText(28, c: Colors.white, w: FontWeight.w900, h: 1.15)),
        if (has && down > 0)
          Container(
            margin: const EdgeInsets.only(top: 2),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text('↓ $down% vs usual',
                style: oText(11, c: Colors.white, w: FontWeight.w900)),
          )
        else
          Text('so far today',
              style: oText(11.5, c: Colors.white.withValues(alpha: 0.9), w: FontWeight.w700)),
        const Spacer(),
        const SizedBox(height: 10),
        if (week.isNotEmpty)
          SizedBox(
            height: 30,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < week.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: week[i] / maxV),
                      duration: Duration(milliseconds: 600 + i * 90),
                      curve: Curves.easeOutBack,
                      builder: (_, v, __) => Container(
                        height: math.max(3, 30 * v),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: i == week.length - 1 ? 1 : 0.4),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }
}

// ============================================================ SHIELD CARD

class ShieldCard extends StatelessWidget {
  const ShieldCard({super.key, required this.sch, required this.onToggle, required this.onEdit});
  final Shield sch;
  final VoidCallback onToggle;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    // A shield with nothing to block can't be on, whatever its switch says.
    final empty = sch.blockedCount == 0;
    final on = sch.enabled && !empty;
    final sub = on ? Colors.white.withValues(alpha: 0.85) : OC.inkSoft;
    final s = OruvState.i;
    // Switched on but not blocking right now: faded, so the running one stands out.
    final running = s.session?.shield.id == sch.id || s.activeScheduled.contains(sch);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 350),
        opacity: on && !running ? 0.5 : 1,
        child: Pressable(
        scale: 0.97,
        onTap: onEdit,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 350),
          height: 116,
          width: double.infinity,
          decoration: BoxDecoration(
            color: on ? sch.color : const Color(0xFFF1F4F8),
            borderRadius: BorderRadius.circular(22),
          ),
          // Only the mascot is clipped: the app icons are native views, and a
          // Flutter clip around those is a mask redrawn every frame.
          child: Stack(children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Stack(children: [
                  Positioned(
                    right: 64,
                    bottom: -46,
                    width: 120,
                    height: 130,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 300),
                      opacity: on ? 1 : 0.35,
                      child: Mascot(pose: sch.pose, face: sch.face),
                    ),
                  ),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 16, 14),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      // Colour swatch, matching this shield's band on Oru.
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        width: 9,
                        height: 9,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: on ? Colors.white : sch.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      Text(sch.time ?? '',
                          style: oText(11, c: sub, w: FontWeight.w900)),
                    ]),
                    const SizedBox(height: 2),
                    Text(sch.name, style: oText(19, c: on ? Colors.white : OC.ink, h: 1.1)),
                    Text(sch.days ?? '', style: oText(11.5, c: sub, w: FontWeight.w700)),
                    const Spacer(),
                    if (empty)
                      Row(children: [
                        const Icon(Icons.add_circle_outline_rounded, size: 15, color: OC.blue),
                        const SizedBox(width: 4),
                        Text('Choose apps to turn it on', style: oText(11.5, c: OC.blue, w: FontWeight.w900)),
                      ])
                    else
                      Row(children: [
                        AppStack(
                          apps: sch.apps,
                          size: 22,
                          max: 5,
                          ring: on ? sch.color : const Color(0xFFF1F4F8),
                        ),
                        const SizedBox(width: 6),
                        Icon(Icons.edit_rounded, size: 13, color: sub),
                        const SizedBox(width: 3),
                        Text('Edit',
                            style: oText(11.5, c: on ? Colors.white : OC.inkSoft, w: FontWeight.w900)),
                      ]),
                  ]),
                ),
                OSwitch(value: on, color: Colors.white.withValues(alpha: 0.35), onTap: onToggle),
              ]),
            ),
          ]),
        ),
      ),
      ),
    );
  }
}

// ================================================ CREATE OR EDIT A SHIELD

/// Opens the shield editor: a new shield, or [shield] to change one. Returns
/// a short message for a toast once something was saved.
Future<String?> showShieldEditor(BuildContext context, {Shield? shield}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (_) => _ShieldEditorSheet(existing: shield),
  );
}

class _ShieldEditorSheet extends StatefulWidget {
  const _ShieldEditorSheet({this.existing});
  final Shield? existing;
  @override
  State<_ShieldEditorSheet> createState() => _ShieldEditorSheetState();
}

class _ShieldEditorSheetState extends State<_ShieldEditorSheet> {
  final s = OruvState.i;
  Shield? get _sh => widget.existing;
  late final _name = TextEditingController(text: _sh?.name ?? '');
  late Color _color = _sh?.color ?? s.nextShieldColor();
  late int _start = _sh?.startMinute ?? 13 * 60;
  late int _end = _sh?.endMinute ?? 17 * 60;
  late Set<int> _days = {...(_sh?.dayList ?? const [1, 2, 3, 4, 5])};
  late bool _strict = _sh?.strict ?? s.defaultStrict;
  late List<BlockApp> _apps =
      _sh?.apps ?? (s.live ? <BlockApp>[] : [Apps.instagram, Apps.tiktok, Apps.youtube]);
  bool _appsChanged = false;

  /// A strict shield that's blocking right now can only get stronger.
  late final bool _lockedNow =
      _sh != null && _sh!.strict && _sh!.blockedCount > 0 && (s.activeScheduled.contains(_sh) || s.session?.shield.id == _sh!.id);

  @override
  void initState() {
    super.initState();
    // Pick into a draft, so closing the sheet changes nothing.
    if (s.live) ShieldEngine.i.copySelection(_sh?.id ?? '__none__', OruvState.draftShieldId);
    // A new shield starts in the first preset that's still free.
    if (_sh == null && _clash != null) {
      for (final p in [..._presets.skip(2), ..._presets.take(2)]) {
        if (s.overlapping(start: p.$2, end: p.$3, days: _dayList) == null) {
          _start = p.$2;
          _end = p.$3;
          break;
        }
      }
    }
  }

  static const _presets = [
    ('Early', 6 * 60, 8 * 60),
    ('Work', 9 * 60, 12 * 60),
    ('Afternoon', 13 * 60, 17 * 60),
    ('Evening', 18 * 60, 21 * 60),
    ('Late night', 23 * 60, 7 * 60),
  ];
  static const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  int get _preset => _presets.indexWhere((p) => p.$2 == _start && p.$3 == _end);

  @override
  void dispose() {
    _noteTimer?.cancel();
    _name.dispose();
    super.dispose();
  }

  String get _title => _name.text.trim().isEmpty ? 'My shield' : _name.text.trim();
  List<int> get _dayList => _days.toList()..sort();

  // Messages show inside the sheet; a snackbar would sit hidden behind it.
  String? _note;
  Timer? _noteTimer;
  void _toast(String m) {
    HapticFeedback.lightImpact();
    setState(() => _note = m);
    _noteTimer?.cancel();
    _noteTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _note = null);
    });
  }

  bool _guard() {
    if (!_lockedNow) return true;
    _toast('Strict mode: you can add apps until this shield ends');
    return false;
  }

  Future<void> _pickTime(bool start) async {
    if (!_guard()) return;
    final v = await showTimeWheel(context, start ? 'Starts' : 'Ends', start ? _start : _end, _color);
    if (v == null || !mounted) return;
    setState(() => start ? _start = v : _end = v);
  }

  Future<void> _pickApps() async {
    final locked = _lockedNow ? {for (final a in _apps) a.id} : <String>{};
    final p = await showAppPicker(
      context,
      initial: _apps,
      title: 'Apps to block',
      cta: 'Done',
      shieldId: OruvState.draftShieldId,
      locked: locked,
      lockedNote: _lockedNow ? 'Strict mode is on: you can add apps, but can’t remove them right now.' : null,
    );
    if (p != null && mounted) {
      setState(() {
        _apps = p;
        _appsChanged = true;
      });
    }
  }

  /// Another shield this schedule would overlap. Shields never share time.
  Shield? get _clash => _days.isEmpty || _start == _end
      ? null
      : s.overlapping(start: _start, end: _end, days: _dayList, except: _sh);

  String get _clashNote {
    final c = _clash!;
    return 'Overlaps ${c.name} (${c.time}, ${c.days}). Pick another time or other days.';
  }

  void _save() {
    if (_start == _end) return _toast('Start and end can’t be the same time');
    if (_days.isEmpty) return _toast('Pick at least one day');
    if (_clash != null) return _toast('Overlaps ${_clash!.name}. Change the time or days.');
    if (_apps.isEmpty && (_sh?.domains ?? 0) == 0) return _toast('Choose at least one app to block');
    HapticFeedback.mediumImpact();
    final sh = _sh;
    if (sh == null) {
      final made = s.addShield(
        name: _title,
        color: _color,
        apps: _apps,
        startMinute: _start,
        endMinute: _end,
        dayList: _dayList,
        strict: _strict,
      );
      Navigator.pop(context, '${made.name} added');
    } else {
      s.updateShield(
        sh,
        name: _title,
        color: _color,
        startMinute: _start,
        endMinute: _end,
        dayList: _dayList,
        strict: _strict,
        apps: _appsChanged ? _apps : null,
      );
      Navigator.pop(context, '${sh.name} saved');
    }
  }

  Future<void> _delete() async {
    final sh = _sh!;
    if (!_guard()) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (c) => Container(
        padding: EdgeInsets.fromLTRB(22, 22, 22, 18 + MediaQuery.of(c).padding.bottom),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Delete ${sh.name}?', style: oText(20)),
          const SizedBox(height: 6),
          Text('It stops blocking and its schedule is removed. Time it already protected stays in your stats.',
              style: oText(14, c: OC.inkSoft, w: FontWeight.w600, h: 1.35)),
          const SizedBox(height: 18),
          PillButton(
              label: 'Delete shield',
              color: const Color(0xFFE5484D),
              width: double.infinity,
              onTap: () => Navigator.pop(c, true)),
          Pressable(
            onTap: () => Navigator.pop(c, false),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Center(child: Text('Keep it', style: oText(15, c: OC.inkSoft, w: FontWeight.w800))),
            ),
          ),
        ]),
      ),
    );
    if (ok != true || !mounted) return;
    await s.deleteShield(sh);
    if (mounted) Navigator.pop(context, '${sh.name} deleted');
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final free = [if (_sh != null) _sh!.color, ...s.freeColors];
    const border = Color(0xFFE3E9F1);
    Widget section(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 0, 8),
          child: Text(t, style: oText(13, c: OC.inkSoft, w: FontWeight.w800)),
        );
    Widget timeRow(String label, int m, bool start) => Expanded(
          child: Pressable(
            scale: 0.97,
            onTap: () => _pickTime(start),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border, width: 1.5),
              ),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, style: oText(12, c: OC.muted, w: FontWeight.w700)),
                    Text(fmtClockMin(m), style: oText(17, w: FontWeight.w900)),
                  ]),
                ),
                const Icon(Icons.expand_more_rounded, color: OC.muted, size: 20),
              ]),
            ),
          ),
        );

    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: mq.size.height - mq.padding.top - 20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 5,
            decoration: BoxDecoration(color: const Color(0xFFDDE3EA), borderRadius: BorderRadius.circular(3)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 16, 0),
            child: Row(children: [
              Expanded(child: Text(_sh == null ? 'New shield' : 'Edit shield', style: oText(24))),
              CircleIconButton(icon: Icons.close_rounded, size: 32, onTap: () => Navigator.pop(context)),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Live preview of the card this shield will get.
                AnimatedContainer(
                  duration: const Duration(milliseconds: 350),
                  height: 96,
                  width: double.infinity,
                  decoration: BoxDecoration(color: _color, borderRadius: BorderRadius.circular(22)),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(children: [
                    const Positioned(
                      right: 10,
                      bottom: -44,
                      width: 110,
                      height: 120,
                      child: Mascot(pose: MascotPose.cheer),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 120, 12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                            '${fmtRange(_start, _end)} · ${_days.isEmpty ? 'No days' : fmtDays(_dayList, night: _end <= _start)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: oText(11, c: Colors.white.withValues(alpha: 0.85), w: FontWeight.w900)),
                        const SizedBox(height: 2),
                        Text(_title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: oText(20, c: Colors.white, h: 1.1)),
                        const Spacer(),
                        AppStack(apps: _apps, size: 20, max: 5, ring: _color),
                      ]),
                    ),
                  ]),
                ),
                if (_lockedNow) ...[
                  const SizedBox(height: 12),
                  Text('This shield is running in strict mode. You can add apps now; other changes can wait until it ends.',
                      style: oText(12.5, c: OC.inkSoft, w: FontWeight.w700, h: 1.35)),
                ],
                section('Name'),
                Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: OC.field, borderRadius: BorderRadius.circular(14)),
                  alignment: Alignment.centerLeft,
                  child: TextField(
                    controller: _name,
                    onChanged: (_) => setState(() {}),
                    style: oText(15, w: FontWeight.w800),
                    cursorColor: _color,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: 'e.g. Study time, Gym, Family dinner',
                      hintStyle: oText(14, c: OC.muted, w: FontWeight.w700),
                    ),
                  ),
                ),
                section('When'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < _presets.length; i++)
                    _Chip(
                      label: _presets[i].$1,
                      sub: fmtRange(_presets[i].$2, _presets[i].$3),
                      on: _preset == i,
                      color: _color,
                      onTap: () {
                        if (!_guard()) return;
                        setState(() {
                          _start = _presets[i].$2;
                          _end = _presets[i].$3;
                        });
                      },
                    ),
                  _Chip(
                    label: 'Custom',
                    sub: _preset < 0 ? fmtRange(_start, _end) : 'Pick your own',
                    on: _preset < 0,
                    color: _color,
                    onTap: () => _pickTime(true),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  timeRow('Starts', _start, true),
                  const SizedBox(width: 10),
                  timeRow('Ends', _end, false),
                ]),
                if (_end <= _start && _start != _end)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 0, 0),
                    child: Text('Ends the next morning',
                        style: oText(12, c: OC.muted, w: FontWeight.w700)),
                  ),
                if (_clash != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 0, 0),
                    child: Text(_clashNote,
                        style: oText(12.5, c: const Color(0xFFE5484D), w: FontWeight.w800, h: 1.3)),
                  ),
                section('Days'),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  for (var d = 1; d <= 7; d++)
                    Pressable(
                      onTap: () {
                        if (!_guard()) return;
                        HapticFeedback.selectionClick();
                        setState(() => _days.contains(d) ? _days.remove(d) : _days.add(d));
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _days.contains(d) ? _color : Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: _days.contains(d) ? _color : border, width: 1.5),
                        ),
                        child: Text(_dayLetters[d - 1],
                            style: oText(14, c: _days.contains(d) ? Colors.white : OC.inkSoft, w: FontWeight.w900)),
                      ),
                    ),
                ]),
                const SizedBox(height: 8),
                Wrap(spacing: 14, children: [
                  for (final (label, set) in const [
                    ('Every day', {1, 2, 3, 4, 5, 6, 7}),
                    ('Weekdays', {1, 2, 3, 4, 5}),
                    ('Weekends', {6, 7}),
                  ])
                    Pressable(
                      onTap: () {
                        if (!_guard()) return;
                        setState(() => _days = {...set});
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                        child: Text(label,
                            style: oText(13,
                                c: _days.length == set.length && _days.containsAll(set) ? _color : OC.muted,
                                w: FontWeight.w800)),
                      ),
                    ),
                ]),
                section('Block'),
                Pressable(
                  scale: 0.97,
                  onTap: _pickApps,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: border, width: 1.5),
                    ),
                    child: Row(children: [
                      AppStack(apps: _apps, size: 30, max: 4),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(_apps.isEmpty ? 'Choose apps' : '${_apps.length} ${_apps.length == 1 ? 'item' : 'items'}',
                              style: oText(15, w: FontWeight.w900)),
                          Text(_apps.isEmpty ? 'Apps, categories or websites' : appSummary(_apps),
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
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: border, width: 1.5),
                  ),
                  child: Row(children: [
                    const Icon(Icons.lock_outline_rounded, color: OC.inkSoft, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Strict mode', style: oText(15, w: FontWeight.w900)),
                        Text('No breaks or removing apps while it runs',
                            style: oText(12, c: OC.muted, w: FontWeight.w700)),
                      ]),
                    ),
                    OSwitch(
                      value: _strict,
                      color: _color,
                      onTap: () {
                        if (!_guard()) return;
                        setState(() => _strict = !_strict);
                      },
                    ),
                  ]),
                ),
                section('Color on Oru'),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final c in free)
                    Pressable(
                      onTap: () => setState(() => _color = c),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOutBack,
                        width: 38,
                        height: 38,
                        padding: EdgeInsets.all(c == _color ? 4 : 0),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: c == _color ? c : Colors.transparent, width: 2.5),
                        ),
                        child: Container(
                          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                          child: c == _color
                              ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                              : null,
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 8),
                Text('Only colors no other shield uses, so every shield stands out on Oru.',
                    style: oText(11.5, c: OC.muted, w: FontWeight.w700)),
                if (_sh != null) ...[
                  const SizedBox(height: 18),
                  Center(
                    child: Pressable(
                      onTap: _delete,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text('Delete shield',
                            style: oText(14, c: const Color(0xFFE5484D), w: FontWeight.w800)),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(18, 12, 18, 14 + mq.padding.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                child: _note == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(_note!,
                            textAlign: TextAlign.center,
                            style: oText(13.5, c: const Color(0xFFE5484D), w: FontWeight.w800)),
                      ),
              ),
              PillButton(
              label: _sh == null ? 'Create shield' : 'Save changes',
              icon: _sh == null ? Icons.shield_rounded : null,
              color: _color,
              width: double.infinity,
              height: 56,
              onTap: _save,
            ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.sub, required this.on, required this.color, required this.onTap});
  final String label, sub;
  final bool on;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: on ? color : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: on ? color : const Color(0xFFE3E9F1), width: 1.5),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: oText(13, c: on ? Colors.white : OC.ink, w: FontWeight.w900)),
            Text(sub,
                style: oText(10.5, c: on ? Colors.white.withValues(alpha: 0.85) : OC.muted, w: FontWeight.w700)),
          ]),
        ),
      );
}

/// A wheel time picker in a sheet. Returns minutes from midnight.
Future<int?> showTimeWheel(BuildContext context, String title, int minute, Color color) {
  var v = (minute / 5).round() * 5 % 1440;
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (c) => Container(
      padding: EdgeInsets.fromLTRB(20, 14, 12, 10 + MediaQuery.of(c).padding.bottom),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: Text(title, style: oText(20))),
          Pressable(
            onTap: () => Navigator.pop(c, v),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Text('Done', style: oText(16, c: color, w: FontWeight.w900)),
            ),
          ),
        ]),
        SizedBox(
          height: 216,
          child: CupertinoDatePicker(
            mode: CupertinoDatePickerMode.time,
            minuteInterval: 5,
            initialDateTime: DateTime(2000, 1, 1, v ~/ 60, v % 60),
            onDateTimeChanged: (d) => v = d.hour * 60 + d.minute,
          ),
        ),
      ]),
    ),
  );
}
