import 'dart:convert';

import 'package:flutter/services.dart';

import '../mascot.dart';
import '../state.dart';
import '../theme.dart';
import 'shield_engine.dart';

/// Home on iPhone is drawn natively (SwiftUI, `OruvHome.swift`) underneath a
/// transparent Flutter view. Flutter-drawn home had to embed native views for
/// real app icons and the Screen Time report, and mixing the two made home
/// lag. Flutter still owns the state and every sheet and page; this bridge
/// sends home what to show and gets back what the user tapped.
class NativeHome {
  NativeHome._();
  static final NativeHome i = NativeHome._();

  static const _ch = MethodChannel('oruv/home');

  /// Whether home should be the native one (the real app on an iPhone).
  bool get enabled => ShieldEngine.i.supported && OruvState.i.live;

  void Function(String action, Map<String, Object?> args)? _onAction;
  String _last = '';
  bool? _front;

  void attach(void Function(String action, Map<String, Object?> args) onAction) {
    _onAction = onAction;
    _ch.setMethodCallHandler((call) async {
      if (call.method != 'action') return null;
      final a = Map<String, Object?>.from(call.arguments as Map);
      _onAction?.call(a['name'] as String, Map<String, Object?>.from((a['args'] as Map?) ?? const {}));
      return null;
    });
    _last = '';
    _front = null;
  }

  void detach() {
    _onAction = null;
    _ch.setMethodCallHandler(null);
    _invoke('hide');
  }

  /// Sends the latest state; skipped when nothing home shows has changed.
  void update(OruvState s) {
    final json = jsonEncode(_snapshot(s));
    if (json == _last) return;
    _last = json;
    _invoke('update', json);
  }

  /// Whether home is the screen in front (no sheet or page over it). While it
  /// isn't, touches go to Flutter and home's animations pause.
  void setFront(bool front) {
    if (_front == front) return;
    _front = front;
    _invoke('front', front);
  }

  Future<void> _invoke(String method, [Object? args]) async {
    try {
      await _ch.invokeMethod(method, args);
    } on MissingPluginException {
      // Older native build.
    } on PlatformException {
      // Nothing to do: home just keeps its last state.
    }
  }

  // ------------------------------------------------------------- snapshot

