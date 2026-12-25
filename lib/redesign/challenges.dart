import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'challenge_tracking.dart';
import 'home_sections.dart';
import 'mascot.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Home card for a 10-day challenge. Shows progress once it's started.
class ChallengeCard extends StatelessWidget {
  const ChallengeCard({super.key, required this.c, required this.onTap});
  final Challenge c;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final white70 = Colors.white.withValues(alpha: 0.75);
    return Pressable(
      onTap: onTap,
      scale: 0.97,
      child: Container(
        height: 118,
        width: double.infinity,
        decoration: BoxDecoration(
          color: c.color,
          borderRadius: BorderRadius.circular(22),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          Positioned(
            right: -14,
            bottom: -40,
            width: 140,
            height: 150,
            child: Mascot(pose: c.pose, face: c.face),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 130, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(
                  c.finished
                      ? 'Completed'
                      : c.started
                          ? 'Day ${c.dayNumber} of 10'
                          : '10-day challenge',
                  style: oText(11.5, c: white70, w: FontWeight.w900),
                ),
                if (c.started && !c.finished) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(OruvState.i.needsApps(c) ? 'Pick your apps' : 'Active',
                        style: oText(10.5, c: Colors.white, w: FontWeight.w900)),
                  ),
                ],
              ]),
              const SizedBox(height: 4),
              Text(c.title, style: oText(19, c: Colors.white, w: FontWeight.w900, h: 1.1)),
              const Spacer(),
              if (c.started)
                DayDots(c: c, size: 11, gap: 4, onColor: Colors.white, offColor: Colors.white.withValues(alpha: 0.3))
              else
                Text(c.tagline, style: oText(12, c: white70, w: FontWeight.w700)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A compact row of 10 dots, one per day.
class DayDots extends StatelessWidget {
  const DayDots({
    super.key,
    required this.c,
    required this.size,
    required this.gap,
    required this.onColor,
    required this.offColor,
  });
  final Challenge c;
  final double size;
  final double gap;
  final Color onColor;
  final Color offColor;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < 10; i++)
          Padding(
            padding: EdgeInsets.only(right: gap),
            child: AnimatedContainer(
              duration: Duration(milliseconds: 300 + i * 40),
              curve: Curves.easeOutBack,
              width: i == c.days.length && !c.finished ? size * 1.8 : size,
              height: size,
              decoration: BoxDecoration(
                color: i < c.days.length && c.days[i] ? onColor : offColor,
                borderRadius: BorderRadius.circular(size),
                border: i == c.days.length && !c.finished
                    ? Border.all(color: onColor, width: 1.5)
                    : null,
              ),
            ),
          ),
      ]);
}

// ============================================================ DETAIL PAGE

class ChallengeDetailPage extends StatefulWidget {
  const ChallengeDetailPage({super.key, required this.c});
  final Challenge c;

  @override
  State<ChallengeDetailPage> createState() => _ChallengeDetailPageState();
}

class _ChallengeDetailPageState extends State<ChallengeDetailPage> {
  final s = OruvState.i;
  int _confetti = 0;
  int _justDone = -1;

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

  Challenge get c => widget.c;

  Future<void> _start() async {
    // Mornings and the detox count time in apps the user picks; ask which.
    if (c.countsApps && !await s.pickChallengeApps(c)) return;
    if (!mounted) return;
    final id = c.shieldId;
    if (id != null) {
      // The challenge runs on a shield; it has to block something first.
      final sh = s.shieldById(id);
      if (sh.blockedCount == 0) {
        final r = await showShieldEditor(context, shield: sh);
        if (!mounted || r == null || sh.blockedCount == 0) return;
      }
    }
    HapticFeedback.heavyImpact();
    s.startChallenge(c);
    setState(() => _confetti++);
    await s.askForNotifications();
  }

  /// Preview only: settle today by hand.
  void _settle(bool done) {
    HapticFeedback.mediumImpact();
    _justDone = done ? c.days.length : -1;
    s.settleChallengeDay(c, done);
    if (c.finished) setState(() => _confetti++);
  }

