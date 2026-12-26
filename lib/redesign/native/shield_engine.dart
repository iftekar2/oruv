import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Apps, categories and site count a shield blocks, as tokens from Apple's
/// FamilyActivityPicker. Tokens only mean something on this device.
class SelectionSummary {
  final List<String> apps;
  final List<String> categories;
  final int domains;
  const SelectionSummary({this.apps = const [], this.categories = const [], this.domains = 0});

  static const empty = SelectionSummary();
  int get total => apps.length + categories.length + domains;

  factory SelectionSummary.from(Object? raw) {
    final m = (raw as Map?)?.cast<Object?, Object?>() ?? const {};
    List<String> list(Object? v) => (v as List?)?.map((e) => '$e').toList() ?? const [];
    return SelectionSummary(
      apps: list(m['apps']),
      categories: list(m['categories']),
      domains: (m['domains'] as num?)?.toInt() ?? 0,
    );
  }
}

class NativeSession {
  final String id;
  final String shieldId;
  final bool strict;
  final DateTime start;
  final DateTime end;
  const NativeSession(this.id, this.shieldId, this.strict, this.start, this.end);
}

class NativeRuntime {
  final NativeSession? session;
  final DateTime? breakUntil;
  final DateTime? passUntil;
  final Set<String> active;
  const NativeRuntime({this.session, this.breakUntil, this.passUntil, this.active = const {}});

  static DateTime? _ms(Object? v) =>
      v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;

  factory NativeRuntime.from(Object? raw) {
    final m = (raw as Map?)?.cast<Object?, Object?>() ?? const {};
    final s = (m['session'] as Map?)?.cast<Object?, Object?>();
    return NativeRuntime(
      session: s == null
          ? null
          : NativeSession('${s['id']}', '${s['shieldId']}', s['strict'] == true, _ms(s['start'])!, _ms(s['end'])!),
      breakUntil: _ms(m['breakUntil']),
      passUntil: _ms(m['passUntil']),
      active: {for (final a in (m['active'] as List? ?? const [])) '$a'},
    );
  }
}

/// Something an extension recorded while the app was closed.
class NativeEvent {
  final String id;
  final String type; // urge | sched_start | sched_end | challenge_limit
  final DateTime at;
  final String? shieldId;
  final String? sessionId;
  final String? outcome;
  final String? token;
  final String? challengeId;
  const NativeEvent(this.id, this.type, this.at, this.shieldId, this.sessionId, this.outcome, this.token,
      [this.challengeId]);

  factory NativeEvent.from(Map m) => NativeEvent(
        '${m['id']}',
        '${m['type']}',
        DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt()),
        m['shieldId'] as String?,
        m['sessionId'] as String?,
        m['outcome'] as String?,
        m['token'] as String?,
        m['challengeId'] as String?,
      );
}

/// What the native side needs to know about a shield.
class ShieldSpecDto {
  final String id;
  final String name;
  final int color;
  final String kind;
  final bool strict;
  final bool enabled;
  final int? startMinute;
  final int? endMinute;
  final List<int> days;
  const ShieldSpecDto({
    required this.id,
    required this.name,
    required this.color,
    required this.kind,
    required this.strict,
    required this.enabled,
    this.startMinute,
    this.endMinute,
    this.days = const [1, 2, 3, 4, 5, 6, 7],
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'color': color,
        'kind': kind,
        'strict': strict,
        'enabled': enabled,
        'startMinute': startMinute,
        'endMinute': endMinute,
        'days': days,
      };
}

/// Talks to OruvShieldEngine.swift. Everything is a no-op off iOS, so the
/// web preview keeps working.
class ShieldEngine {
  ShieldEngine._() {
    if (supported) {
      _ch.setMethodCallHandler((call) async {
        if (call.method == 'onResume') _resumed.add(null);
      });
    }
  }
  static final ShieldEngine i = ShieldEngine._();

  static const _ch = MethodChannel('oruv/shields');
  final _resumed = StreamController<void>.broadcast();

  /// Fires when the app comes back to the foreground.
  Stream<void> get resumed => _resumed.stream;

  bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<T?> _call<T>(String method, [Object? args]) async {
    if (!supported) return null;
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      debugPrint('ShieldEngine.$method: ${e.code} ${e.message}');
      rethrow;
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> authorized() async => await _call<bool>('authStatus') ?? false;
  Future<bool> requestAuthorization() async => await _call<bool>('requestAuth') ?? false;

  /// 'allowed', 'denied' or 'unknown' (never asked).
  Future<String> notificationStatus() async => await _call<String>('notifStatus') ?? 'unknown';
  Future<bool> requestNotifications() async => await _call<bool>('requestNotifs') ?? false;

  /// Tells native which shields exist. Returns each shield's selection.
  Future<Map<String, SelectionSummary>> setShields(List<ShieldSpecDto> shields, {required bool allowOneMinute}) async {
    final raw = await _call<Map>('setShields', {
      'shields': [for (final s in shields) s.toMap()],
      'allowOneMinute': allowOneMinute,
    });
    return {for (final e in (raw ?? const {}).entries) '${e.key}': SelectionSummary.from(e.value)};
  }

  Future<SelectionSummary> selection(String shieldId) async =>
      SelectionSummary.from(await _call<Map>('selection', {'shieldId': shieldId}));

  /// Opens Apple's picker for one shield. Null when cancelled.
  /// Opens Apple's app picker for [shieldId]. [keepExisting]: earlier picks
  /// can't be removed (a strict shield), with [note] explaining that.
  /// [wantsAll]: steer the user to All Apps & Categories (a callout in
  /// [accent], Apple's header line, and a check on Done).
  Future<SelectionSummary?> pickApps(String shieldId,
      {String? title, bool keepExisting = false, String? note, bool wantsAll = false, int? accent}) async {
    final raw = await _call<Map>('pickApps', {
      'shieldId': shieldId,
      'title': ?title,
      'keepExisting': keepExisting,
      'note': ?note,
      'wantsAll': wantsAll,
      'accent': ?accent,
    });
    return raw == null ? null : SelectionSummary.from(raw);
  }

  Future<SelectionSummary> copySelection(String from, String to) async =>
      SelectionSummary.from(await _call<Map>('copySelection', {'from': from, 'to': to}));

  /// Once per phone: copies the old app's Screen Time picks into each of
  /// [shieldIds] that has none. Returns the ones it filled.
  Future<Map<String, SelectionSummary>> importLegacySelection(List<String> shieldIds) async {
    final raw = await _call<Map>('importLegacySelection', {'shieldIds': shieldIds}) ?? const {};
    return {for (final e in raw.entries) '${e.key}': SelectionSummary.from(e.value)};
  }

  Future<void> deleteShield(String id) => _call('deleteShield', {'shieldId': id});

  Future<NativeRuntime> startSession({
    required String sessionId,
    required String shieldId,
    required int minutes,
    required bool strict,
    DateTime? start,
  }) async =>
      NativeRuntime.from(await _call<Map>('startSession', {
        'sessionId': sessionId,
        'shieldId': shieldId,
        'minutes': minutes,
        'strict': strict,
        if (start != null) 'startMs': start.millisecondsSinceEpoch.toDouble(),
      }));

  Future<NativeRuntime> endSession() async => NativeRuntime.from(await _call<Map>('endSession'));
  Future<NativeRuntime> startBreak(int minutes) async =>
      NativeRuntime.from(await _call<Map>('startBreak', {'minutes': minutes}));
  Future<NativeRuntime> endBreak() async => NativeRuntime.from(await _call<Map>('endBreak'));
  Future<NativeRuntime> runtime() async => NativeRuntime.from(await _call<Map>('runtime'));

  Future<List<NativeEvent>> events() async =>
      [for (final e in await _call<List>('events') ?? const []) NativeEvent.from(e as Map)];

  Future<void> ackEvents(Iterable<String> ids) => _call('ackEvents', {'ids': ids.toList()});
  Future<void> resetLocal() => _call('resetLocal');

  /// Tells native which challenges are running, so extensions can nudge,
  /// label the shield screen and run the detox's daily cap.
  Future<void> setChallenges(List<Map<String, Object?>> challenges) =>
      _call('setChallenges', {'challenges': challenges});

  /// Replaces every scheduled challenge reminder. Each item: id, at (ms),
  /// title, body.
  Future<void> setChallengeNotifs(List<Map<String, Object?>> items) =>
      _call('setChallengeNotifs', {'items': items});

  /// Turns doomscroll alerts on or off. True when the monitor runs (it
  /// needs apps picked into selection `nudge`).
  /// With [restart] false, a monitor that already runs is kept (restarting
  /// resets the day's count).
  Future<bool> setNudge(bool on, {bool restart = true}) async =>
      await _call<bool>('setNudge', {'on': on, 'restart': restart}) ?? false;

  /// Opens the native Screen time page (usage data can only be drawn natively).
  Future<void> showScreenTime() => _call('showScreenTime');

  /// Asks iOS to show Apple's rating pop-up. False if the app wasn't in front.
  Future<bool> requestReview() async => await _call<bool>('requestReview') ?? false;
}
