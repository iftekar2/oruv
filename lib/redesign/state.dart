import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/analytics.dart';
import 'challenge_tracking.dart';
import 'data/repo.dart';
import 'mascot.dart';
import 'native/shield_engine.dart';

/// A kind of focus session. These play the role Waterllama gives to drinks:
/// each one has its own colour and fills the mascot with its own layer.
class FocusMode {
  final String id;
  final String label;
  final IconData icon;
  final Color color;
  final int defaultMin;
  final MascotPose pose;

  const FocusMode(this.id, this.label, this.icon, this.color, this.defaultMin,
      [this.pose = MascotPose.idle]);
}

class Modes {
  static const deep = FocusMode('deep', 'Deep work', Icons.laptop_mac_rounded,
      Color(0xFF1273EB), 50, MascotPose.laptop);
  static const read = FocusMode(
      'read', 'Read', Icons.menu_book_rounded, Color(0xFFF59E0B), 30);
  static const study = FocusMode(
      'study', 'Study', Icons.school_rounded, Color(0xFF7C5CFC), 45);
  static const create = FocusMode('create', 'Create', Icons.lightbulb_rounded,
      Color(0xFFF5B800), 25, MascotPose.idea);
  static const family = FocusMode(
      'family', 'Family', Icons.favorite_rounded, Color(0xFFF0628F), 60);
  static const mindful = FocusMode('mindful', 'Mindful',
      Icons.self_improvement_rounded, Color(0xFF14B8A6), 10);
  static const move = FocusMode(
      'move', 'Workout', Icons.directions_run_rounded, Color(0xFF34C759), 30);
  static const coffee = FocusMode('coffee', 'Break', Icons.coffee_rounded,
      Color(0xFF9A6644), 15, MascotPose.coffee);
  static const sleep = FocusMode(
      'sleep', 'Wind down', Icons.bedtime_rounded, Color(0xFF4A55D6), 30);

  static const all = [deep, read, study, create, family, mindful, move, coffee, sleep];
}


/// An app the user can block. On the phone these come from Apple's
/// FamilyActivityPicker as opaque tokens that only native code can draw
/// (see AppTile); the web preview uses the mock tiles in [Apps].
class BlockApp {
  final String id;
  final String name;
  final IconData icon;
  final List<Color> colors;
  final Color fg;
  final String cat;

  /// Base64 ApplicationToken (or ActivityCategoryToken when [isCategory]).
  final String? token;
  final bool isCategory;

  /// The app's real logo, drawn by AppTile when there's no token.
  final String? svg;
  const BlockApp(this.id, this.name, this.icon, this.colors,
      {this.fg = Colors.white, this.cat = 'Social', this.token, this.isCategory = false, this.svg});

  factory BlockApp.fromToken(String token, {bool category = false}) => BlockApp(
        token,
        category ? 'This category' : 'This app',
        category ? Icons.category_rounded : Icons.apps_rounded,
        const [Color(0xFFE8EDF3)],
        fg: const Color(0xFF98A3B3),
        token: token,
        isCategory: category,
      );

  static List<BlockApp> fromSelection(SelectionSummary s) => [
        for (final t in s.apps) BlockApp.fromToken(t),
        for (final t in s.categories) BlockApp.fromToken(t, category: true),
      ];
}

/// Logos for the apps people most often want to block (onboarding shows
/// them before Apple's picker can show the user's own).
class _Logos {
  static const instagram = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
      '<defs><radialGradient id="g" cx="0.28" cy="1.05" r="1.25">'
      '<stop offset="0" stop-color="#FFD776"/><stop offset="0.12" stop-color="#FDC468"/>'
      '<stop offset="0.45" stop-color="#F4493C"/><stop offset="0.75" stop-color="#D12A8D"/>'
      '<stop offset="1" stop-color="#7B3CD1"/></radialGradient></defs>'
      '<rect width="100" height="100" fill="url(#g)"/>'
      '<rect x="22" y="22" width="56" height="56" rx="17" fill="none" stroke="#fff" stroke-width="6.5"/>'
      '<circle cx="50" cy="50" r="13.5" fill="none" stroke="#fff" stroke-width="6.5"/>'
      '<circle cx="66.5" cy="33.5" r="4.2" fill="#fff"/></svg>';
  static const _tt = 'M12.525.02c1.31-.02 2.61-.01 3.91-.02.08 1.53.63 3.09 1.75 4.17 1.12 1.11 2.7 1.62 4.24 1.79v4.03c-1.44-.05-2.89-.35-4.2-.97-.57-.26-1.1-.59-1.62-.93-.01 2.92.01 5.84-.02 8.75-.08 1.4-.54 2.79-1.35 3.94-1.31 1.92-3.58 3.17-5.91 3.21-1.43.08-2.86-.31-4.08-1.03-2.02-1.19-3.44-3.37-3.65-5.71-.02-.5-.03-1-.01-1.49.18-1.9 1.12-3.72 2.58-4.96 1.66-1.44 3.98-2.13 6.15-1.72.02 1.48-.04 2.96-.04 4.44-.99-.32-2.15-.23-3.02.37-.63.41-1.11 1.04-1.36 1.75-.21.51-.15 1.07-.14 1.61.24 1.64 1.82 3.02 3.5 2.87 1.12-.01 2.19-.66 2.77-1.61.19-.33.4-.67.41-1.06.1-1.79.06-3.57.07-5.36.01-4.03-.01-8.05.02-12.07z';
  static const tiktok = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
      '<rect width="100" height="100" fill="#000"/>'
      '<g transform="translate(22 21) scale(2.35)">'
      '<path transform="translate(-0.75 -0.75)" fill="#25F4EE" d="$_tt"/>'
      '<path transform="translate(0.75 0.75)" fill="#FE2C55" d="$_tt"/>'
      '<path fill="#fff" d="$_tt"/></g></svg>';
  static const youtube = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
      '<rect width="100" height="100" fill="#fff"/>'
      '<rect x="15" y="29" width="70" height="48" rx="14" fill="#FF0000"/>'
      '<path d="M43 41 L43 65 L63 53 Z" fill="#fff"/></svg>';
  static const x = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
      '<rect width="100" height="100" fill="#000"/>'
      '<g transform="translate(27 27) scale(1.92)"><path fill="#fff" '
      'd="M18.901 1.153h3.68l-8.04 9.19L24 22.846h-7.406l-5.8-7.584-6.638 7.584H.474l8.6-9.83L0 1.154h7.594l5.243 6.932ZM17.61 20.644h2.039L6.486 3.24H4.298Z"/>'
      '</g></svg>';
}

class Apps {
  static const instagram = BlockApp('ig', 'Instagram', Icons.camera_alt_rounded,
      [Color(0xFFF58529), Color(0xFFDD2A7B), Color(0xFF8134AF)], svg: _Logos.instagram);
  static const tiktok = BlockApp('tt', 'TikTok', Icons.music_note_rounded,
      [Color(0xFF25F4EE), Color(0xFF111111), Color(0xFFFE2C55)], svg: _Logos.tiktok);
  static const youtube = BlockApp('yt', 'YouTube', Icons.play_arrow_rounded,
      [Color(0xFFFF3B30), Color(0xFFE00000)], cat: 'Video', svg: _Logos.youtube);
  static const x = BlockApp('x', 'X', Icons.tag_rounded,
      [Color(0xFF2A2A2A), Color(0xFF000000)], svg: _Logos.x);
  static const snapchat = BlockApp('sc', 'Snapchat', Icons.chat_bubble_rounded,
      [Color(0xFFFFFC00), Color(0xFFFFE600)], fg: Color(0xFF111111));
  static const reddit = BlockApp('rd', 'Reddit', Icons.forum_rounded,
      [Color(0xFFFF6A33), Color(0xFFFF4500)]);
  static const facebook = BlockApp('fb', 'Facebook', Icons.thumb_up_rounded,
      [Color(0xFF3B8BFF), Color(0xFF1877F2)]);
  static const netflix = BlockApp('nf', 'Netflix', Icons.movie_rounded,
      [Color(0xFFE50914), Color(0xFF8B0000)], cat: 'Video');
  static const twitch = BlockApp('tw', 'Twitch', Icons.videogame_asset_rounded,
      [Color(0xFFA970FF), Color(0xFF6441A5)], cat: 'Video');
  static const pinterest = BlockApp('pn', 'Pinterest', Icons.push_pin_rounded,
      [Color(0xFFF0303E), Color(0xFFBD081C)]);
  static const discord = BlockApp('dc', 'Discord', Icons.headset_mic_rounded,
      [Color(0xFF7983F5), Color(0xFF5865F2)]);
  static const amazon = BlockApp('am', 'Amazon', Icons.shopping_cart_rounded,
      [Color(0xFF2B3A4A), Color(0xFF131A22)], cat: 'Shopping');
  static const temu = BlockApp('te', 'Temu', Icons.shopping_bag_rounded,
      [Color(0xFFFF8A2B), Color(0xFFFF6200)], cat: 'Shopping');
  static const candy = BlockApp('cc', 'Candy Pop', Icons.cake_rounded,
      [Color(0xFFFF7AC6), Color(0xFFD63A9A)], cat: 'Games');
  static const clash = BlockApp('cl', 'Clash Arena', Icons.shield_moon_rounded,
      [Color(0xFF4FA3FF), Color(0xFF2456C9)], cat: 'Games');

  static const all = [
    instagram, tiktok, youtube, x, snapchat, reddit, facebook, netflix,
    twitch, pinterest, discord, amazon, temu, candy, clash,
  ];

  static const cats = ['Social', 'Video', 'Shopping', 'Games'];

  /// Keeps the canonical order so lists don't shuffle as they're edited.
  static List<BlockApp> sorted(Iterable<String> ids) {
    final set = ids.toSet();
    return [for (final a in all) if (set.contains(a.id)) a];
  }
}

/// A shield: a named set of apps to block, with its own colour on the
/// mascot. Scheduled shields run at set times; the Quick shield is the one
/// started by hand from home.
class Shield {
  final String id;
  String name;
  Color color;
  final MascotPose pose;
  final MascotFace face;
  List<BlockApp> apps;

  /// Blocked websites (they have no icon to show).
  int domains = 0;

  /// Schedule in minutes from midnight; end < start runs overnight.
  int? startMinute;
  int? endMinute;

