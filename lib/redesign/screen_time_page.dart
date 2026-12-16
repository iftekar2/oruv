import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'native/shield_engine.dart';
import 'shield_widgets.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Opened from home's Screen time card: where the time went, by hour or day,
/// app and category.
///
/// On iPhone the body is drawn by the Screen Time report extension (usage
/// data can't leave it; see OruvScreenTimeDetailReport.swift). Elsewhere,
/// such as the web preview, [_MockBody] draws the same layout from sample data.
class ScreenTimePage extends StatefulWidget {
  const ScreenTimePage({super.key});

  @override
  State<ScreenTimePage> createState() => _ScreenTimePageState();
}

class _ScreenTimePageState extends State<ScreenTimePage> {
  final s = OruvState.i;
  int _range = 0; // 0 = today, 1 = this week
  Animation<double>? _route;

  bool get _native => ShieldEngine.i.supported && s.live;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final a = ModalRoute.of(context)?.animation;
    if (a != _route) {
      _route?.removeStatusListener(_onRoute);
      _route = a?..addStatusListener(_onRoute);
    }
  }

  void _onRoute(AnimationStatus _) => setState(() {});

  @override
  void dispose() {
    _route?.removeStatusListener(_onRoute);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // Native views don't follow the wave clip, so the report only shows once
    // the page is fully in (and goes away as soon as it starts to leave).
    final settled = _route == null || _route!.status == AnimationStatus.completed;
    final route = ModalRoute.of(context);
    final front = settled && (route == null || route.isCurrent);

    return Scaffold(
      backgroundColor: OC.bg,
      body: Padding(
        padding: EdgeInsets.only(top: mq.padding.top),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Row(children: [
              CircleIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.pop(context)),
              const SizedBox(width: 12),
              Text('Screen time', style: oText(20, w: FontWeight.w900)),
            ]),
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
          Expanded(child: _body(front)),
        ]),
      ),
    );
  }

  Widget _body(bool front) {
    if (_native) {
      if (!s.screenTimeAllowed) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text('Allow Screen Time in settings to see where your time goes.',
              style: oText(14, c: OC.muted, w: FontWeight.w700, h: 1.4)),
        );
      }
      if (!front) return const SizedBox.shrink();
      return UiKitView(
        key: ValueKey('st-$_range'),
        viewType: 'oruv/screen_time_detail',
        creationParams: {'range': _range == 1 ? 'week' : 'today'},
        creationParamsCodec: const StandardMessageCodec(),
        // The report scrolls itself.
        gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
          Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
        },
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
class _MockBody extends StatelessWidget {
  const _MockBody({super.key, required this.week, required this.s});
  final bool week;
  final OruvState s;

  // Share of the day by hour, roughly how a phone gets used.
  static const _shape = [
    0, 0, 0, 0, 0, 0, 1, 4, 6, 3, 2, 3, 5, 3, 2, 2, 3, 4, 5, 6, 8, 9, 6, 2,
  ];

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
    final apps = _apps(total);
    final pickups = week ? 640 : 86;
    final alerts = week ? 910 : 124;

