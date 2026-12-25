import 'dart:convert';
import 'dart:math' as math;

import 'state.dart';

/// How the 10-day challenges keep score.
///
/// Every challenge day is a calendar day, counted from [Challenge.startedOn].
/// Each kind of challenge watches its own stretch of that day and judges it
/// once that stretch is over:
/// - Phone-free Mornings watches 7 to 9 AM every day, with no shield. The
///   native monitor counts time in the apps the user picked (all of them,
///   ideally): a warning at 3 minutes, and at 5 the day is missed.
/// - Lights Out by 11 watches its shield's window. The day is missed if the
///   user opens a blocked app with "Open for 1 minute" during it, or the
///   shield is off (or has no apps) at any point. The window has to cover
///   11 PM.
/// - Deep Work Builder needs 50 shielded minutes before noon: the Workday
///   window, or shields started by hand.
/// - Doomscroll Detox is missed when the social apps hit 30 minutes (the
///   native monitor locks them and records it).
/// Both usage limits arrive as `limit` marks.
///
/// What happened is kept as [ChallengeMark]s: written by the app when the
/// user changes a shield or finishes a session, and copied from the events
/// the Screen Time extensions record.
class ChallengeMark {
  /// pass: opened a blocked app for a minute. on / off: the shield became
  /// usable or not. focus: a hand-started shield, [at] to [until].
  /// limit: a usage cap was reached (Mornings at 5 minutes, the detox at 30).
  final String kind;
  final DateTime at;
  final DateTime? until;
  const ChallengeMark(this.kind, this.at, [this.until]);

  Map<String, Object?> toJson() => {
        'k': kind,
        'at': at.millisecondsSinceEpoch,
        if (until != null) 'u': until!.millisecondsSinceEpoch,
      };

  static ChallengeMark? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = raw['at'], k = raw['k'], u = raw['u'];
    if (at is! num || k is! String) return null;
    return ChallengeMark(
      k,
      DateTime.fromMillisecondsSinceEpoch(at.toInt()),
      u is num ? DateTime.fromMillisecondsSinceEpoch(u.toInt()) : null,
    );
  }

  static String encode(List<ChallengeMark> marks) => jsonEncode([for (final m in marks) m.toJson()]);
  static List<ChallengeMark> decode(String? s) {
    if (s == null) return [];
    try {
      return [for (final r in jsonDecode(s) as List) ?fromJson(r)];
    } catch (_) {
      return [];
    }
  }
}

/// Where a challenge day stands right now, for the detail page.
enum DayState { notYet, onTrack, slipped }

class ChallengeToday {
  final DayState state;
  final String text;

  /// Deep Work Builder: minutes so far, out of [deepGoal].
  final int? minutes;
  const ChallengeToday(this.state, this.text, [this.minutes]);
}

const deepGoal = 50;

/// Phone-free Mornings: 7 to 9 AM, a warning at 3 minutes of use, missed at 5.
const morningStartHour = 7, morningEndHour = 9, morningWarnMinutes = 3, morningLimitMinutes = 5;

DateTime dateOnly(DateTime t) => DateTime(t.year, t.month, t.day);
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

