import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Random v4 UUID, so rows can be created offline and synced later.
String newUuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Rows the redesign reads and writes. Tables are defined in
/// supabase/migrations/20261216000100_redesign_shields.sql.
class OruvRepo {
  OruvRepo._();
  static final OruvRepo i = OruvRepo._();

  SupabaseClient get _db => Supabase.instance.client;
  String? get userId => _db.auth.currentUser?.id;

  /// Local midnight, as UTC for queries.
  static DateTime todayStart([DateTime? now]) {
    final n = now ?? DateTime.now();
    return DateTime(n.year, n.month, n.day).toUtc();
  }

  /// Runs a write in the background and logs failures instead of throwing,
  /// so the UI never waits on the network.
  void bg(String what, Future<void> Function() write) {
    write().catchError((Object e) => debugPrint('OruvRepo $what failed: $e'));
  }

  // ---------------------------------------------------------------- profile

  Future<Map<String, dynamic>?> profile() async {
    final id = userId;
    if (id == null) return null;
    return await _db.from('profiles').select().eq('id', id).maybeSingle();
  }

  Future<void> updateProfile(Map<String, Object?> fields) async {
    final id = userId;
    if (id == null) return;
    await _db.from('profiles').upsert({'id': id, ...fields});
  }

  // ---------------------------------------------------------------- shields

  /// Turns the old app's focus schedules into shields, once per user (see
  /// supabase/migrations/20261221000000_convert_legacy_schedules.sql).
  /// Returns how many it made.
  Future<int> importLegacySchedules() async {
    if (userId == null) return 0;
    final v = await _db.rpc('import_legacy_schedules');
    return (v as num?)?.toInt() ?? 0;
  }

  Future<List<Map<String, dynamic>>> shields() async {
    final id = userId;
    if (id == null) return const [];
    return await _db.from('shields').select().eq('user_id', id).order('sort_order').order('created_at');
  }

  Future<void> upsertShield(Map<String, Object?> row) async {
    final id = userId;
    if (id == null) return;
    await _db.from('shields').upsert({...row, 'user_id': id});
  }

  Future<void> deleteShield(String shieldId) async {
    await _db.from('shields').delete().eq('id', shieldId);
  }

  // ---------------------------------------------------------------- sessions

  Future<void> insertSession(Map<String, Object?> row) async {
    final id = userId;
    if (id == null) return;
    await _db.from('shield_sessions').upsert({...row, 'user_id': id});
  }

  Future<void> updateSession(String sessionId, Map<String, Object?> fields) async {
    await _db.from('shield_sessions').update(fields).eq('id', sessionId);
  }

  /// Sessions that started today (local time), oldest first.
  Future<List<Map<String, dynamic>>> sessionsToday() async {
    final id = userId;
    if (id == null) return const [];
    return await _db
        .from('shield_sessions')
        .select()
        .eq('user_id', id)
        .gte('started_at', todayStart().toIso8601String())
        .order('started_at');
  }

  /// The running session, if the phone was mid-session when last closed.
  Future<Map<String, dynamic>?> runningSession() async {
    final id = userId;
    if (id == null) return null;
    return await _db
        .from('shield_sessions')
        .select()
        .eq('user_id', id)
        .eq('status', 'running')
        .maybeSingle();
  }

  Future<void> deleteToday() async {
    final id = userId;
    if (id == null) return;
    final since = todayStart().toIso8601String();
    await _db.from('shield_sessions').delete().eq('user_id', id).gte('started_at', since).neq('status', 'running');
    await _db.from('urges').delete().eq('user_id', id).gte('occurred_at', since);
  }

  // ---------------------------------------------------------------- urges

  Future<void> insertUrges(List<Map<String, Object?>> rows) async {
    final id = userId;
    if (id == null || rows.isEmpty) return;
    await _db
        .from('urges')
        .upsert([for (final r in rows) {...r, 'user_id': id}], onConflict: 'user_id,device_event_id', ignoreDuplicates: true);
  }

  Future<List<Map<String, dynamic>>> urgesToday() async {
    final id = userId;
    if (id == null) return const [];
    return await _db
        .from('urges')
        .select('app_token, outcome')
        .eq('user_id', id)
        .gte('occurred_at', todayStart().toIso8601String());
  }

  // ---------------------------------------------------------------- streak

  Future<int> streak() async {
    if (userId == null) return 0;
    final v = await _db.rpc('current_streak', params: {
      'p_offset_minutes': DateTime.now().timeZoneOffset.inMinutes,
    });
    return (v as num?)?.toInt() ?? 0;
  }

  // ---------------------------------------------------------------- challenges

  Future<List<Map<String, dynamic>>> activeChallenges() async {
    final id = userId;
    if (id == null) return const [];
    return await _db
        .from('challenge_runs')
        .select('id, challenge_id, started_on, status, created_at, challenge_days(day_number, done)')
        .eq('user_id', id)
        .eq('status', 'active');
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// [firstDay] is day 1's local date.
  Future<void> startChallenge(String runId, String challengeId, DateTime firstDay) async {
    final id = userId;
    if (id == null) return;
    await _db.from('challenge_runs').insert({
      'id': runId,
      'user_id': id,
      'challenge_id': challengeId,
      'started_on': _date(firstDay),
    });
  }

  Future<void> endChallenge(String runId, String status) async {
    await _db.from('challenge_runs').update({
      'status': status,
      'ended_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', runId);
  }

  Future<void> addChallengeDay(String runId, int dayNumber, bool done, DateTime date) async {
    final id = userId;
    if (id == null) return;
    await _db.from('challenge_days').upsert({
      'run_id': runId,
      'user_id': id,
      'day_number': dayNumber,
      'day_date': _date(date),
      'done': done,
    });
  }
}
