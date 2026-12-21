import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'native/shield_engine.dart';
import 'shield_widgets.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Opened from home's Screen time card: where the time went, by hour or day,
/// app and category.
///
/// On iPhone the real page is native (ScreenTimeScreen in OruvShieldEngine.swift,
/// body drawn by OruvScreenTimeDetailReport.swift), because usage data can't
/// leave the report extension. This Flutter version is the web preview's
/// stand-in with sample data, and the "allow Screen Time" note on iPhone.
class ScreenTimePage extends StatefulWidget {
  const ScreenTimePage({super.key});

  @override
  State<ScreenTimePage> createState() => _ScreenTimePageState();
}

class _ScreenTimePageState extends State<ScreenTimePage> {
  final s = OruvState.i;
  int _range = 0; // 0 = today, 1 = this week
  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);

    return Scaffold(
      backgroundColor: OC.bg,
      body: Padding(
        padding: EdgeInsets.only(top: mq.padding.top),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Row(
                children: [
                  CircleIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.pop(context)),
                  const SizedBox(width: 12),
                  Text('Screen time', style: oText(20, w: FontWeight.w900)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
              child: DecoratedBox(
                decoration: BoxDecoration(color: OC.field, borderRadius: BorderRadius.circular(20)),
                child: Segments(
                  labels: const ['Today', 'This week'],
                  index: _range,
                  onTap: (i) => setState(() => _range = i),
                ),
              ),
            ),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (ShieldEngine.i.supported && s.live && !s.screenTimeAllowed) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Text(
          'Allow Screen Time in settings to see where your time goes.',
          style: oText(14, c: OC.muted, w: FontWeight.w700, h: 1.4),
        ),
      );
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: _MockBody(key: ValueKey(_range), week: _range == 1, s: s),
    );
  }
}

// ============================================================ preview body

class _Use {
  const _Use(this.app, this.min, this.opens);
  final BlockApp app;
  final int min;
  final int opens;
}

/// Same layout as the native report, from sample numbers.
class _MockBody extends StatefulWidget {
  const _MockBody({super.key, required this.week, required this.s});
  final bool week;
  final OruvState s;

  @override
  State<_MockBody> createState() => _MockBodyState();
}

class _MockBodyState extends State<_MockBody> {
  bool get week => widget.week;
  OruvState get s => widget.s;

  /// The tapped hour (today) or day (week). Hero and Most used show only it,
  /// and it stays picked: tapping the current hour or today's bar (or the
  /// picked bar again) goes back to the whole day or week (same as the
  /// native report).
  int? _hour;

  void _tapHour(int i, List<int> b) {
    final current = week ? b.length - 1 : DateTime.now().hour;
    final back = i == current || i == _hour;
    if (!back && b[i] == 0) return;
    setState(() => _hour = back ? null : i);
  }

  static String _hourRange(int h) {
    String f(int x) => '${x % 12 == 0 ? 12 : x % 12} ${x % 24 < 12 ? 'AM' : 'PM'}';
    return '${f(h)} – ${f(h + 1)}';
  }

  /// "Tuesday", or "Today" for the week's last day.
  static String _dayName(int i) {
    const long = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    return i == 6 ? 'Today' : long[DateTime.now().subtract(Duration(days: 6 - i)).weekday - 1];
  }

  String _pickedSubtitle(int i) => !week ? 'from ${_hourRange(i)}' : (i == 6 ? 'today' : 'on ${_dayName(i)}');

  String _pickedTitle(int i) => !week ? 'Used ${_hourRange(i)}' : (i == 6 ? 'Used today' : 'Used on ${_dayName(i)}');

  /// Sample: a few of the apps in an hour (more in a day), split unevenly.
  List<_Use> _hourApps(int h, int minutes, List<_Use> day) {
    if (minutes == 0 || day.isEmpty) return [];
    final r = math.Random(h * 31 + (week ? 101 : 7));
    final pool = [...day.take(week ? 10 : 6)]..shuffle(r);
    final n = math.min(pool.length, week ? 4 + r.nextInt(4) : 2 + r.nextInt(3));
    final w = [for (var i = 0; i < n; i++) 1 + r.nextInt(6)];
    final sum = w.fold<int>(0, (a, b) => a + b);
    final out = [
      for (var i = 0; i < n; i++) _Use(pool[i].app, minutes * w[i] ~/ sum, (week ? 6 : 1) + r.nextInt(week ? 20 : 4)),
    ].where((u) => u.min > 0).toList()..sort((a, b) => b.min.compareTo(a.min));
    return out;
  }