  static String _time(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  static int _c(Color c) => c.toARGB32();
  static double _r(double v) => (v * 1000).roundToDouble() / 1000;

  static Map<String, Object?> _app(BlockApp a) => {
        'id': a.id,
        'name': a.name,
        if (a.token != null) 'token': a.token,
        'cat': a.isCategory,
        'color': _c(a.colors.isEmpty ? OC.blue : a.colors.first),
      };

  static Map<String, Object?> _snapshot(OruvState s) {
    final sess = s.session;
    final guard = s.guardShield;
    final sched = sess == null ? guard : null;
    final ends = s.guardEnds;
    final brk = s.onBreak;

    // Status pill.
    String label;
    Color pill;
    if (brk) {
      label = 'On a break';
      pill = const Color(0xFF9A6644);
    } else if (s.guarding) {
      final who = sched == null ? 'Shield' : sched.name;
      label = ends == null ? '$who on' : '$who on · until ${_time(ends)}';
      pill = const Color(0xFF16A34A);
    } else {
      label = 'Shield off';
      pill = const Color(0xFFEF4444);
    }

    // Headline.
    Map<String, Object?> headline;
    if (sched != null && ends != null) {
      headline = {
        'mode': 'clock',
        'endMs': ends.millisecondsSinceEpoch,
        'color': _c(sched.color),
        'sub': 'left in ${sched.name} · ends ${_time(ends)}',
      };
    } else if (sess != null && brk) {
      headline = {
        'mode': 'clock',
        'endMs': s.breakUntil!.millisecondsSinceEpoch,
        'color': 0xFF9A6644,
        'sub': 'break left · apps unlocked',
      };
    } else if (sess != null) {
      headline = {'mode': 'clock', 'endMs': sess.end.millisecondsSinceEpoch, 'color': _c(sess.shield.color)};
    } else {
      headline = {
        'mode': 'minutes',
        'minutes': s.focused,
        'sub': 'protected today · ${(s.progress * 100).round()}% of your ${fmtMin(s.goal)} goal',
      };
    }

    // The dome's ring: the session, or the scheduled window.
    DateTime? ringStart, ringEnd;
    if (sess != null) {
      ringStart = sess.start;
      ringEnd = sess.end;
    } else if (guard != null) {
      ringStart = guard.windowStart(s.now());
      ringEnd = guard.windowEnd(s.now());
    }
    final apps = sess?.apps ?? guard?.apps ?? s.blocklist;
    final pose = brk ? MascotPose.coffee : (s.guarding ? (guard?.pose ?? MascotPose.idle) : MascotPose.phone);

    // Main action.
    Map<String, Object?> action;
    if (sched != null) {
      action = {
        'mode': 'sched',
        'label': ends == null ? '${sched.name} is on' : '${sched.name} is on · until ${_time(ends)}',
        'color': _c(sched.color),
      };
    } else if (sess == null) {
      action = {'mode': 'start'};
    } else if (brk) {
      action = {'mode': 'resume', 'color': _c(sess.shield.color)};
    } else {
      action = {'mode': 'active', 'strict': sess.strict, 'breakMinutes': s.breakMinutes};
    }

    final totals = s.totals;
    final shares = s.shares;
    final top = s.topUrgeApp;

    return {
      'streak': s.streak,
      'status': {'label': label, 'color': _c(pill), 'pulse': s.guarding, 'tappable': s.shieldOn || sched != null},
      'headline': headline,
      'stage': {
        'guarding': s.guarding,
        'onBreak': brk,
        'color': _c(guard?.color ?? OC.blue),
        'pose': pose.name,
        'face': s.guarding ? 'happy' : 'dizzy',
        'fill': _r(s.progress.clamp(0.0, 1.0)),
        if (ringStart != null && ringEnd != null) 'ringStartMs': ringStart.millisecondsSinceEpoch,
        if (ringStart != null && ringEnd != null) 'ringEndMs': ringEnd.millisecondsSinceEpoch,
        'apps': [for (final a in apps.take(12)) _app(a)],
      },
      'action': action,
      'goal': s.goal,
      'focused': s.focused,
      'progress': _r(s.progress.clamp(0.0, 1.0)),
      'totals': [
        for (var i = 0; i < totals.length; i++)
          {
            'name': totals[i].shield.name,
            'color': _c(totals[i].shield.color),
            'minutes': totals[i].minutes.floor(),
            'live': totals[i].live,
            'when': totals[i].when,
            'share': _r(i < shares.length ? shares[i] : 0),
          },
      ],
      'urges': {
        'count': s.urgesBlocked,
        if (top != null) 'top': {..._app(top), 'count': s.urgesByApp[top.id] ?? 0},
      },
      'screenTimeAllowed': s.screenTimeAllowed,
      'shields': [
        for (final sh in s.shields)
          {
            'id': sh.id,
            'name': sh.name,
            'time': sh.time ?? '',
            'days': sh.days ?? '',
            'color': _c(sh.color),
            'on': sh.enabled && sh.blockedCount > 0,
            'running': sess?.shield.id == sh.id || s.activeScheduled.contains(sh),
            'empty': sh.blockedCount == 0,
            'pose': sh.pose.name,
            'face': sh.face.name,
            'apps': [for (final a in sh.apps.take(sh.apps.length > 5 ? 4 : 5)) _app(a)],
            'extra': sh.apps.length > 5 ? sh.apps.length - 4 : 0,
          },
      ],
      'shieldsOn': s.shields.where((x) => x.enabled).length,
      'challenges': [
        for (final c in s.challenges)
          {
            'id': c.id,
            'title': c.title,
            'tagline': c.tagline,
            'color': _c(c.color),
            'pose': c.pose.name,
            'face': c.face.name,
            'started': c.started,
            'finished': c.finished,
            'day': c.dayNumber,
            'days': c.days,
          },
      ],
      'challengesActive': s.challenges.where((c) => c.started).length,
    };
  }
}