  /// ISO weekdays, 1 = Monday ... 7 = Sunday.
  List<int> dayList;
  bool enabled;
  bool strict;
  int sortOrder;

  Shield({
    required this.id,
    required this.name,
    required this.color,
    required this.apps,
    this.pose = MascotPose.idle,
    this.face = MascotFace.happy,
    String? time,
    String? days,
    int? startMinute,
    int? endMinute,
    List<int>? dayList,
    this.enabled = true,
    this.strict = true,
    this.sortOrder = 0,
  })  : startMinute = startMinute ?? parseRange(time)?.$1,
        endMinute = endMinute ?? parseRange(time)?.$2,
        dayList = dayList ?? parseDays(days);

  bool get scheduled => startMinute != null && endMinute != null;
  bool get overnight => scheduled && endMinute! <= startMinute!;
  String? get time => scheduled ? fmtRange(startMinute!, endMinute!) : null;
  String? get days => scheduled ? fmtDays(dayList, night: overnight) : null;
  int get blockedCount => apps.length + domains;

  /// Whether the schedule covers [t]. Overnight windows belong to the day
  /// they started on. Mirrors OruvCore.ShieldSpec.scheduleCovers in Swift.
  bool covers(DateTime t) {
    if (!enabled || !scheduled) return false;
    final s = startMinute!, e = endMinute!;
    final now = t.hour * 60 + t.minute;
    final today = t.weekday;
    final yesterday = today == 1 ? 7 : today - 1;
    if (s < e) return dayList.contains(today) && now >= s && now < e;
    if (now >= s) return dayList.contains(today);
    if (now < e) return dayList.contains(yesterday);
    return false;
  }

  /// When the current scheduled window ends, if one is running at [t].
  DateTime? windowEnd(DateTime t) {
    final start = windowStart(t);
    if (start == null) return null;
    final len = (endMinute! - startMinute! + 1440) % 1440;
    return start.add(Duration(minutes: len == 0 ? 1440 : len));
  }

  /// When the current scheduled window started, if one is running at [t].
  DateTime? windowStart(DateTime t) {
    if (!covers(t)) return null;
    final s = startMinute!;
    var d = DateTime(t.year, t.month, t.day, s ~/ 60, s % 60);
    if (d.isAfter(t)) d = d.subtract(const Duration(days: 1));
    return d;
  }

  ShieldSpecDto toSpec() => ShieldSpecDto(
        id: id,
        name: name,
        color: color.toARGB32(),
        kind: id == OruvState.i.quick.id ? 'quick' : 'scheduled',
        strict: strict,
        enabled: enabled,
        startMinute: startMinute,
        endMinute: endMinute,
        days: dayList,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'kind': id == OruvState.i.quick.id ? 'quick' : 'scheduled',
        'name': name,
        'color': color.toARGB32(),
        'pose': pose.name,
        'face': face.name,
        'start_minute': startMinute,
        'end_minute': endMinute,
        'days': dayList,
        'enabled': enabled,
        'strict': strict,
        'app_count': apps.where((a) => !a.isCategory).length,
        'category_count': apps.where((a) => a.isCategory).length,
        'web_domain_count': domains,
        'sort_order': sortOrder,
      };