  // Share of the day by hour, roughly how a phone gets used.
  static const _shape = [0, 0, 0, 0, 0, 0, 1, 4, 6, 3, 2, 3, 5, 3, 2, 2, 3, 4, 5, 6, 8, 9, 6, 2];

  List<int> get _buckets {
    if (week) {
      return s.screenWeek.isEmpty ? List.filled(7, 0) : s.screenWeek;
    }
    final now = DateTime.now().hour;
    final total = s.screenTimeMin;
    final w = [for (var h = 0; h < 24; h++) h <= now ? _shape[h] : 0];
    final sum = w.fold<int>(0, (a, b) => a + b);
    if (sum == 0 || total == 0) return List.filled(24, 0);
    final out = [for (final x in w) (total * x ~/ sum)];
    out[now] += total - out.fold<int>(0, (a, b) => a + b);
    return out;
  }

  List<_Use> _apps(int total) {
    const split = [
      (Apps.instagram, 0.31, 0.24),
      (Apps.tiktok, 0.24, 0.18),
      (Apps.youtube, 0.16, 0.08),
      (Apps.x, 0.09, 0.14),
      (Apps.reddit, 0.07, 0.10),
      (Apps.snapchat, 0.05, 0.12),
      (Apps.netflix, 0.04, 0.02),
      (Apps.amazon, 0.025, 0.05),
      (Apps.discord, 0.015, 0.04),
      (Apps.pinterest, 0.01, 0.03),
    ];
    final opens = week ? 640 : 86;
    return [
      for (final (a, t, o) in split)
        if ((total * t).round() > 0) _Use(a, (total * t).round(), (opens * o).round()),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final b = _buckets;
    final total = b.fold<int>(0, (a, x) => a + x);
    final days = week ? math.max(1, b.take(6).where((x) => x > 0).length + 1) : 1;
    final dayApps = _apps(total);
    final hour = _hour;
    final apps = hour == null ? dayApps : _hourApps(hour, b[hour], dayApps);
    final pickups = week ? 640 : 86;
    final alerts = week ? 910 : 124;

    final peak = b.isEmpty ? 0 : b.indexOf(b.reduce(math.max));
    final dayNames = _weekdayLabels();
    return ListView(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 40 + MediaQuery.of(context).padding.bottom),
      children: [
        _Chart(
          buckets: b,
          week: week,
          labels: dayNames,
          headline: hour != null ? fmtMin(b[hour]) : fmtMin(week ? total / days : total),
          subtitle: hour != null
              ? _pickedSubtitle(hour)
              : week
              ? 'a day on average · ${fmtMin(total)} this week'
              : 'so far today',
          selected: hour,
          onTap: (i) => _tapHour(i, b),
        ),
        if (total == 0)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Text(
              week ? 'No screen time this week yet.' : 'No screen time yet today.',
              style: oText(14, c: OC.muted, w: FontWeight.w700),
            ),
          )
        else ...[
          const SizedBox(height: 10),
          Row(
            children: [
              _Stat(week ? '${pickups ~/ days}' : '$pickups', week ? 'pickups a day' : 'pickups', _coral),
              const SizedBox(width: 10),
              week
                  ? _Stat(dayNames[peak] == 'Today' ? 'Today' : dayNames[peak], 'busiest day', _amber)
                  : const _Stat('7:12 AM', 'first pickup', _amber),
              const SizedBox(width: 10),
              _Stat(week ? '${alerts ~/ days}' : '$alerts', week ? 'alerts a day' : 'notifications', _purple),
            ],
          ),
          const SizedBox(height: 26),
          _Title(hour == null ? 'Most used' : _pickedTitle(hour)),
          for (final u in apps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  AppTile(app: u.app, size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(u.app.name, style: oText(15, w: FontWeight.w900)),
                            ),
                            Text(fmtMin(u.min), style: oText(14, w: FontWeight.w900)),
                          ],
                        ),
                        const SizedBox(height: 5),
                        _Bar(u.min / apps.first.min),
                        const SizedBox(height: 5),
                        Text(
                          'Opened ${week && hour == null ? math.max(1, u.opens ~/ days) : u.opens} times${week && hour == null ? ' a day' : ''}',
                          style: oText(11.5, c: OC.muted, w: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  static List<String> _weekdayLabels() {
    const short = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final today = DateTime.now();
    return [for (var i = 6; i >= 0; i--) i == 0 ? 'Today' : short[today.subtract(Duration(days: i)).weekday - 1]];
  }
}

// Same gradients as home's cards (keep in step with OruvScreenTimeDetailReport.swift).
const _skyBlue = [Color(0xFF6AAEFF), Color(0xFF3D8FF5)]; // home's Screen time card
const _coral = [Color(0xFFFF7A59), Color(0xFFF43F5E)]; // home's Urges card
const _amber = [Color(0xFFFFB547), Color(0xFFF59E0B)];
const _purple = [Color(0xFF8B7BFF), Color(0xFF6D4AF0)];

class _Chart extends StatelessWidget {
  const _Chart({
    required this.buckets,
    required this.week,
    required this.labels,
    required this.headline,
    required this.subtitle,
    this.selected,
    this.onTap,
  });
  final int? selected;
  final ValueChanged<int>? onTap;
  final List<int> buckets;
  final bool week;
  final List<String> labels;
  final String headline;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final top = math.max(week ? 60 : 5, buckets.isEmpty ? 1 : buckets.reduce(math.max));
    final now = DateTime.now().hour;
    final gap = week ? 10.0 : 3.0;
    final white = Colors.white;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _skyBlue),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Big faint phone in the corner, like home's card.
          Positioned(
            right: -14,
            top: -10,
            child: Transform.rotate(
              angle: -0.3,
              child: Icon(Icons.phone_iphone_rounded, size: 100, color: white.withValues(alpha: 0.16)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headline,
                  style: oText(40, c: white, w: FontWeight.w900, h: 1.1),
                ),
                Text(
                  subtitle,
                  style: oText(14, c: white.withValues(alpha: 0.85), w: FontWeight.w700),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 110,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < buckets.length; i++)
                        Expanded(
                          // The whole column is the tap target: the bars are thin.
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onTap == null ? null : () => onTap!(i),
                            child: Container(
                              alignment: Alignment.bottomCenter,
                              padding: EdgeInsets.symmetric(horizontal: gap / 2),
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0, end: buckets[i] / top),
                                duration: Duration(milliseconds: 500 + i * (week ? 70 : 15)),
                                curve: Curves.easeOutCubic,
                                builder: (_, v, __) => Container(
                                  height: buckets[i] > 0 ? math.max(4, 110 * v) : 3,
                                  decoration: BoxDecoration(
                                    // A tapped bar stands out; the rest fade back.
                                    color: white.withValues(
                                      alpha: selected != null
                                          ? (selected == i ? 1 : 0.22)
                                          : (week ? i == buckets.length - 1 : i == now)
                                          ? 1
                                          : 0.42,
                                    ),
                                    borderRadius: BorderRadius.circular(week ? 6 : 3),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (week)
                      for (var i = 0; i < labels.length; i++)
                        Expanded(
                          child: Text(
                            labels[i],
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            style: oText(
                              11,
                              c: white.withValues(alpha: i == labels.length - 1 ? 1 : 0.8),
                              w: FontWeight.w800,
                            ),
                          ),
                        )
                    else
                      for (final l in const ['12 AM', '6 AM', '12 PM', '6 PM'])
                        Expanded(
                          child: Text(
                            l,
                            style: oText(11, c: white.withValues(alpha: 0.8), w: FontWeight.w800),
                          ),
                        ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label, this.colors);
  final String value;
  final String label;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            child: Text(
              value,
              style: oText(19, c: Colors.white, w: FontWeight.w900),
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: oText(11.5, c: Colors.white.withValues(alpha: 0.88), w: FontWeight.w700),
          ),
        ],
      ),
    ),
  );
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: oText(17, w: FontWeight.w900)),
  );
}

class _Bar extends StatelessWidget {
  const _Bar(this.fraction);
  final double fraction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, c) => Stack(
      children: [
        Container(
          height: 6,
          decoration: BoxDecoration(color: OC.line, borderRadius: BorderRadius.circular(3)),
        ),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (_, v, __) => Container(
            width: math.max(6, c.maxWidth * v),
            height: 6,
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: _skyBlue),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ],
    ),
  );
}