String _hm(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute == 0 ? '' : ':${d.minute.toString().padLeft(2, '0')}';
  return '$h$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

extension ChallengeRules on Challenge {
  bool get watchesShield => id == 'lights';

  /// Challenges that count time in apps the user picks.
  bool get countsApps => id == 'mornings' || id == 'detox';

  /// The date of day [k] (1-based).
  DateTime dayDate(int k) => addDays(startedOn ?? dateOnly(DateTime.now()), k - 1);

  /// The shield window day [d] is judged on, or null if the shield doesn't
  /// run that day (so it can't be checked off).
  (DateTime, DateTime)? window(Shield? sh, DateTime d) {
    switch (id) {
      case 'deep':
        return (d, d.add(const Duration(hours: 12)));
      case 'detox':
        return (d, addDays(d, 1));
      case 'mornings':
        return (d.add(const Duration(hours: morningStartHour)), d.add(const Duration(hours: morningEndHour)));
    }
    if (sh == null || !sh.scheduled || !sh.dayList.contains(d.weekday)) return null;
    final s = sh.startMinute!, e = sh.endMinute!;
    var len = (e - s + 1440) % 1440;
    if (len == 0) len = 1440;
    final start = DateTime(d.year, d.month, d.day, s ~/ 60, s % 60);
    final end = start.add(Duration(minutes: len));
    if (id == 'lights') {
      final eleven = DateTime(d.year, d.month, d.day, 23);
      if (eleven.isBefore(start) || !eleven.isBefore(end)) return null;
    }
    return (start, end);
  }

  /// When day [d] can be judged.
  DateTime judgeAt(Shield? sh, DateTime d) => window(sh, d)?.$2 ?? addDays(d, 1);

  /// Whether the shield was usable at [t] (on, with apps). Before any mark,
  /// it was: starting a challenge needs a working shield.
  bool okAt(DateTime t) {
    var ok = true;
    for (final m in marks) {
      if (m.at.isAfter(t)) break;
      if (m.kind == 'on') ok = true;
      if (m.kind == 'off') ok = false;
    }
    return ok;
  }

  /// The first thing that broke the window [w] up to [upTo], if anything did.
  ChallengeMark? slipIn((DateTime, DateTime) w, DateTime upTo) {
    final end = upTo.isBefore(w.$2) ? upTo : w.$2;
    if (!okAt(w.$1) && !end.isBefore(w.$1)) return ChallengeMark('off', w.$1);
    for (final m in marks) {
      if (m.at.isBefore(w.$1) || !m.at.isBefore(end)) continue;
      if (m.kind == 'pass' || m.kind == 'off' || m.kind == 'limit') return m;
    }
    return null;
  }

  /// The first usage cap reached in window [w] up to [upTo], if any.
  ChallengeMark? limitIn((DateTime, DateTime) w, DateTime upTo) {
    final end = upTo.isBefore(w.$2) ? upTo : w.$2;
    for (final m in marks) {
      if (m.kind == 'limit' && !m.at.isBefore(w.$1) && m.at.isBefore(end)) return m;
    }
    return null;
  }

  /// Shielded minutes before noon on [d], up to [now].
  int deepMinutes(Shield? workday, DateTime d, DateTime now, {ShieldSession? running}) {
    final noon = d.add(const Duration(hours: 12));
    final cut = now.isBefore(noon) ? now : noon;
    final spans = <(DateTime, DateTime)>[];
    void add(DateTime a, DateTime b) {
      final x = a.isBefore(d) ? d : a;
      final y = b.isAfter(cut) ? cut : b;
      if (y.isAfter(x)) spans.add((x, y));
    }

    for (final m in marks) {
      if (m.kind == 'focus' && m.until != null) add(m.at, m.until!);
    }
    if (running != null) add(running.start, now);
    // The Workday window counts while the shield was on the whole time.
    if (workday != null && workday.scheduled && workday.dayList.contains(d.weekday)) {
      final s = workday.startMinute!, e = workday.endMinute!;
      var len = (e - s + 1440) % 1440;
      if (len == 0) len = 1440;
      final ws = DateTime(d.year, d.month, d.day, s ~/ 60, s % 60);
      final we = ws.add(Duration(minutes: len));
      final broke = !okAt(ws) || marks.any((m) => m.kind == 'off' && !m.at.isBefore(ws) && m.at.isBefore(we));
      if (!broke) add(ws, we);
    }
    // Merge overlaps so time is never counted twice.
    spans.sort((a, b) => a.$1.compareTo(b.$1));
    var total = Duration.zero;
    DateTime? a, b;
    for (final sp in spans) {
      if (b == null || sp.$1.isAfter(b)) {
        if (a != null) total += b!.difference(a);
        a = sp.$1;
        b = sp.$2;
      } else if (sp.$2.isAfter(b)) {
        b = sp.$2;
      }
    }
    if (a != null) total += b!.difference(a);
    return total.inMinutes;
  }

  /// Day [k]'s result, or null while it's still running.
  bool? judge(int k, Shield? sh, DateTime now) {
    final d = dayDate(k);
    if (now.isBefore(judgeAt(sh, d))) return null;
    switch (id) {
      case 'deep':
        return deepMinutes(sh, d, now) >= deepGoal;
      case 'detox':
        return slipIn((d, addDays(d, 1)), now) == null;
      case 'mornings':
        return limitIn(window(sh, d)!, now) == null;
    }
    final w = window(sh, d);
    if (w == null) return false;
    return slipIn(w, now) == null;
  }

  /// The day that's in play right now and how it's going.
  ChallengeToday today(Shield? sh, DateTime now, {ShieldSession? running}) {
    final k = days.length + 1;
    final d = dayDate(k);
    final dayName = k == 1 && d.isAfter(dateOnly(now)) ? 'Day 1' : 'Day $k';
    switch (id) {
      case 'deep':
        final m = deepMinutes(sh, d, now, running: running);
        if (d.isAfter(dateOnly(now))) {
          return const ChallengeToday(DayState.notYet, 'Day 1 starts tomorrow. Get 50 minutes in before noon.', 0);
        }
        if (m >= deepGoal) {
          return ChallengeToday(DayState.onTrack, '$dayName is in the bag: $m minutes before noon.', m);
        }
        return ChallengeToday(
            DayState.onTrack, '$m of $deepGoal minutes so far. Start a shield to get the rest in before noon.', m);
      case 'detox':
        final hit = slipIn((d, addDays(d, 1)), now);
        if (hit != null) {
          return ChallengeToday(
              DayState.slipped, 'You hit 30 minutes at ${_hm(hit.at)}. Social apps rest until midnight.');
        }
        return const ChallengeToday(DayState.onTrack, 'Social apps lock at 30 minutes today. Oru warns you at 25.');
      case 'mornings':
        final w = window(sh, d)!;
        final hit = limitIn(w, now);
        if (hit != null) {
          return ChallengeToday(DayState.slipped,
              'You reached $morningLimitMinutes minutes at ${_hm(hit.at)}, so $dayName is missed. Tomorrow’s a fresh start.');
        }
        if (now.isBefore(w.$1)) {
          final when = dateOnly(w.$1) == dateOnly(now) ? 'Today' : 'Tomorrow';
          return ChallengeToday(DayState.notYet,
              '$when, stay under $morningLimitMinutes minutes on your phone from 7 to 9 AM.');
        }
        return ChallengeToday(DayState.onTrack,
            '$dayName is on. Under $morningLimitMinutes minutes on your phone until 9 AM. Oru warns you at $morningWarnMinutes.');
    }
    final name = sh?.name ?? 'Your shield';
    final w = window(sh, d);
    if (w == null) {
      if (id == 'lights' && sh != null && sh.scheduled && sh.dayList.contains(d.weekday)) {
        return ChallengeToday(DayState.slipped, '$name has to be on by 11 PM. Change its start time to count tonight.');
      }
      return ChallengeToday(DayState.slipped, '$name doesn’t run on ${_weekdays[d.weekday - 1]}s, so $dayName can’t count.');
    }
    final slip = slipIn(w, now);
    if (slip != null) {
      final why = slip.kind == 'pass' ? 'An app was opened at ${_hm(slip.at)}' : '$name was switched off';
      return ChallengeToday(DayState.slipped, '$why, so $dayName is missed. Tomorrow’s a fresh start.');
    }
    if (now.isBefore(w.$1)) {
      final when = dateOnly(w.$1) == dateOnly(now)
          ? (id == 'lights' ? 'Tonight' : 'Today')
          : (id == 'lights' ? 'Tomorrow night' : 'Tomorrow');
      return ChallengeToday(DayState.notYet, '$when, $name runs ${_hm(w.$1)} to ${_hm(w.$2)}. Keep it on.');
    }
    return ChallengeToday(DayState.onTrack, '$dayName is on. Stay off your apps until ${_hm(w.$2)}.');
  }

  /// The line extensions use when the user slips during the window.
  String? get nudge => switch (id) {
        'lights' => 'Still up? Phone down, your pillow misses you.',
        _ => null,
      };

  /// Reminders for the next few days: (id, when, title, body).
  List<(String, DateTime, String, String)> reminders(Shield? sh, DateTime now, {int ahead = 4}) {
    final out = <(String, DateTime, String, String)>[];
    String key(DateTime d) =>
        '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
    final first = days.length + 1;
    for (var k = first; k <= math.min(10, first + ahead - 1); k++) {
      final d = dayDate(k);
      final head = '$title · Day $k';
      switch (id) {
        case 'lights':
          final w = window(sh, d);
          out.add(('oruv.ch.rem.$id.${key(d)}', DateTime(d.year, d.month, d.day, 22, 45), head,
              '15 minutes to lights out. Time to put the phone to bed.'));
          if (w != null && slipIn(w, now) == null) {
            out.add(('oruv.ch.done.$id.${key(d)}', w.$2, title,
                k == 10 ? 'All 10 nights done. Oru is so proud of you.' : 'You made it through the night. Day $k done.'));
          }
        case 'mornings':
          final w = window(sh, d)!;
          out.add(('oruv.ch.rem.$id.${key(d)}', w.$1, head, 'Phone-free till 9. Under $morningLimitMinutes minutes counts.'));
          if (limitIn(w, now) == null) {
            out.add(('oruv.ch.done.$id.${key(d)}', w.$2, title,
                k == 10 ? 'All 10 mornings won. Challenge complete!' : 'Morning won. Day $k done.'));
          }
        case 'deep':
          if (k == first && deepMinutes(sh, d, now) >= deepGoal) continue;
          out.add(('oruv.ch.rem.$id.${key(d)}', DateTime(d.year, d.month, d.day, 9), head,
              'Find 50 focused minutes before noon.'));
        case 'detox':
          out.add(('oruv.ch.rem.$id.${key(d)}', DateTime(d.year, d.month, d.day, 12), head,
              'You’ve got 30 minutes of social today. Spend them well.'));
      }
    }
    return [for (final r in out) if (r.$2.isAfter(now)) r];
  }
}