    final cats = <String, int>{};
    for (final u in apps) {
      cats[u.app.cat] = (cats[u.app.cat] ?? 0) + u.min;
    }
    final catList = cats.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    final peak = b.isEmpty ? 0 : b.indexOf(b.reduce(math.max));
    final dayNames = _weekdayLabels();
    final insights = <(IconData, String)>[
      if (apps.isNotEmpty)
        (Icons.pie_chart_outline_rounded,
            '${apps.first.app.name} took ${(apps.first.min / total * 100).round()}% of your screen time.'),
      if (total > 0)
        week
            ? (Icons.calendar_today_outlined,
                '${peak == 6 ? 'Today' : _weekdayLong(6 - peak)} was your heaviest day, at ${fmtMin(b[peak])}.')
            : (Icons.schedule_rounded,
                'Your busiest hour was ${_hour(peak)}, with ${fmtMin(b[peak])} on screen.'),
      if (apps.isNotEmpty)
        () {
          final o = apps.reduce((a, c) => c.opens > a.opens ? c : a);
          return (Icons.touch_app_outlined,
              'You opened ${o.app.name} ${week ? o.opens ~/ days : o.opens} times${week ? ' a day' : ''}.');
        }(),
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 40 + MediaQuery.of(context).padding.bottom),
      children: [
        Text(fmtMin(week ? total / days : total), style: oText(40, w: FontWeight.w900, h: 1.1)),
        Text(week ? 'a day on average · ${fmtMin(total)} this week' : 'so far today',
            style: oText(14, c: OC.muted, w: FontWeight.w700)),
        const SizedBox(height: 18),
        _Chart(buckets: b, week: week, labels: dayNames),
        if (total == 0)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Text(week ? 'No screen time this week yet.' : 'No screen time yet today.',
                style: oText(14, c: OC.muted, w: FontWeight.w700)),
          )
        else ...[
          const SizedBox(height: 12),
          Row(children: [
            _Stat(week ? '${pickups ~/ days}' : '$pickups', week ? 'pickups a day' : 'pickups'),
            const SizedBox(width: 10),
            week ? _Stat(dayNames[peak] == 'Today' ? 'Today' : dayNames[peak], 'busiest day') : const _Stat('7:12 AM', 'first pickup'),
            const SizedBox(width: 10),
            _Stat(week ? '${alerts ~/ days}' : '$alerts', week ? 'alerts a day' : 'notifications'),
          ]),
          const SizedBox(height: 26),
          const _Title('What stands out'),
          for (final (icon, text) in insights)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(icon, size: 17, color: OC.inkSoft),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(text, style: oText(14.5, w: FontWeight.w700, h: 1.35))),
              ]),
            ),
          const SizedBox(height: 16),
          const _Title('Most used'),
          for (final u in apps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                AppTile(app: u.app, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(u.app.name, style: oText(15, w: FontWeight.w900))),
                      Text(fmtMin(u.min), style: oText(14, w: FontWeight.w900)),
                    ]),
                    const SizedBox(height: 5),
                    _Bar(u.min / apps.first.min),
                    const SizedBox(height: 5),
                    Text('Opened ${week ? math.max(1, u.opens ~/ days) : u.opens} times${week ? ' a day' : ''}',
                        style: oText(11.5, c: OC.muted, w: FontWeight.w700)),
                  ]),
                ),
              ]),
            ),
          if (catList.length > 1) ...[
            const SizedBox(height: 18),
            const _Title('By category'),
            for (final e in catList)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(e.key, style: oText(14.5, w: FontWeight.w900))),
                    Text(fmtMin(e.value), style: oText(14, w: FontWeight.w900)),
                  ]),
                  const SizedBox(height: 5),
                  _Bar(e.value / catList.first.value),
                ]),
              ),
          ],
        ],
      ],
    );
  }

  static List<String> _weekdayLabels() {
    const short = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final today = DateTime.now();
    return [
      for (var i = 6; i >= 0; i--)
        i == 0 ? 'Today' : short[today.subtract(Duration(days: i)).weekday - 1],
    ];
  }

  static String _weekdayLong(int daysAgo) {
    const long = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    return long[DateTime.now().subtract(Duration(days: daysAgo)).weekday - 1];
  }

  static String _hour(int h) => h == 0 ? '12 AM' : h < 12 ? '$h AM' : h == 12 ? '12 PM' : '${h - 12} PM';
}

class _Chart extends StatelessWidget {
  const _Chart({required this.buckets, required this.week, required this.labels});
  final List<int> buckets;
  final bool week;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final top = math.max(week ? 60 : 5, buckets.isEmpty ? 1 : buckets.reduce(math.max));
    final now = DateTime.now().hour;
    final gap = week ? 10.0 : 3.0;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: OC.field, borderRadius: BorderRadius.circular(22)),
      child: Column(children: [
        SizedBox(
          height: 120,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < buckets.length; i++)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: gap / 2),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: buckets[i] / top),
                    duration: Duration(milliseconds: 500 + i * (week ? 70 : 15)),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) => Container(
                      height: buckets[i] > 0 ? math.max(4, 120 * v) : 3,
                      decoration: BoxDecoration(
                        color: (week ? i == buckets.length - 1 : i == now)
                            ? OC.blue
                            : OC.blue.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(week ? 6 : 3),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        Row(children: [
          if (week)
            for (var i = 0; i < labels.length; i++)
              Expanded(
                child: Text(labels[i],
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: oText(11, c: i == labels.length - 1 ? OC.ink : OC.muted, w: FontWeight.w800)),
              )
          else
            for (final l in const ['12 AM', '6 AM', '12 PM', '6 PM'])
              Expanded(child: Text(l, style: oText(11, c: OC.muted, w: FontWeight.w800))),
        ]),
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(color: OC.field, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(child: Text(value, style: oText(19, w: FontWeight.w900))),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: oText(11.5, c: OC.muted, w: FontWeight.w700)),
          ]),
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
        builder: (_, c) => Stack(children: [
          Container(
              height: 6,
              decoration: BoxDecoration(color: OC.line, borderRadius: BorderRadius.circular(3))),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => Container(
              width: math.max(6, c.maxWidth * v),
              height: 6,
              decoration: BoxDecoration(color: OC.blue, borderRadius: BorderRadius.circular(3)),
            ),
          ),
        ]),
      );
}