  static Shield fromRow(Map<String, dynamic> r) {
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);
    return Shield(
      id: r['id'] as String,
      name: r['name'] as String,
      color: Color((r['color'] as num).toInt()),
      apps: const [],
      pose: pick(MascotPose.values, r['pose'], MascotPose.idle),
      face: pick(MascotFace.values, r['face'], MascotFace.happy),
      startMinute: (r['start_minute'] as num?)?.toInt(),
      endMinute: (r['end_minute'] as num?)?.toInt(),
      dayList: [for (final d in (r['days'] as List? ?? const [])) (d as num).toInt()],
      enabled: r['enabled'] as bool? ?? true,
      strict: r['strict'] as bool? ?? true,
      sortOrder: (r['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

// ---------------------------------------------------------------- time text

/// "7:00 – 9:00 AM" or "9:00 AM – 12:00 PM" into minutes from midnight.
(int, int)? parseRange(String? s) {
  if (s == null) return null;
  final parts = s.split('–').map((p) => p.trim()).toList();
  if (parts.length != 2) return null;
  final endMer = parts[1].toUpperCase().contains('PM') ? 'PM' : 'AM';
  final startHasMer = RegExp(r'AM|PM', caseSensitive: false).hasMatch(parts[0]);
  int? mins(String p, String mer) {
    final m = RegExp(r'(\d{1,2}):(\d{2})\s*(AM|PM)?', caseSensitive: false).firstMatch(p);
    if (m == null) return null;
    var h = int.parse(m.group(1)!) % 12;
    if ((m.group(3) ?? mer).toUpperCase() == 'PM') h += 12;
    return h * 60 + int.parse(m.group(2)!);
  }

  final e = mins(parts[1], endMer);
  var s0 = mins(parts[0], startHasMer ? 'AM' : endMer);
  if (s0 == null || e == null) return null;
  // "7:00 – 9:00 AM" shares the meridiem; "11:00 – 1:00 PM" would not, so
  // if borrowing it puts the start after the end on the same day, use AM.
  if (!startHasMer && endMer == 'PM' && s0 > e) s0 -= 12 * 60;
  return (s0, e);
}

List<int> parseDays(String? s) => switch (s) {
      'Weekdays' || 'Mon – Fri' => const [1, 2, 3, 4, 5],
      'Weekends' => const [6, 7],
      _ => const [1, 2, 3, 4, 5, 6, 7],
    };

String fmtClockMin(int m, {bool mer = true}) {
  final h24 = (m ~/ 60) % 24;
  final h = h24 % 12 == 0 ? 12 : h24 % 12;
  final t = '$h:${(m % 60).toString().padLeft(2, '0')}';
  return mer ? '$t ${h24 < 12 ? 'AM' : 'PM'}' : t;
}

String fmtRange(int s, int e) {
  final same = (s ~/ 720) == (e ~/ 720) && e > s;
  return same ? '${fmtClockMin(s, mer: false)} – ${fmtClockMin(e)}' : '${fmtClockMin(s)} – ${fmtClockMin(e)}';
}

String fmtDays(List<int> d, {bool night = false}) {
  final set = d.toSet();
  if (set.length == 7) return night ? 'Every night' : 'Every day';
  if (set.length == 5 && set.containsAll(const [1, 2, 3, 4, 5])) return 'Mon – Fri';
  if (set.length == 2 && set.containsAll(const [6, 7])) return 'Weekends';
  const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return (d.toList()..sort()).map((x) => names[x - 1]).join(', ');
}

/// Shield colours, picked to stay easy to tell apart side by side on the
/// mascot. A new shield always takes one no other shield is using.
/// The 10-day challenges own these colours; shields never use them (or
/// anything close), so the two sections on home never look alike.
const challengeColors = [
  Color(0xFFF97316), // orange
  Color(0xFF8B5CF6), // violet
  Color(0xFF10B981), // green
  Color(0xFF4338CA), // indigo
];

/// A ready-made schedule. Onboarding offers these, challenges use them,
/// and none of them overlap each other.
class ShieldTemplate {
  final String key;

  /// How onboarding asks about it, and the shield it becomes.
  final String focus, tagline, name;
  final IconData icon;
  final Color color;
  final int start, end;
  final List<int> days;
  final MascotPose pose;
  final MascotFace face;
  final List<BlockApp> apps;

  const ShieldTemplate({
    required this.key,
    required this.focus,
    required this.tagline,
    required this.name,
    required this.icon,
    required this.color,
    required this.start,
    required this.end,
    required this.days,
    required this.apps,
    this.pose = MascotPose.idle,
    this.face = MascotFace.happy,
  });

  static const all = [
    ShieldTemplate(
      key: 'deep',
      focus: 'Deep work & career',
      tagline: 'Get real work done',
      name: 'Workday',
      icon: Icons.laptop_mac_rounded,
      color: Color(0xFF0EA5E9),
      start: 9 * 60,
      end: 17 * 60,
      days: [1, 2, 3, 4, 5],
      pose: MascotPose.laptop,
      apps: [Apps.instagram, Apps.tiktok, Apps.youtube, Apps.x, Apps.reddit],
    ),
    ShieldTemplate(
      key: 'study',
      focus: 'Studying',
      tagline: 'Stay with the material',
      name: 'Study time',
      icon: Icons.school_rounded,
      color: Color(0xFFC026D3),
      start: 20 * 60,
      end: 22 * 60,
      days: [1, 2, 3, 4, 5],
      pose: MascotPose.idea,
      apps: [Apps.instagram, Apps.tiktok, Apps.youtube, Apps.snapchat],
    ),
    ShieldTemplate(
      key: 'morning',
      focus: 'Mornings',
      tagline: 'Start the day calm',
      name: 'Morning breather',
      icon: Icons.wb_sunny_rounded,
      color: Color(0xFFEC4899),
      start: 7 * 60,
      end: 9 * 60,
      days: [1, 2, 3, 4, 5, 6, 7],
      pose: MascotPose.coffee,
      apps: [Apps.instagram, Apps.tiktok, Apps.x],
    ),
    ShieldTemplate(
      key: 'wind',
      focus: 'Sleep',
      tagline: 'No scrolling in bed',
      name: 'Wind down',
      icon: Icons.bedtime_rounded,
      color: Color(0xFFCA8A04),
      start: 22 * 60,
      end: 7 * 60,
      days: [1, 2, 3, 4, 5, 6, 7],
      face: MascotFace.sleepy,
      apps: [Apps.instagram, Apps.tiktok, Apps.youtube, Apps.netflix, Apps.reddit, Apps.twitch],
    ),
    ShieldTemplate(
      key: 'family',
      focus: 'Family & friends',
      tagline: 'Be there for real',
      name: 'Family time',
      icon: Icons.favorite_rounded,
      color: Color(0xFF65A30D),
      start: 18 * 60,
      end: 20 * 60,
      days: [1, 2, 3, 4, 5, 6, 7],
      pose: MascotPose.cheer,
      apps: [Apps.instagram, Apps.tiktok, Apps.youtube],
    ),
  ];

  static ShieldTemplate? byKey(String key) => all.where((t) => t.key == key).firstOrNull;

  Shield toShield({bool enabled = true}) => Shield(
        id: key,
        name: name,
        color: color,
        apps: apps,
        pose: pose,
        face: face,
        startMinute: start,
        endMinute: end,
        dayList: days,
        enabled: enabled,
      );
}

/// A shield being set up in onboarding: a template with the user's times,
/// days and apps.
class StarterPlan {
  StarterPlan(this.template)
      : start = template.start,
        end = template.end,
        days = {...template.days},
        apps = template.apps;
  final ShieldTemplate template;
  int start, end;
  Set<int> days;
  List<BlockApp> apps;

  /// Whether the user picked their own apps (on the phone, the template's
  /// stand-in logos can't be blocked).
  bool picked = false;

  List<int> get dayList => days.toList()..sort();
}

/// The week as minutes from Monday 00:00, split into the spans a schedule
/// covers. Overnight windows belong to the day they start on, and Sunday
/// night wraps into Monday morning.
List<(int, int)> weekSpans(int start, int end, List<int> days) {
  const week = 7 * 1440;
  var len = (end - start + 1440) % 1440;
  if (len == 0) len = 1440;
  final out = <(int, int)>[];
  for (final d in days) {
    final a = (d - 1) * 1440 + start;
    final b = a + len;
    if (b <= week) {
      out.add((a, b));
    } else {
      out
        ..add((a, week))
        ..add((0, b - week));
    }
  }
  return out;
}

/// Whether two schedules share any minute of the week. Back-to-back
/// windows (one ends at 9:00, the next starts at 9:00) don't overlap.
bool schedulesOverlap(int s1, int e1, List<int> d1, int s2, int e2, List<int> d2) {
  final a = weekSpans(s1, e1, d1), b = weekSpans(s2, e2, d2);
  for (final x in a) {
    for (final y in b) {
      if (x.$1 < y.$2 && y.$1 < x.$2) return true;
    }
  }
  return false;
}

/// Shield colours, picked to stay clear of [challengeColors]. Ordered so
/// shields made one after another look clearly different.
const shieldPalette = [
  Color(0xFF1273EB), // blue (the Quick shield)
  Color(0xFFEC4899), // pink
  Color(0xFF0EA5E9), // sky
  Color(0xFFCA8A04), // gold
  Color(0xFFE11D48), // rose
  Color(0xFF0891B2), // cyan
  Color(0xFFC026D3), // fuchsia
  Color(0xFF65A30D), // lime
  Color(0xFFA16207), // brown
  Color(0xFF475569), // slate
];

/// True when [c] is near a challenge colour (hue within 22°, or both greys).
bool clashesWithChallenges(Color c) {
  final h = HSVColor.fromColor(c);
  for (final x in challengeColors) {
    final hx = HSVColor.fromColor(x);
    final d = (h.hue - hx.hue).abs();
    if (math.min(d, 360 - d) < 22 && h.saturation > 0.3) return true;
  }
  return false;
}


class ShieldSession {
  final String id;
  final Shield shield;
  final List<BlockApp> apps;
  final int minutes;
  final bool strict;
  final DateTime start;
  final int breaks;
  final int breakMinutes;
  ShieldSession({
    String? id,
    required this.shield,
    required this.apps,
    required this.minutes,
    required this.strict,
    required this.start,
    this.breaks = 0,
    this.breakMinutes = 0,
  }) : id = id ?? newUuid();
  DateTime get end => start.add(Duration(minutes: minutes));
  ShieldSession copyWith({List<BlockApp>? apps, DateTime? start, int? breaks, int? breakMinutes}) => ShieldSession(
        id: id,
        shield: shield,
        apps: apps ?? this.apps,
        minutes: minutes,
        strict: strict,
        start: start ?? this.start,
        breaks: breaks ?? this.breaks,
        breakMinutes: breakMinutes ?? this.breakMinutes,
      );
}

/// What happened when a shield session ended, for the home screen to react.
class SessionResult {
  final ShieldSession session;
  final bool completed;
  final int minutes;
  const SessionResult(this.session, this.completed, this.minutes);
}

/// Time a shield protected today.
class BlockLog {
  final Shield shield;
  final int minutes;
  final String? when;
  const BlockLog(this.shield, this.minutes, [this.when]);
}

/// One shield's share of today's protected time, as drawn on the mascot.
class ShieldTotal {
  final Shield shield;
  final double minutes;
  final bool live;
  final List<String> when;
  const ShieldTotal(this.shield, this.minutes, this.live, this.when);
}

class Challenge {
  final String id;
  final String title;
  final String tagline;
  final Color color;
  final MascotPose pose;
  final MascotFace face;
  final String rule;
  final String why;
  final List<(IconData, String)> steps;

  /// The shield this challenge switches on, if any.
  final String? shieldId;

  /// Day results so far: true = done, false = missed.
  final List<bool> days = [];
  bool started = false;

  /// Day 1's date (local midnight), and the moment the user joined.
  DateTime? startedOn;
  DateTime? startedAt;

  /// What happened while it ran; see challenge_tracking.dart.
  final List<ChallengeMark> marks = [];

  /// The challenge_runs row while started.
  String? runId;

  Challenge({
    required this.id,
    required this.title,
    required this.tagline,
    required this.color,
    required this.pose,
    required this.face,
    required this.rule,
    required this.why,
    required this.steps,
    this.shieldId,
  });

  int get done => days.where((d) => d).length;
  int get dayNumber => days.length + 1;
  bool get finished => days.length >= 10;
}

/// App state. In the web preview it is in-memory mock data. On the phone
/// ([live]) it is loaded from Supabase and the native shield engine, and
/// every change is written back.
class OruvState extends ChangeNotifier {
  static final OruvState i = OruvState();

  /// True on the phone: real blocking, real data.
  bool live = false;
  bool loading = false;
  final _engine = ShieldEngine.i;
  final _repo = OruvRepo.i;
  StreamSubscription<void>? _resumeSub;

  /// Scheduled shields running right now, with when their window started.
  final Map<String, DateTime> scheduledRunning = {};

  int goal = 150;
  int streak = 1;
  int? age;
  String? screenTime;
  String? mainFocus;
  String? bedtime;
  bool screenTimeAllowed = false;

  // ---- Settings
  String name = '';
  bool defaultStrict = true;
  int breakMinutes = 5;
  bool allowOneMinute = true;
  bool notifyBeforeStart = true;
  bool notifyOnEnd = true;
  bool dailySummary = false;
  bool haptics = true;

  /// Kept on the phone only.
  bool challengeReminders = true;

  /// Doomscroll alerts: notifications at 30 minutes, then every 15, of
  /// unbroken use of the picked apps. Kept on the phone only.
  bool doomscrollAlerts = true;

  /// How many apps and categories the alerts watch.
  int doomscrollApps = 0;

  /// How many apps and categories each app-counting challenge (Mornings,
  /// the detox) counts. Kept on the phone only, so a challenge restored from
  /// the server can come back without them.
  final Map<String, int> challengeApps = {};

  /// The native selection a challenge counts, if it counts apps.
  static String? appsSelectionFor(Challenge c) => c.countsApps ? 'challenge_${c.id}' : null;

  /// [c] is running but has no apps, so nothing is being counted.
  bool needsApps(Challenge c) => live && c.countsApps && c.started && !c.finished && (challengeApps[c.id] ?? 0) == 0;

  void setSetting(VoidCallback change) {
    final allowBefore = allowOneMinute;
    final remindBefore = challengeReminders;
    change();
    notifyListeners();
    if (!live) return;
    if (remindBefore != challengeReminders) {
      _prefs.then((p) => p.setBool(_remindersKey, challengeReminders));
      _syncChallengesNative();
      return;
    }
    _repo.bg('settings', () => _repo.updateProfile(_settingsRow()));
    if (allowBefore != allowOneMinute) _pushShields();
  }

  Map<String, Object?> _settingsRow() => {
        'full_name': name,
        'daily_goal_minutes': goal,
        'default_strict': defaultStrict,
        'break_minutes': breakMinutes,
        'allow_one_minute': allowOneMinute,
        'notify_before_start': notifyBeforeStart,
        'notify_on_end': notifyOnEnd,
        'daily_summary': dailySummary,
        'haptics': haptics,
        'screen_time_authorized': screenTimeAllowed,
      };

  /// Onboarding answers, saved once the account exists.
  Map<String, Object?> onboardingRow() => {
        'age': age,
        'screen_time_range': screenTime,
        'main_focus': mainFocus,
        'late_night_scrolling': bedtime,
        'daily_goal_minutes': goal,
        'screen_time_authorized': screenTimeAllowed,
        'onboarding_completed_at': DateTime.now().toUtc().toIso8601String(),
      };

  // ---- Blocking
  late Shield quick = _quickShield();
  late List<Shield> shields = _defaultShields();
  List<Shield> get allShields => [quick, ...shields];
  final List<BlockLog> blockLogs = [];
  ShieldSession? session;
  DateTime? breakUntil;
  final Map<String, int> urgesByApp = {};
  int screenTimeMin = 0;
  int usualScreenTimeMin = 0;
  List<int> screenWeek = const [];
  final results = ValueNotifier<SessionResult?>(null);
  late List<Challenge> challenges = _defaultChallenges();

  /// Apps the Quick shield blocks.
  List<BlockApp> get blocklist => quick.apps;
  set blocklist(List<BlockApp> v) => quick.apps = v;

  int get urgesBlocked => urgesByApp.values.fold(0, (a, b) => a + b);

  /// The preview can fast-forward time to show a session progressing.
  Duration clockOffset = Duration.zero;
  DateTime now() => DateTime.now().add(clockOffset);
  Timer? _tick;

  bool get shieldOn => session != null;
  bool get onBreak => breakUntil != null && now().isBefore(breakUntil!);

  int get elapsedSec {
    final s = session;
    if (s == null) return 0;
    return now().difference(s.start).inSeconds.clamp(0, s.minutes * 60);
  }

  int get remainingSec => session == null ? 0 : session!.minutes * 60 - elapsedSec;
  int get breakRemainingSec =>
      onBreak ? breakUntil!.difference(now()).inSeconds.clamp(0, 3600) : 0;

  /// Today's protected time per shield, in the order it was earned. The live
  /// session counts towards its shield.
  List<ShieldTotal> get totals {
    final order = <String>[];
    final mins = <String, double>{};
    final when = <String, List<String>>{};
    final byId = <String, Shield>{};
    void addTo(Shield sh, double m, String? w) {
      if (!mins.containsKey(sh.id)) order.add(sh.id);
      mins[sh.id] = (mins[sh.id] ?? 0) + m;
      byId[sh.id] = sh;
      if (w != null) (when[sh.id] ??= []).add(w);
    }

    for (final l in blockLogs) {
      addTo(l.shield, l.minutes.toDouble(), l.when);
    }
    final live = session;
    if (live != null) addTo(live.shield, elapsedSec / 60, null);
    final running = <String>{if (live != null) live.shield.id};
    for (final e in scheduledRunning.entries) {
      final sh = _shieldOrNull(e.key);
      if (sh == null || e.key == live?.shield.id) continue;
      addTo(sh, _scheduledMinutes(e.value), null);
      running.add(sh.id);
    }
    return [
      for (final id in order)
        ShieldTotal(byId[id]!, mins[id]!, running.contains(id), when[id] ?? const []),
    ];
  }

  /// Minutes a running scheduled window has protected, counting from
  /// today's midnight at most.
  double _scheduledMinutes(DateTime start) {
    final n = now();
    final from = start.isBefore(DateTime(n.year, n.month, n.day)) ? DateTime(n.year, n.month, n.day) : start;
    return n.difference(from).inSeconds.clamp(0, 86400) / 60;
  }

  /// Minutes protected today, including whatever is running.
  double get protectedExact => totals.fold<double>(0, (a, t) => a + t.minutes);
  int get focused => protectedExact.floor();
  double get progress => goal == 0 ? 0 : protectedExact / goal;

  /// Each shield's slice of Oru's body (and of the Protected today bar),
  /// in the same order as [totals]. They add up to how full Oru is (at most
  /// 1). Past the goal the slices are shared out by time instead of piling
  /// up, so a long session never pushes the others out, and any shield with
  /// time keeps a slice big enough to see.
  List<double> get shares => fillShares([for (final t in totals) t.minutes], goal.toDouble());

  List<FillLayer> get layers {
    final sh = shares;
    return [for (var i = 0; i < sh.length; i++) FillLayer(totals[i].shield.color, sh[i])];
  }

  /// A colour no shield uses yet.
  Color nextShieldColor({Color? after}) {
    final used = {for (final s in allShields) s.color.toARGB32()};
    final free = [for (final c in shieldPalette) if (!used.contains(c.toARGB32())) c];
    if (free.isEmpty) {
      // Out of presets: spin the hue by the golden angle for a fresh one,
      // skipping hues the challenges own.
      for (var k = allShields.length; ; k++) {
        final c = HSVColor.fromAHSV(1, (k * 137.508) % 360, 0.7, 0.85).toColor();
        if (!clashesWithChallenges(c)) return c;
      }
    }
    if (after == null) return free.first;
    final i = free.indexWhere((c) => c.toARGB32() == after.toARGB32());
    return free[(i + 1) % free.length];
  }

  /// Colours a new shield may take (the ones nobody uses).
  List<Color> get freeColors {
    final used = {for (final s in allShields) s.color.toARGB32()};
    return [for (final c in shieldPalette) if (!used.contains(c.toARGB32())) c];
  }

  Shield addShield({
    required String name,
    required Color color,
    required List<BlockApp> apps,
    String? time,
    String? days,
    int? startMinute,
    int? endMinute,
    List<int>? dayList,
    bool? strict,
    MascotPose pose = MascotPose.idle,
  }) {
    final sh = Shield(
      id: live ? newUuid() : 'sh${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      color: color,
      apps: apps,
      time: time,
      days: days,
      startMinute: startMinute,
      endMinute: endMinute,
      dayList: dayList,
      pose: pose,
      strict: strict ?? defaultStrict,
      sortOrder: shields.length + 1,
    );
    shields.add(sh);
    _trackWindows();
    notifyListeners();
    _trackCreated(sh, 'custom', apps: apps.length);
    if (live) {
      // The create sheet picked apps into the draft selection.
      _repo.bg('add shield', () async {
        final sel = await _engine.copySelection(draftShieldId, sh.id);
        sh.apps = BlockApp.fromSelection(sel);
        sh.domains = sel.domains;
        notifyListeners();
        await _pushShields();
        await _repo.upsertShield(sh.toRow());
      });
    }
    return sh;
  }

  /// [template] is a [ShieldTemplate] key. A shield's own name is private.
  /// Shields made by [shieldById] aren't counted: opening a challenge's page
  /// is enough to make one. 'challenge_started' covers those.
  void _trackCreated(Shield sh, String source, {required int apps, String? template}) {
    Analytics.track('shield_created', {
      'source': source,
      if (template != null) 'template': template,
      'app_count': apps,
      'strict': sh.strict,
      'days_per_week': sh.dayList.length,
      if (sh.scheduled) 'start_hour': sh.startMinute! ~/ 60,
      if (sh.scheduled) 'scheduled_minutes': (sh.endMinute! - sh.startMinute!) % 1440,
    });
  }

  /// Where the create-shield sheet keeps its picks until the shield exists.
  static const draftShieldId = 'draft';

  Future<void> deleteShield(Shield sh) async {
    if (sh.id == quick.id || session?.shield.id == sh.id) return;
    shields.remove(sh);
    _noteChallengeShields();
    notifyListeners();
    if (!live) return;
    await _engine.deleteShield(sh.id);
    _repo.bg('delete shield', () => _repo.deleteShield(sh.id));
  }

  /// Sends every shield's rules to the native engine.
  Future<void> _pushShields() async {
    if (!live) return;
    final sels = await _engine.setShields([for (final s in allShields) s.toSpec()], allowOneMinute: allowOneMinute);
    for (final sh in allShields) {
      final sel = sels[sh.id];
      if (sel == null) continue;
      sh.apps = BlockApp.fromSelection(sel);
      sh.domains = sel.domains;
    }
    notifyListeners();
  }

  void startShield({
    required Shield shield,
    required List<BlockApp> apps,
    required int minutes,
    required bool strict,
    DateTime? start,
    String source = 'manual',
  }) {
    shield.apps = apps;
    final sess = ShieldSession(shield: shield, apps: apps, minutes: minutes, strict: strict, start: start ?? now());
    session = sess;
    breakUntil = null;
    _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    notifyListeners();
    Analytics.track('shield_started', {
      'source': source,
      'minutes': minutes,
      'strict': strict,
      'app_count': shield.blockedCount,
    });
    if (!live) return;
    _repo.bg('start session', () async {
      await _engine.startSession(
          sessionId: sess.id, shieldId: shield.id, minutes: minutes, strict: strict, start: sess.start);
      await _repo.insertSession({
        'id': sess.id,
        'shield_id': shield.id,
        'source': 'manual',
        'strict': strict,
        'planned_minutes': minutes,
        'started_at': sess.start.toUtc().toIso8601String(),
        'status': 'running',
      });
    });
  }

  void _onTick() {
    if (session != null && remainingSec <= 0) {
      _finish(true);
      return;
    }
    if (breakUntil != null && !onBreak) breakUntil = null;
    notifyListeners();
  }

  String _hm(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  void _finish(bool completed, {bool announce = true}) {
    final s = session;
    if (s == null) return;
    final mins = (elapsedSec / 60).round();
    final end = s.start.add(Duration(seconds: elapsedSec));
    if (mins > 0) blockLogs.add(BlockLog(s.shield, mins, '${_hm(s.start)} – ${_hm(end)}'));
    session = null;
    breakUntil = null;
    if (mins > 0) _markChallenges({'deep'}, ChallengeMark('focus', s.start, end));
    if (announce) results.value = SessionResult(s, completed, mins);
    notifyListeners();
    Analytics.track('shield_ended', {
      'source': 'manual',
      'outcome': completed ? 'completed' : 'ended_early',
      'planned_minutes': s.minutes,
      'protected_minutes': mins,
      'strict': s.strict,
      'breaks': s.breaks,
    });
    if (!live) return;
    _repo.bg('finish session', () async {
      await _engine.endSession();
      await _repo.updateSession(s.id, {
        'status': completed ? 'completed' : 'ended_early',
        'ended_at': end.toUtc().toIso8601String(),
        'protected_minutes': mins,
        'break_count': s.breaks,
        'break_minutes': s.breakMinutes,
      });
      await refreshStreak();
    });
  }

  void endEarly() => _finish(false);

  void takeBreak(int minutes) {
    final s = session;
    if (s == null || s.strict) return;
    breakUntil = now().add(Duration(minutes: minutes));
    session = s.copyWith(breaks: s.breaks + 1, breakMinutes: s.breakMinutes + minutes);
    notifyListeners();
    Analytics.track('break_taken', {
      'break_minutes': minutes,
      'break_number': s.breaks + 1,
      'minutes_in': elapsedSec ~/ 60,
    });
    if (live) _repo.bg('break', () => _engine.startBreak(minutes));
  }

  void endBreak() {
    breakUntil = null;
    notifyListeners();
    if (live) _repo.bg('end break', () => _engine.endBreak());
  }

  /// Someone tried to open a blocked app.
  void urge([BlockApp? app]) {
    final id = (app ?? Apps.instagram).id;
    urgesByApp[id] = (urgesByApp[id] ?? 0) + 1;
    notifyListeners();
  }

  /// The app tried most today.
  BlockApp? get topUrgeApp {
    final known = urgesByApp.entries.where((e) => e.key != 'unknown');
    if (known.isEmpty) return null;
    final top = known.reduce((a, b) => b.value > a.value ? b : a);
    for (final a in Apps.all) {
      if (a.id == top.key) return a;
    }
    return BlockApp.fromToken(top.key);
  }

  /// Key into [urgesByApp] for [topUrgeApp].
  String? get topUrgeKey => topUrgeApp?.id;

  void fastForward(Duration d) {
    clockOffset += d;
    judgeChallenges();
    _onTick();
  }

  /// Change which apps the running shield blocks (or the Quick shield's apps
  /// when nothing is running).
  void setBlockedApps(List<BlockApp> apps) {
    final sess = session;
    final sh = sess?.shield ?? quick;
    if (sess != null) session = sess.copyWith(apps: apps);
    setShieldApps(sh, apps);
  }

  void setShieldApps(Shield sh, List<BlockApp> apps) {
    sh.apps = apps;
    _trackWindows();
    _noteChallengeShields();
    notifyListeners();
    _saveShield(sh);
  }

  void toggleShield(Shield sh) {
    sh.enabled = !sh.enabled;
    _trackWindows();
    _noteChallengeShields();
    notifyListeners();
    _saveShield(sh);
  }

  /// Saves edits from the shield editor.
  void updateShield(
    Shield sh, {
    required String name,
    required Color color,
    required int startMinute,
    required int endMinute,
    required List<int> dayList,
    required bool strict,
    List<BlockApp>? apps,
  }) {
    sh
      ..name = name
      ..color = color
      ..startMinute = startMinute
      ..endMinute = endMinute
      ..dayList = dayList
      ..strict = strict;
    if (apps != null) sh.apps = apps;
    _trackWindows();
    _noteChallengeShields();
    notifyListeners();
    if (!live) {
      _syncChallengesNative();
      return;
    }
    _repo.bg('update shield', () async {
      // The editor picked into the draft selection.
      if (apps != null) {
        final sel = await _engine.copySelection(draftShieldId, sh.id);
        sh.apps = BlockApp.fromSelection(sel);
        sh.domains = sel.domains;
      }
      await _pushShields();
      await _repo.upsertShield(sh.toRow());
      await _syncChallengesNative();
    });
  }

  /// Scheduled shields running right now: switched on, blocking something,
  /// and inside their window.
  List<Shield> get activeScheduled {
    final n = now();
    return [for (final sh in shields) if (sh.blockedCount > 0 && sh.covers(n)) sh];
  }

  /// What Oru is guarding: the running session first, else a scheduled window.
  Shield? get guardShield => session?.shield ?? activeScheduled.firstOrNull;
  bool get guarding => guardShield != null;

  /// When the guard ends: the session's end, or the window's.
  DateTime? get guardEnds => session?.end ?? guardShield?.windowEnd(now());

  String _windowsKey = '';

  /// Keeps [scheduledRunning] in step with the schedules, so a window that
  /// starts, ends, or is switched on mid-way shows up without a restart.
  /// Returns whether anything changed.
  bool _trackWindows() {
    final n = now();
    // Only shields that block something earn protected time.
    final active = {for (final sh in activeScheduled) if (sh.blockedCount > 0) sh.id};
    final shown = {for (final sh in activeScheduled) sh.id};
    scheduledRunning.removeWhere((id, _) => !active.contains(id));
    for (final id in active) {
      scheduledRunning.putIfAbsent(id, () => n);
    }
    final key = '${(active.toList()..sort()).join(',')}|${(shown.toList()..sort()).join(',')}';
    final changed = key != _windowsKey;
    _windowsKey = key;
    return changed;
  }

  /// Home calls this every few seconds.
  void checkWindows() {
    final judged = judgeChallenges();
    if (_trackWindows() || judged) notifyListeners();
  }

  /// Apps picked during onboarding, before there's an account.
  static const onboardingShieldId = 'onboarding';
  List<BlockApp> onboardingApps = [];

  /// The first shield locked in onboarding. There's no account yet at that
  /// point, so it starts for real once there is, counted from the moment the
  /// user tapped Lock.
  int? pendingFirstMinutes;
  DateTime? pendingFirstAt;

  void lockFirstShield(int minutes) {
    pendingFirstMinutes = minutes;
    pendingFirstAt = now();
  }

  /// Starts the onboarding shield on the Quick shield, if it hasn't run out.
  void startPendingFirstShield() {
    final m = pendingFirstMinutes, at = pendingFirstAt;
    pendingFirstMinutes = null;
    pendingFirstAt = null;
    if (m == null || at == null || session != null) return;
    if (!live && onboardingApps.isNotEmpty) quick.apps = onboardingApps;
    if (quick.blockedCount == 0) return;
    if (!now().isBefore(at.add(Duration(minutes: m)))) return;
    startShield(shield: quick, apps: quick.apps, minutes: m, strict: false, start: at, source: 'onboarding');
  }

  /// Shields planned in onboarding, before there's an account. Each one's
  /// apps are picked into the native selection `onboarding_<key>`.
  List<StarterPlan> starterPlans = [];

  /// Native selection id for a planned shield's apps.
  static String planSelectionId(String key) => 'onboarding_$key';

  /// The first shield that overlaps the given schedule, if any. Every
  /// scheduled shield counts, on or off, so switching one on never clashes.
  /// [except] is the shield being edited; [ignoreNames] skips shields that
  /// are about to be replaced.
  Shield? overlapping({
    required int start,
    required int end,
    required List<int> days,
    Shield? except,
    Set<String> ignoreNames = const {},
  }) {
    for (final sh in shields) {
      if (identical(sh, except) || !sh.scheduled || ignoreNames.contains(sh.name)) continue;
      if (schedulesOverlap(start, end, days, sh.startMinute!, sh.endMinute!, sh.dayList)) return sh;
    }
    return null;
  }

  /// Makes (or, if one with the same name exists, reschedules) the shields
  /// planned in onboarding. Call before [adoptOnboardingApps].
  Future<void> createStarterShields() async {
    final plans = starterPlans;
    starterPlans = [];
    if (plans.isEmpty) return;
    final made = <(Shield, StarterPlan)>[];
    final fresh = <(Shield, StarterPlan)>[];
    for (final p in plans) {
      final t = p.template;
      var sh = shields.where((x) => x.name == t.name).firstOrNull;
      if (sh == null) {
        sh = Shield(
          id: live ? newUuid() : t.key,
          name: t.name,
          color: freeColors.contains(t.color) ? t.color : nextShieldColor(),
          apps: live ? const [] : p.apps,
          pose: t.pose,
          face: t.face,
          // Nobody chose strict for these, so they start gentle.
          strict: false,
          sortOrder: shields.length + 1,
        );
        shields.add(sh);
        fresh.add((sh, p));
      } else if (!live) {
        sh.apps = p.apps;
      }
      sh
        ..startMinute = p.start
        ..endMinute = p.end
        ..dayList = p.dayList
        ..enabled = true;
      made.add((sh, p));
    }
    for (final (sh, p) in fresh) {
      _trackCreated(sh, 'onboarding', apps: p.apps.length, template: p.template.key);
    }
    _trackWindows();
    notifyListeners();
    if (!live) return;
    try {
      for (final (sh, p) in made) {
        final sel = await _engine.copySelection(planSelectionId(p.template.key), sh.id);
        sh.apps = BlockApp.fromSelection(sel);
        sh.domains = sel.domains;
      }
      await _pushShields();
      for (final (sh, _) in made) {
        await _repo.upsertShield(sh.toRow());
      }
      _trackWindows();
      notifyListeners();
    } catch (e) {
      debugPrint('createStarterShields failed: $e');
    }
  }

  /// Shields converted from the old app's schedules get the apps the old
  /// app blocked (it kept one selection on the phone for all of them), and
  /// so does the Quick shield if it has none. Once per phone.
  Future<void> _adoptLegacyApps(Set<String> legacyIds) async {
    if (!live || legacyIds.isEmpty) return;
    try {
      final filled = await _engine.importLegacySelection([...legacyIds, quick.id]);
      for (final sh in [quick, ...shields]) {
        final sel = filled[sh.id];
        if (sel == null) continue;
        sh.apps = BlockApp.fromSelection(sel);
        sh.domains = sel.domains;
        _repo.bg('legacy apps', () => _repo.upsertShield(sh.toRow()));
      }
      if (filled.isNotEmpty) await ensureDoomscrollAlerts();
    } catch (e) {
      debugPrint('adopting old apps failed: $e');
    }
  }

  /// After sign-up, the apps picked in onboarding become the Quick shield's.
  Future<void> adoptOnboardingApps() async {
    if (!live || onboardingApps.isEmpty) return;
    try {
      final sel = await _engine.copySelection(onboardingShieldId, quick.id);
      quick.apps = BlockApp.fromSelection(sel);
      quick.domains = sel.domains;
      onboardingApps = [];
      notifyListeners();
      await ensureDoomscrollAlerts();
      await _pushShields();
      await _repo.upsertShield(quick.toRow());
    } catch (e) {
      debugPrint('adoptOnboardingApps failed: $e');
    }
  }

  void _saveShield(Shield sh) {
    if (!live) return;
    _repo.bg('save shield', () async {
      await _pushShields();
      await _repo.upsertShield(sh.toRow());
    });
  }

  // ---- Challenges

  static const _remindersKey = 'oruv.challengeReminders';
  static String _marksKey(String id) => 'oruv.challenge.marks.$id';
  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  /// The shield a challenge watches, without making one.
  Shield? challengeShield(Challenge c) {
    final id = c.shieldId;
    if (id == null) return null;
    final direct = _shieldOrNull(id);
    if (direct != null) return direct;
    final name = ShieldTemplate.byKey(id)?.name;
    return shields.where((s) => s.name == name).firstOrNull;
  }

  List<Challenge> get runningChallenges => [for (final c in challenges) if (c.started && !c.finished) c];

  /// How the running day is going, for the detail page.
  ChallengeToday challengeToday(Challenge c) {
    if (needsApps(c)) {
      return const ChallengeToday(
          DayState.slipped, 'No apps picked, so Oru can’t count your time. Pick them to start counting.');
    }
    return c.today(challengeShield(c), now(), running: session);
  }

  void startChallenge(Challenge c) {
    c.started = true;
    c.days.clear();
    c.marks.clear();
    final id = c.shieldId;
    if (id != null) {
      final sh = shieldById(id)..enabled = true;
      _saveShield(sh);
    }
    final n = now();
    c.startedAt = n;
    // Today counts unless its stretch is already over (Mornings after 9).
    var first = dateOnly(n);
    c.startedOn = first;
    if (!c.judgeAt(challengeShield(c), first).isAfter(n)) first = addDays(first, 1);
    c.startedOn = first;
    if (c.watchesShield || c.id == 'deep') c.marks.add(ChallengeMark('on', n));
    notifyListeners();
    Analytics.track('challenge_started', {'challenge': c.id});
    _saveMarks(c);
    if (live) {
      final run = newUuid();
      c.runId = run;
      _repo.bg('start challenge', () async {
        await _repo.startChallenge(run, c.id, first);
        await _syncChallengesNative();
      });
    } else {
      _syncChallengesNative();
    }
  }

  void _trackChallengeEnd(Challenge c, String outcome) {
    Analytics.track('challenge_ended', {
      'challenge': c.id,
      'outcome': outcome,
      'days_counted': c.days.length,
      'days_won': c.days.where((d) => d).length,
    });
  }

  void quitChallenge(Challenge c) {
    if (!c.finished) _trackChallengeEnd(c, 'quit');
    final run = c.runId;
    c.started = false;
    c.days.clear();
    c.marks.clear();
    c.runId = null;
    c.startedOn = null;
    notifyListeners();
    _saveMarks(c);
    _syncChallengesNative();
    if (live && run != null) _repo.bg('quit challenge', () => _repo.endChallenge(run, 'quit'));
  }

  /// Preview only: settles the running day by hand.
  void settleChallengeDay(Challenge c, bool done) {
    if (!c.started || c.finished) return;
    _recordDay(c, done);
    notifyListeners();
    _syncChallengesNative();
  }

  /// Preview only: a slip during today's window, as if an app was opened.
  void slipChallenge(Challenge c) {
    c.marks.add(ChallengeMark(c.id == 'detox' ? 'limit' : 'pass', now()));
    notifyListeners();
  }

  void _recordDay(Challenge c, bool done) {
    final k = c.days.length + 1;
    final date = c.dayDate(k);
    c.days.add(done);
    if (k == 10) _trackChallengeEnd(c, 'finished');
    final run = c.runId;
    if (!live || run == null) return;
    _repo.bg('challenge day', () async {
      await _repo.addChallengeDay(run, k, done, date);
      if (k >= 10) await _repo.endChallenge(run, 'finished');
    });
  }

  /// Settles every challenge day whose stretch is over. Returns whether
  /// anything changed.
  bool judgeChallenges() {
    var changed = false;
    final n = now();
    for (final c in runningChallenges) {
      final sh = challengeShield(c);
      while (!c.finished) {
        var r = c.judge(c.days.length + 1, sh, n);
        if (r == null) break;
        // With no apps picked nothing was counted, so the day can't be won.
        if (needsApps(c)) r = false;
        _recordDay(c, r);
        changed = true;
      }
    }
    if (changed) _syncChallengesNative();
    return changed;
  }

  void _markChallenges(Set<String> ids, ChallengeMark m) {
    for (final c in runningChallenges) {
      if (!ids.contains(c.id)) continue;
      c.marks.add(m);
      _saveMarks(c);
    }
  }

  /// Notes when a challenge's shield stops (or starts again) being able to
  /// block: switched off, no apps, deleted.
  void _noteChallengeShields() {
    final n = now();
    var changed = false;
    for (final c in runningChallenges) {
      if (c.shieldId == null) continue;
      final sh = challengeShield(c);
      final ok = sh != null && shields.contains(sh) && sh.enabled && sh.blockedCount > 0 && sh.scheduled;
      final last = c.marks.lastWhere((m) => m.kind == 'on' || m.kind == 'off', orElse: () => ChallengeMark('on', _epoch));
      if ((last.kind == 'on') == ok) continue;
      c.marks.add(ChallengeMark(ok ? 'on' : 'off', n));
      _saveMarks(c);
      changed = true;
    }
    if (changed) _syncChallengesNative();
  }

  static final _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  /// The running challenges that switching [sh] off would break.
  List<Challenge> challengesUsing(Shield sh) =>
      [for (final c in runningChallenges) if (c.shieldId != null && identical(challengeShield(c), sh)) c];

  void _saveMarks(Challenge c) {
    if (!live) return;
    final v = ChallengeMark.encode(c.marks);
    _prefs.then((p) => p.setString(_marksKey(c.id), v));
  }

  /// Tells native which challenges run (for nudges, the shield screen and
  /// the detox cap) and schedules the next few days' reminders.
  Future<void> _syncChallengesNative() async {
    if (!live) return;
    final n = now();
    final running = runningChallenges;
    final notes = <Map<String, Object?>>[];
    if (challengeReminders) {
      for (final c in running) {
        for (final r in c.reminders(challengeShield(c), n)) {
          notes.add({'id': r.$1, 'at': r.$2.millisecondsSinceEpoch.toDouble(), 'title': r.$3, 'body': r.$4});
        }
      }
    }
    try {
      await _engine.setChallenges([
        for (final c in running)
          {
            'id': c.id,
            'title': c.title,
            'shieldId': challengeShield(c)?.id,
            'startedOn': (c.startedOn ?? dateOnly(n)).millisecondsSinceEpoch.toDouble(),
            'nudge': challengeReminders ? c.nudge : null,
          },
      ]);
      await _engine.setChallengeNotifs(notes);
    } catch (e) {
      debugPrint('challenge sync failed: $e');
    }
  }

  /// Asks for the apps [c] counts. False if none picked. While [c] runs,
  /// its monitor restarts with the new picks.
  Future<bool> pickChallengeApps(Challenge c) async {
    final id = appsSelectionFor(c);
    if (!live || id == null) return true;
    final all = c.id == 'mornings';
    final sel = await _engine.pickApps(id,
        title: all ? 'Choose All Apps' : 'Your social apps', wantsAll: all, accent: c.color.toARGB32());
    if (sel != null) challengeApps[c.id] = sel.total;
    notifyListeners();
    if (sel != null && c.started && !c.finished) await _syncChallengesNative();
    return sel != null && sel.total > 0;
  }

  /// Native selection the doomscroll alerts watch (social, games).
  static const nudgeSelectionId = 'nudge';
  static const _nudgeKey = 'oruv.doomscrollAlerts';

  /// Turns doomscroll alerts on (asking for apps the first time) or off.
  /// Returns a message to show when it couldn't turn on.
  Future<String?> setDoomscrollAlerts(bool on) async {
    if (!live) {
      doomscrollAlerts = on;
      notifyListeners();
      return null;
    }
    if (on) {
      if (doomscrollApps == 0 && !await pickDoomscrollApps()) return 'Pick Social and Games to turn alerts on';
      await askForNotifications();
    }
    final running = await _engine.setNudge(on);
    doomscrollAlerts = on && running;
    (await _prefs).setBool(_nudgeKey, doomscrollAlerts);
    notifyListeners();
    return on && !running ? 'Couldn’t turn alerts on' : null;
  }

  /// Alerts are on by default. Until the user picks apps for them, they
  /// watch the Quick shield's apps (the ones picked in onboarding). Keeps the
  /// running monitor as is, so the day's count isn't reset.
  Future<void> ensureDoomscrollAlerts() async {
    if (!live || !doomscrollAlerts) return;
    try {
      if (doomscrollApps == 0) {
        doomscrollApps = (await _engine.copySelection(quick.id, nudgeSelectionId)).total;
      }
      if (doomscrollApps > 0) await _engine.setNudge(true, restart: false);
      notifyListeners();
    } catch (e) {
      debugPrint('doomscroll alerts failed: $e');
    }
  }

  /// Opens Apple's picker for the apps the alerts watch. False if cancelled
  /// or nothing picked.
  Future<bool> pickDoomscrollApps() async {
    if (!live) return true;
    final sel = await _engine.pickApps(nudgeSelectionId, title: 'Pick Social and Games');
    if (sel == null) return false;
    doomscrollApps = sel.total;
    // New picks restart the monitor; none left turns the alerts off.
    if (doomscrollAlerts) {
      doomscrollAlerts = await _engine.setNudge(true);
      (await _prefs).setBool(_nudgeKey, doomscrollAlerts);
    }
    notifyListeners();
    return sel.total > 0;
  }

  /// Asks for notification permission the first time a challenge starts.
  Future<void> askForNotifications() async {
    if (!live) return;
    if (await _engine.notificationStatus() == 'unknown') await _engine.requestNotifications();
  }

  static Shield _quickShield() => Shield(
        id: 'quick',
        name: 'Quick shield',
        color: shieldPalette[0],
        apps: [Apps.instagram, Apps.tiktok, Apps.youtube],
      );

  /// The preview's sample shields.
  static List<Shield> _defaultShields() => [
        for (final key in const ['morning', 'deep', 'wind'])
          ShieldTemplate.byKey(key)!.toShield(enabled: key != 'deep'),
      ];

  static List<Challenge> _defaultChallenges() => [
        Challenge(
          id: 'mornings',
          title: 'Phone-free Mornings',
          tagline: 'Win the first hour of your day.',
          color: challengeColors[0],
          pose: MascotPose.coffee,
          face: MascotFace.happy,
          rule: 'You spend less than 5 minutes on your phone between 7 and 9 AM.',
          why: 'Checking your phone first thing hands your attention to other people’s '
              'priorities. A calm first hour makes the rest of the day easier to steer.',
          steps: const [
            (Icons.apps_rounded, 'Pick All Apps & Categories, so every app counts.'),
            (Icons.notifications_active_rounded, 'Oru warns you at 3 minutes between 7 and 9 AM.'),
            (Icons.check_circle_rounded, 'Stay under 5 minutes until 9 and the day counts.'),
          ],
        ),
        Challenge(
          id: 'detox',
          title: 'Doomscroll Detox',
          tagline: 'Under 30 minutes of social a day.',
          color: challengeColors[1],
          pose: MascotPose.phone,
          face: MascotFace.dizzy,
          rule: 'Your total time in social apps stays under 30 minutes for the day.',
          why: 'Endless feeds are built so there’s never a natural place to stop. '
              'A daily cap gives you that stopping point back.',
          steps: const [
            (Icons.timer_rounded, 'Pick your social apps. You get 30 minutes a day.'),
            (Icons.notifications_active_rounded, 'Oru warns you at 25 minutes.'),
            (Icons.lock_rounded, 'At 30, social apps lock until midnight.'),
          ],
        ),
        Challenge(
          id: 'deep',
          title: 'Deep Work Builder',
          tagline: 'One protected hour before noon.',
          color: challengeColors[2],
          pose: MascotPose.laptop,
          face: MascotFace.happy,
          shieldId: 'deep',
          rule: 'You finish at least 50 minutes of shielded time before 12 PM.',
          why: 'Hard work needs long stretches without interruptions. One protected '
              'block a day adds up to 8+ hours of real focus over the challenge.',
          steps: const [
            (Icons.laptop_mac_rounded, 'We switch on your Workday shield.'),
            (Icons.shield_rounded, 'Or start any shield of 50 minutes or more.'),
            (Icons.check_circle_rounded, 'Finish it before noon and the day counts.'),
          ],
        ),
        Challenge(
          id: 'lights',
          title: 'Lights Out by 11',
          tagline: 'No screens in bed.',
          color: challengeColors[3],
          pose: MascotPose.idle,
          face: MascotFace.sleepy,
          shieldId: 'wind',
          rule: 'Your Wind down shield is on by 11 PM, and you don’t open a blocked app until morning.',
          why: 'Late-night scrolling pushes bedtime back and makes mornings harder. '
              'Protecting the last hour of the day protects the next one too.',
          steps: const [
            (Icons.bedtime_rounded, 'We switch on your Wind down shield.'),
            (Icons.notifications_active_rounded, 'Oru reminds you at 10:45 PM.'),
            (Icons.check_circle_rounded, 'No peeking until 7 AM and the day counts.'),
          ],
        ),
      ];

  /// The first focus from onboarding counts as Quick shield time.
  void add(FocusMode m, int minutes) {
    blockLogs.add(BlockLog(quick, minutes, 'Your first focus'));
    notifyListeners();
  }

  void touch() => notifyListeners();

  /// Recommended goal from the onboarding answers, rounded to 5 minutes.
  int recommendedGoal() {
    var g = 150;
    switch (screenTime) {
      case '2 – 4 hours':
        g += 30;
      case '4 – 6 hours':
        g += 60;
      case '6+ hours':
        g += 90;
    }
    switch (bedtime) {
      case 'Often':
        g += 15;
      case 'Every night':
        g += 30;
    }
    if (age != null && age! < 25) g += 15;
    if (mainFocus == 'Deep work & career') g += 15;
    return (g / 5).round() * 5;
  }

  void reset() {
    goal = 150;
    starterPlans = [];
    streak = 1;
    age = null;
    screenTime = null;
    mainFocus = null;
    bedtime = null;
    screenTimeAllowed = false;
    name = '';
    defaultStrict = true;
    breakMinutes = 5;
    allowOneMinute = true;
    notifyBeforeStart = true;
    notifyOnEnd = true;
    dailySummary = false;
    haptics = true;
    challengeReminders = true;
    doomscrollAlerts = true;
    doomscrollApps = 0;
    challengeApps.clear();
    blockLogs.clear();
    quick = _quickShield();
    shields = _defaultShields();
    session = null;
    breakUntil = null;
    urgesByApp.clear();
    screenTimeMin = 0;
    usualScreenTimeMin = 0;
    screenWeek = const [];
    clockOffset = Duration.zero;
    challenges = _defaultChallenges();
    results.value = null;
    notifyListeners();
  }

  Shield? _shieldOrNull(String id) {
    for (final s in allShields) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Challenges name their shield by template key ('morning', 'deep',
  /// 'wind'; see [ShieldTemplate]). On the phone the shield is found by name, or made the first
  /// time it's needed (with no apps yet: the user picks them).
  Shield shieldById(String id) {
    final direct = _shieldOrNull(id);
    if (direct != null) return direct;
    final tpl = ShieldTemplate.byKey(id)?.toShield();
    if (tpl == null) return quick;
    final byName = shields.where((s) => s.name == tpl.name).firstOrNull;
    if (byName != null) return byName;
    final sh = Shield(
      id: live ? newUuid() : tpl.id,
      name: tpl.name,
      color: freeColors.contains(tpl.color) ? tpl.color : nextShieldColor(),
      apps: const [],
      pose: tpl.pose,
      face: tpl.face,
      startMinute: tpl.startMinute,
      endMinute: tpl.endMinute,
      dayList: tpl.dayList,
      enabled: false,
      strict: defaultStrict,
      sortOrder: shields.length + 1,
    );
    shields.add(sh);
    _saveShield(sh);
    return sh;
  }

  // ---------------------------------------------------------------- live data

  /// Loads everything for the signed-in user. Call after sign-in.
  Future<void> loadLive() async {
    live = true;
    loading = true;
    notifyListeners();
    try {
      final profile = await _repo.profile();
      if (profile != null) _applyProfile(profile);

      // Users of the old app: their schedules become shields (once).
      try {
        final made = await _repo.importLegacySchedules();
        if (made > 0) debugPrint('converted $made old schedules');
      } catch (e) {
        debugPrint('importLegacySchedules failed: $e');
      }

      final rows = await _repo.shields();
      final quickRow = rows.where((r) => r['kind'] == 'quick').firstOrNull;
      if (quickRow != null) {
        quick = Shield.fromRow(quickRow);
      } else {
        quick = Shield(id: newUuid(), name: 'Quick shield', color: shieldPalette[0], apps: const []);
        await _repo.upsertShield({...quick.toRow(), 'kind': 'quick'});
      }
      shields = [for (final r in rows) if (r['kind'] != 'quick') Shield.fromRow(r)];
      // Shields made before challenges had their own colours may share one
      // with a challenge card; give those a fresh shield colour.
      for (final sh in shields) {
        if (clashesWithChallenges(sh.color)) {
          sh.color = nextShieldColor();
          _repo.bg('shield colour', () => _repo.upsertShield(sh.toRow()));
        }
      }

      screenTimeAllowed = await _engine.authorized();
      await _adoptLegacyApps({
        for (final r in rows)
          if (r['legacy_schedule_id'] != null && r['kind'] != 'quick') r['id'] as String,
      });
      await _pushShields();
      await _restoreSession();

      final today = await _repo.sessionsToday();
      blockLogs
        ..clear()
        ..addAll([
          for (final r in today)
            if (r['status'] != 'running' && ((r['protected_minutes'] as num?) ?? 0) > 0) _logFromRow(r),
        ]);

      final prefs = await _prefs;
      challengeReminders = prefs.getBool(_remindersKey) ?? true;
      doomscrollAlerts = prefs.getBool(_nudgeKey) ?? true;
      doomscrollApps = (await _engine.selection(nudgeSelectionId)).total;
      for (final c in challenges) {
        final sel = appsSelectionFor(c);
        if (sel != null) challengeApps[c.id] = (await _engine.selection(sel)).total;
      }
      await ensureDoomscrollAlerts();
      for (final c in challenges) {
        c.started = false;
        c.days.clear();
        c.marks.clear();
        c.runId = null;
      }
      for (final run in await _repo.activeChallenges()) {
        final c = challenges.where((x) => x.id == run['challenge_id']).firstOrNull;
        if (c == null) continue;
        c.started = true;
        c.runId = run['id'] as String;
        final on = DateTime.tryParse('${run['started_on']}');
        c.startedOn = on == null ? dateOnly(DateTime.now()) : DateTime(on.year, on.month, on.day);
        c.startedAt = DateTime.tryParse('${run['created_at']}')?.toLocal();
        final days = [...(run['challenge_days'] as List? ?? const [])]
          ..sort((a, b) => ((a as Map)['day_number'] as num).compareTo((b as Map)['day_number'] as num));
        c.days.addAll([for (final d in days) (d as Map)['done'] == true]);
        c.marks.addAll(ChallengeMark.decode(prefs.getString(_marksKey(c.id))));
      }

      await _syncEvents();
      judgeChallenges();
      await _syncChallengesNative();
      await refreshStreak();
    } catch (e) {
      debugPrint('loadLive failed: $e');
    } finally {
      loading = false;
      notifyListeners();
    }
    _resumeSub ??= _engine.resumed.listen((_) => refreshLive());
    unawaited(maybeAskForReview());
  }

  // ---- Rating pop-up

  /// When this phone first reached home signed in (the 7-day clock's start),
  /// and whether the rating pop-up was already asked for. Kept per phone and
  /// not cleared on sign-out, so nobody is asked twice.
  static const _reviewSinceKey = 'oruv.review.since';
  static const _reviewAskedKey = 'oruv.review.asked';
  static const reviewAfter = Duration(days: 7);
  bool _reviewBusy = false;

  /// Shows Apple's rating pop-up once, the first time Oruv is opened 7 or
  /// more days after setup. Runs when home loads and each time the app
  /// comes back to the front.
  Future<void> maybeAskForReview() async {
    if (!live || _reviewBusy) return;
    _reviewBusy = true;
    try {
      final p = await _prefs;
      if (p.getBool(_reviewAskedKey) ?? false) return;
      final since = DateTime.tryParse(p.getString(_reviewSinceKey) ?? '');
      if (since == null) {
        await p.setString(_reviewSinceKey, now().toIso8601String());
        return;
      }
      if (now().difference(since) < reviewAfter) return;
      // Let home settle first, and skip if a focus or break is running.
      await Future<void>.delayed(const Duration(seconds: 2));
      if (session != null) return;
      if (await _engine.requestReview()) await p.setBool(_reviewAskedKey, true);
    } catch (e) {
      debugPrint('review prompt: $e');
    } finally {
      _reviewBusy = false;
    }
  }

  /// Picks up what happened while the app was in the background.
  Future<void> refreshLive() async {
    if (!live) return;
    try {
      screenTimeAllowed = await _engine.authorized();
      await _restoreSession();
      await _syncEvents();
      judgeChallenges();
      await _syncChallengesNative();
      await refreshStreak();
    } catch (e) {
      debugPrint('refreshLive failed: $e');
    }
    notifyListeners();
    unawaited(maybeAskForReview());
  }

  Future<void> refreshStreak() async {
    if (!live) return;
    try {
      streak = await _repo.streak();
      notifyListeners();
    } catch (e) {
      debugPrint('streak failed: $e');
    }
  }

  void _applyProfile(Map<String, dynamic> p) {
    name = (p['full_name'] as String?) ?? '';
    goal = (p['daily_goal_minutes'] as num?)?.toInt() ?? goal;
    defaultStrict = p['default_strict'] as bool? ?? defaultStrict;
    breakMinutes = (p['break_minutes'] as num?)?.toInt() ?? breakMinutes;
    allowOneMinute = p['allow_one_minute'] as bool? ?? allowOneMinute;
    notifyBeforeStart = p['notify_before_start'] as bool? ?? notifyBeforeStart;
    notifyOnEnd = p['notify_on_end'] as bool? ?? notifyOnEnd;
    dailySummary = p['daily_summary'] as bool? ?? dailySummary;
    haptics = p['haptics'] as bool? ?? haptics;
    age = (p['age'] as num?)?.toInt() ?? age;
    screenTime = p['screen_time_range'] as String? ?? screenTime;
    mainFocus = p['main_focus'] as String? ?? mainFocus;
    bedtime = p['late_night_scrolling'] as String? ?? bedtime;
  }

  BlockLog _logFromRow(Map<String, dynamic> r) {
    final sh = _shieldOrNull('${r['shield_id']}') ?? quick;
    final start = DateTime.parse(r['started_at'] as String).toLocal();
    final endRaw = r['ended_at'] as String?;
    final end = endRaw == null ? null : DateTime.parse(endRaw).toLocal();
    final when = r['source'] == 'onboarding'
        ? 'Your first focus'
        : end == null
            ? _hm(start)
            : '${_hm(start)} – ${_hm(end)}';
    return BlockLog(sh, (r['protected_minutes'] as num).toInt(), when);
  }

  /// Matches the in-app session to what native is enforcing. A session that
  /// ran out while the app was closed is finished here.
  Future<void> _restoreSession() async {
    final rt = await _engine.runtime();
    breakUntil = rt.breakUntil != null && rt.breakUntil!.isAfter(DateTime.now()) ? rt.breakUntil : null;
    final ns = rt.session;
    if (ns == null) {
      if (session != null) _finish(false, announce: false);
      return;
    }
    final sh = _shieldOrNull(ns.shieldId) ?? quick;
    final minutes = ns.end.difference(ns.start).inMinutes;
    if (session?.id != ns.id) {
      session = ShieldSession(
        id: ns.id,
        shield: sh,
        apps: sh.apps,
        minutes: minutes,
        strict: ns.strict,
        start: ns.start,
      );
    }
    if (!DateTime.now().isBefore(ns.end)) {
      _finish(true);
    } else {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    }
  }

  /// Native events already sent to analytics, in case two syncs overlap.
  final _tracked = <String>{};

  /// Uploads urges and scheduled-shield time the extensions recorded, then
  /// recounts today's urges.
  Future<void> _syncEvents() async {
    final events = await _engine.events();
    final done = <String>{};
    final urges = <Map<String, Object?>>[];
    final openStarts = <String, NativeEvent>{};
    // Sent to analytics only once the phone has let go of these events, so a
    // sync that fails and runs again doesn't count them twice.
    final reports = <(String, String, Map<String, Object>)>[];
    bool isUuid(String? s) => s != null && RegExp(r'^[0-9a-f-]{36}$').hasMatch(s);

    for (final e in events) {
      switch (e.type) {
        case 'urge':
          if (e.outcome == 'opened_one_minute') {
            _markChallenges({'lights'}, ChallengeMark('pass', e.at));
          }
          urges.add({
            'device_event_id': e.id,
            'occurred_at': e.at.toUtc().toIso8601String(),
            'outcome': e.outcome ?? 'blocked',
            'app_token': e.token,
            'shield_id': isUuid(e.shieldId) ? e.shieldId : null,
            'session_id': isUuid(e.sessionId) ? e.sessionId : null,
          });
          done.add(e.id);
          reports.add((e.id, 'blocked_app_attempted', {
            'outcome': e.outcome ?? 'blocked',
            'shield_type': e.sessionId != null ? 'manual' : 'schedule',
            ..._happened(e.at),
          }));
        case 'sched_start':
          final prev = openStarts[e.shieldId ?? ''];
          if (prev != null) done.add(prev.id); // a start with no end: drop it
          openStarts[e.shieldId ?? ''] = e;
        case 'sched_end':
          final start = openStarts.remove(e.shieldId ?? '');
          done.add(e.id);
          if (start == null) continue;
          done.add(start.id);
          final mins = e.at.difference(start.at).inMinutes;
          final sh = _shieldOrNull(e.shieldId ?? '');
          if (mins <= 0 || sh == null) continue;
          await _repo.insertSession({
            'id': newUuid(),
            'shield_id': sh.id,
            'source': 'schedule',
            'strict': sh.strict,
            'planned_minutes': mins.clamp(1, 1440),
            'started_at': start.at.toUtc().toIso8601String(),
            'ended_at': e.at.toUtc().toIso8601String(),
            'protected_minutes': mins,
            'status': 'completed',
          });
          // Switching a shield off mid-window closes it before its planned end.
          final planned = sh.scheduled ? (sh.endMinute! - sh.startMinute!) % 1440 : mins;
          reports
            ..add((start.id, 'shield_started', {
              'source': 'schedule',
              'minutes': planned,
              'strict': sh.strict,
              'app_count': sh.blockedCount,
              ..._happened(start.at),
            }))
            ..add((e.id, 'shield_ended', {
              'source': 'schedule',
              'outcome': mins >= planned - 1 ? 'completed' : 'ended_early',
              'planned_minutes': planned,
              'protected_minutes': mins,
              'strict': sh.strict,
              'breaks': 0,
              ..._happened(e.at),
            }));
          final n = DateTime.now();
          if (!start.at.isBefore(DateTime(n.year, n.month, n.day))) {
            blockLogs.add(BlockLog(sh, mins, '${_hm(start.at)} – ${_hm(e.at)}'));
          }
        case 'challenge_limit':
          _markChallenges({e.challengeId ?? 'detox'}, ChallengeMark('limit', e.at));
          done.add(e.id);
        default:
          done.add(e.id);
      }
    }
    await _repo.insertUrges(urges);
    if (done.isNotEmpty) await _engine.ackEvents(done);
    for (final (id, event, props) in reports) {
      if (_tracked.add(id)) Analytics.track(event, props);
    }

    // Scheduled windows still running (their start is kept for next time).
    final before = Map.of(scheduledRunning);
    scheduledRunning.clear();
    final n = DateTime.now();
    for (final sh in shields) {
      if (sh.blockedCount == 0) continue;
      final w = sh.windowStart(n);
      if (w != null) scheduledRunning[sh.id] = openStarts[sh.id]?.at ?? before[sh.id] ?? w;
    }
    _trackWindows();

    urgesByApp.clear();
    for (final r in await _repo.urgesToday()) {
      final key = (r['app_token'] as String?) ?? 'unknown';
      urgesByApp[key] = (urgesByApp[key] ?? 0) + 1;
    }
    notifyListeners();
  }

  /// For things the phone noted while Oruv was closed: PostHog stamps them
  /// when Oruv next opens, so the real time goes along.
  static Map<String, Object> _happened(DateTime at) => {
        'occurred_at': at.toUtc().toIso8601String(),
        'local_hour': at.toLocal().hour,
      };

  /// "Reset today" in settings.
  Future<void> resetToday() async {
    blockLogs.clear();
    urgesByApp.clear();
    notifyListeners();
    if (live) await _repo.deleteToday();
  }

  /// Saves onboarding answers once the user has an account.
  Future<void> saveOnboarding() async {
    if (_repo.userId == null) return;
    try {
      await _repo.updateProfile(onboardingRow());
    } catch (e) {
      debugPrint('saveOnboarding failed: $e');
    }
  }

  /// Saves the name typed at email sign-up.
  Future<void> saveName() async {
    if (_repo.userId == null || name.isEmpty) return;
    try {
      await _repo.updateProfile({'full_name': name});
    } catch (e) {
      debugPrint('saveName failed: $e');
    }
  }

  /// After sign-out: forget the user and stop blocking on this phone.
  Future<void> signedOut() async {
    await _resumeSub?.cancel();
    _resumeSub = null;
    if (live) await _engine.resetLocal();
    live = false;
    reset();
  }

  /// [from] is where in the app it was asked.
  Future<bool> requestScreenTime({required String from}) async {
    final had = screenTimeAllowed;
    final ok = await _engine.requestAuthorization();
    if (!had) Analytics.track('screen_time_permission_answered', {'granted': ok, 'from': from});
    screenTimeAllowed = ok;
    notifyListeners();
    if (live) _repo.bg('screen time flag', () => _repo.updateProfile({'screen_time_authorized': ok}));
    return ok;
  }

  void loadSample() {
    reset();
    goal = 165;
    streak = 4;
    screenTimeAllowed = true;
    blockLogs.addAll([
      BlockLog(shieldById('morning'), 60, '7:00 – 8:00 AM'),
      BlockLog(quick, 20, '8:40 – 9:00 AM'),
    ]);
    urgesByApp.addAll({'ig': 3, 'tt': 2, 'yt': 1});
    screenTimeMin = 72;
    usualScreenTimeMin = 125;
    screenWeek = const [148, 131, 120, 102, 96, 84, 72];
    final c = challenges.first;
    startChallenge(c);
    c.startedOn = addDays(dateOnly(now()), -3);
    c.days.addAll([true, true, false]);
    notifyListeners();
  }

  /// Sample day with the Deep work shield already 12 minutes in.
  void loadActive() {
    loadSample();
    final deep = shieldById('deep')..enabled = true;
    startShield(shield: deep, apps: [Apps.instagram, Apps.tiktok, Apps.youtube, Apps.x], minutes: 50, strict: true);
    session = session!.copyWith(start: now().subtract(const Duration(minutes: 12)));
    notifyListeners();
  }
}

/// Splits Oru's fill between shields; see [AppState.shares].
List<double> fillShares(List<double> minutes, double goal, {double minShare = 0.05}) {
  if (goal <= 0 || minutes.isEmpty) return [for (final _ in minutes) 0.0];
  final sum = minutes.fold<double>(0, (a, m) => a + math.max(0, m));
  if (sum <= 0) return [for (final _ in minutes) 0.0];
  final full = math.min(1.0, sum / goal);
  final out = [for (final m in minutes) math.max(0.0, m) / sum * full];
  final count = out.where((v) => v > 0).length;
  final floor = math.min(minShare, full / count);
  // Lift tiny slices to the floor, taking the room from the bigger ones.
  var need = 0.0, spare = 0.0;
  for (final v in out) {
    if (v > 0 && v < floor) need += floor - v;
    if (v > floor) spare += v - floor;
  }
  if (need <= 0 || spare <= 0) return out;
  final k = math.min(1.0, need / spare);
  return [
    for (final v in out)
      v <= 0
          ? 0.0
          : v < floor
              ? floor
              : v - (v - floor) * k,
  ];
}