  Future<void> _quit() async {
    final ok = await showOSheet<bool>(context, builder: (ctx) {
      return Column(children: [
        const SizedBox(
          width: 140,
          height: 150,
          child: Mascot(pose: MascotPose.idle, face: MascotFace.sleepy),
        ),
        const SizedBox(height: 10),
        Text('Leave ${c.title}?', textAlign: TextAlign.center, style: oText(22)),
        const SizedBox(height: 6),
        Text('You’ll lose your ${c.done}-day progress. You can start again anytime.',
            textAlign: TextAlign.center, style: oText(14, c: OC.inkSoft, w: FontWeight.w600)),
        const SizedBox(height: 20),
        PillButton(
          label: 'Keep going',
          color: c.color,
          width: double.infinity,
          onTap: () => Navigator.pop(ctx, false),
        ),
        const SizedBox(height: 6),
        Pressable(
          onTap: () => Navigator.pop(ctx, true),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Leave challenge', style: oText(14, c: const Color(0xFFEF4444))),
          ),
        ),
      ]);
    });
    if (ok == true) s.quitChallenge(c);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final shield = c.shieldId == null ? null : s.shieldById(c.shieldId!);

    return Scaffold(
      backgroundColor: c.color,
      body: Stack(children: [
        CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _header(mq)),
            SliverToBoxAdapter(
              child: Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
                ),
                padding: EdgeInsets.fromLTRB(20, 24, 20, 120 + mq.padding.bottom),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _sectionTitle(c.started ? 'Your 10 days' : 'The 10 days'),
                  const SizedBox(height: 12),
                  _DayGrid(c: c, justDone: _justDone),
                  const SizedBox(height: 10),
                  Text(
                    c.finished
                        ? (c.done == 10
                            ? 'All 10 days done. Oru is very proud of you.'
                            : 'Challenge over. You kept ${c.done} of 10 days.')
                        : c.started && c.days.isNotEmpty
                            ? '${c.done} of ${c.days.length} days kept so far. Oru checks each day off on its own.'
                            : c.started
                                ? 'Oru checks each day off on its own when it ends.'
                                : 'Day 1 starts today. Oru keeps track and checks off each day for you.',
                    style: oText(12.5, c: OC.inkSoft, w: FontWeight.w700, h: 1.35),
                  ),
                  const SizedBox(height: 26),
                  _sectionTitle('What counts as a day'),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: c.color.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Icons.check_circle_rounded, color: c.color),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(c.rule, style: oText(14, c: OC.ink, w: FontWeight.w800, h: 1.35)),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 26),
                  _sectionTitle('How it works'),
                  const SizedBox(height: 6),
                  for (var i = 0; i < c.steps.length; i++)
                    Enter(
                      delay: Duration(milliseconds: 200 + i * 90),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Row(children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: c.color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Icon(c.steps[i].$1, color: c.color, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(c.steps[i].$2,
                                style: oText(14, c: OC.ink, w: FontWeight.w700, h: 1.3)),
                          ),
                        ]),
                      ),
                    ),
                  if (shield != null) ...[
                    const SizedBox(height: 22),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE3E9F1), width: 1.5),
                      ),
                      child: Row(children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(color: shield.color, borderRadius: BorderRadius.circular(11)),
                          child: const Icon(Icons.shield_rounded, size: 18, color: Colors.white),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Uses your ${shield.name}', style: oText(13.5, w: FontWeight.w900)),
                            Text('${shield.time} · ${shield.apps.length} apps',
                                style: oText(11.5, c: OC.muted, w: FontWeight.w700)),
                          ]),
                        ),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: shield.enabled
                                ? const Color(0xFF16A34A).withValues(alpha: 0.12)
                                : OC.field,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(shield.enabled ? 'On' : 'Off',
                              style: oText(10.5,
                                  c: shield.enabled ? const Color(0xFF16A34A) : OC.muted,
                                  w: FontWeight.w900)),
                        ),
                      ]),
                    ),
                  ],
                  if (c.countsApps && c.started && !c.finished) ...[
                    const SizedBox(height: 22),
                    _countedApps(),
                  ],
                  const SizedBox(height: 26),
                  _sectionTitle('Why it helps'),
                  const SizedBox(height: 8),
                  Text(c.why, style: oText(14, c: OC.inkSoft, w: FontWeight.w600, h: 1.45)),
                  if (c.started && !c.finished) ...[
                    const SizedBox(height: 26),
                    Center(
                      child: Pressable(
                        onTap: _quit,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text('Leave challenge', style: oText(13.5, c: OC.muted)),
                        ),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ],
        ),
        // Back button.
        Positioned(
          top: mq.padding.top + 8,
          left: 14,
          child: CircleIconButton(
            icon: Icons.arrow_back_rounded,
            bg: Colors.white.withValues(alpha: 0.9),
            onTap: () => Navigator.pop(context),
          ),
        ),
        // Bottom action.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 14 + mq.padding.bottom),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white.withValues(alpha: 0), Colors.white, Colors.white],
                stops: const [0, 0.35, 1],
              ),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              child: _bottom(),
            ),
          ),
        ),
        if (_confetti > 0)
          Positioned.fill(child: IgnorePointer(child: Confetti(key: ValueKey(_confetti), count: 90))),
      ]),
    );
  }

  /// The apps Mornings or the detox counts, with a way to pick or change them.
  Widget _countedApps() {
    final missing = s.needsApps(c);
    final n = s.challengeApps[c.id] ?? 0;
    final limit = c.id == 'mornings' ? 'under 5 minutes from 7 to 9 AM' : '30 minutes a day in total';
    return Pressable(
      onTap: () async {
        HapticFeedback.selectionClick();
        await s.pickChallengeApps(c);
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: missing ? c.color : const Color(0xFFE3E9F1), width: 1.5),
        ),
        child: Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: c.color, borderRadius: BorderRadius.circular(11)),
            child: const Icon(Icons.timer_rounded, size: 18, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.id == 'mornings' ? 'Apps that count' : 'Your social apps',
                  style: oText(13.5, w: FontWeight.w900)),
              Text(
                  missing
                      ? 'None picked, so nothing is being counted'
                      : s.live
                          ? '$n picked · $limit'
                          : limit[0].toUpperCase() + limit.substring(1),
                  style: oText(11.5, c: missing ? OC.ink : OC.muted, w: FontWeight.w700)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: missing ? c.color : OC.field,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(missing ? 'Pick' : 'Change',
                style: oText(11, c: missing ? Colors.white : OC.ink, w: FontWeight.w900)),
          ),
        ]),
      ),
    );
  }

  Widget _bottom() {
    if (!c.started) {
      return PillButton(
        key: const ValueKey('start'),
        label: 'Start challenge',
        icon: Icons.flag_rounded,
        color: c.color,
        width: double.infinity,
        height: 56,
        onTap: _start,
      );
    }
    if (c.finished) {
      return PillButton(
        key: const ValueKey('done'),
        label: 'Challenge complete!',
        icon: Icons.emoji_events_rounded,
        color: c.color,
        width: double.infinity,
        height: 56,
        onTap: () => Navigator.pop(context),
      );
    }
    final t = s.challengeToday(c);
    final slipped = t.state == DayState.slipped;
    final tint = slipped ? OC.muted : c.color;
    return Column(key: const ValueKey('going'), mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: slipped ? OC.field : Color.alphaBlend(c.color.withValues(alpha: 0.1), Colors.white),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(
              slipped
                  ? Icons.nightlight_round
                  : t.state == DayState.notYet
                      ? Icons.schedule_rounded
                      : Icons.hourglass_top_rounded,
              size: 18,
              color: tint,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(t.text, style: oText(12.5, c: OC.ink, w: FontWeight.w800, h: 1.3)),
            ),
          ]),
          if (t.minutes != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (t.minutes! / deepGoal).clamp(0, 1).toDouble(),
                minHeight: 6,
                color: c.color,
                backgroundColor: c.color.withValues(alpha: 0.15),
              ),
            ),
          ],
        ]),
      ),
      // On the phone days settle on their own; the preview needs buttons.
      if (!s.live) ...[
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _previewButton('Preview: keep today', () => _settle(true))),
          const SizedBox(width: 8),
          Expanded(child: _previewButton('Preview: slip up', () {
            HapticFeedback.mediumImpact();
            s.slipChallenge(c);
          })),
        ]),
      ],
    ]);
  }

  Widget _previewButton(String label, VoidCallback onTap) => Pressable(
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: c.color.withValues(alpha: 0.4), width: 1.5),
          ),
          child: Text(label, style: oText(13, c: c.color, w: FontWeight.w900)),
        ),
      );

  Widget _header(MediaQueryData mq) {
    return SizedBox(
      height: 330 + mq.padding.top,
      child: Stack(children: [
        // Soft rings behind the mascot.
        Positioned.fill(
          child: ClockBuilder(
            builder: (_, t) => CustomPaint(painter: _RingsPainter(t)),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: mq.padding.top + 24,
          child: Center(
            child: Enter(
              scale: 0.5,
              curve: Curves.elasticOut,
              duration: const Duration(milliseconds: 900),
              child: ClockBuilder(
                builder: (_, t) => Transform.translate(
                  offset: Offset(0, math.sin(t * 2) * 5),
                  child: SizedBox(
                    width: 150,
                    height: 165,
                    child: Mascot(pose: c.finished ? MascotPose.cheer : c.pose, face: c.face),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 22,
          right: 22,
          bottom: 22,
          child: Column(children: [
            Text(
              c.finished ? 'Completed' : c.started ? 'Day ${c.dayNumber} of 10' : '10-day challenge',
              style: oText(13, c: Colors.white.withValues(alpha: 0.8), w: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(c.title, textAlign: TextAlign.center, style: oText(28, c: Colors.white, h: 1.1)),
            const SizedBox(height: 4),
            Text(c.tagline,
                textAlign: TextAlign.center,
                style: oText(14, c: Colors.white.withValues(alpha: 0.9), w: FontWeight.w700)),
          ]),
        ),
      ]),
    );
  }

  Widget _sectionTitle(String t) => Text(t, style: oText(18));
}

class _DayGrid extends StatelessWidget {
  const _DayGrid({required this.c, required this.justDone});
  final Challenge c;
  final int justDone;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      const cols = 5;
      const gap = 10.0;
      final size = (box.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(spacing: gap, runSpacing: gap, children: [
        for (var i = 0; i < 10; i++) _cell(i, size),
      ]);
    });
  }

  Widget _cell(int i, double size) {
    final done = i < c.days.length && c.days[i];
    final missed = i < c.days.length && !c.days[i];
    final today = c.started && !c.finished && i == c.days.length;
    final child = AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      width: size,
      height: size * 0.92,
      decoration: BoxDecoration(
        color: done ? c.color : (today ? c.color.withValues(alpha: 0.08) : OC.field),
        borderRadius: BorderRadius.circular(18),
        border: today ? Border.all(color: c.color, width: 2) : null,
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (done)
          TweenAnimationBuilder<double>(
            key: ValueKey('d$i${i == justDone}'),
            tween: Tween(begin: i == justDone ? 0 : 1, end: 1),
            duration: const Duration(milliseconds: 600),
            curve: Curves.elasticOut,
            builder: (_, v, __) => Transform.scale(
              scale: v,
              child: const Icon(Icons.check_rounded, color: Colors.white, size: 26),
            ),
          )
        else if (missed)
          const Icon(Icons.close_rounded, color: OC.muted, size: 24)
        else
          Text('${i + 1}',
              style: oText(18, c: today ? c.color : OC.muted, w: FontWeight.w900)),
        Text(
          done
              ? 'Day ${i + 1}'
              : missed
                  ? 'Missed'
                  : today
                      ? 'Today'
                      : 'Day',
          style: oText(9.5,
              c: done ? Colors.white.withValues(alpha: 0.85) : (today ? c.color : OC.muted),
              w: FontWeight.w800),
        ),
      ]),
    );
    if (!today) return child;
    return ClockBuilder(builder: (_, t) {
      final p = 1 + 0.04 * math.sin(t * 3);
      return Transform.scale(scale: p, child: child);
    });
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.42);
    for (var i = 0; i < 3; i++) {
      final p = ((t * 0.35 + i / 3) % 1);
      canvas.drawCircle(
        center,
        70 + p * 140,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.22 * (1 - p)),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => true;
}
