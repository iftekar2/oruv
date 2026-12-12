import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:oruv/components/home/models/news_article_model.dart';
import 'package:posthog_flutter/posthog_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum NewsSwipeAction {
  dismissed('dismissed'),
  liked('liked');

  final String value;
  const NewsSwipeAction(this.value);

  static NewsSwipeAction? fromValue(String? raw) {
    for (final action in values) {
      if (action.value == raw) return action;
    }
    return null;
  }
}

/// Represents an active daily 8:00 AM Eastern Time (`America/New_York`) briefing cycle.
class NewsBriefingCycle {
  /// NY calendar date string (`YYYY-MM-DD`) identifying the active 8:00 AM cycle.
  final String cycleKey;

  /// UTC instant when this cycle began (`08:00:00` Eastern on [cycleKey]).
  final DateTime cycleStartUtc;

  /// UTC instant when the next cycle begins (`08:00:00` Eastern on the next day).
  final DateTime nextResetUtc;

  /// Start of the scrape timestamp window (`04:00:00` Eastern on [cycleKey])
  /// that captures the morning 8:00 AM scrape batch while excluding yesterday's rows.
  final DateTime batchWindowStartUtc;

  /// End of the scrape timestamp window (`04:00:00` Eastern on the next day)
  /// so an early pre-8AM scrape for tomorrow stays hidden until 8:00 AM Eastern.
  final DateTime batchWindowEndUtc;

  const NewsBriefingCycle({
    required this.cycleKey,
    required this.cycleStartUtc,
    required this.nextResetUtc,
    required this.batchWindowStartUtc,
    required this.batchWindowEndUtc,
  });
}

class NewsFeedResult {
  final List<NewsArticleModel> unread;
  final List<NewsArticleModel> saved;
  final int totalFetched;
  final String cycleKey;
  final DateTime nextResetUtc;

  const NewsFeedResult({
    required this.unread,
    required this.saved,
    required this.totalFetched,
    required this.cycleKey,
    required this.nextResetUtc,
  });
}

class NewsService {
  static const String _prefsKeyPrefix = 'oruv_news_interactions_';
  static const int dailyBatchLimit = 10;

  /// In-memory cache of the active user's interactions for [_cachedCycleKey].
  static String? _cachedUserId;
  static String? _cachedCycleKey;
  static final Map<String, NewsSwipeAction> _cachedInteractions = {};

  static String? _currentUserId() {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  /// Clears in-memory interaction caches on sign-out or account switch.
  static void resetLocalCaches() {
    _cachedUserId = null;
    _cachedCycleKey = null;
    _cachedInteractions.clear();
  }

  /// Returns `true` if [utc] falls within US Daylight Saving Time for
  /// `America/New_York` (2nd Sunday in March 07:00 UTC .. 1st Sunday in Nov 06:00 UTC).
  static bool isEasternDst(DateTime utc) {
    final year = utc.year;
    final march1 = DateTime.utc(year, 3, 1);
    final firstSundayMarch = 1 + ((7 - march1.weekday) % 7);
    final secondSundayMarch = firstSundayMarch + 7;
    final dstStartUtc = DateTime.utc(year, 3, secondSundayMarch, 7);

    final nov1 = DateTime.utc(year, 11, 1);
    final firstSundayNov = 1 + ((7 - nov1.weekday) % 7);
    final dstEndUtc = DateTime.utc(year, 11, firstSundayNov, 6);

    return !utc.isBefore(dstStartUtc) && utc.isBefore(dstEndUtc);
  }

  /// Converts a New York wall-clock date/hour (outside the 1–2 AM transition hour)
  /// to its exact UTC [DateTime].
  static DateTime _easternWallClockToUtc(
    int year,
    int month,
    int day,
    int hour, [
    int minute = 0,
  ]) {
    final estCandidateUtc = DateTime.utc(year, month, day, hour + 5, minute);
    if (isEasternDst(estCandidateUtc)) {
      return DateTime.utc(year, month, day, hour + 4, minute);
    }
    return estCandidateUtc;
  }

  /// Computes the active 8:00 AM Eastern Time (`America/New_York`) briefing cycle.
  /// Every morning at 8:00 AM Eastern, the cycle rolls over to a fresh key and window.
  static NewsBriefingCycle currentBriefingCycle({DateTime? now}) {
    final nowUtc = (now ?? DateTime.now()).toUtc();
    final offsetHours = isEasternDst(nowUtc) ? -4 : -5;
    final nyWall = nowUtc.add(Duration(hours: offsetHours));

    // Before 8:00 AM Eastern, the active briefing is still yesterday's 8:00 AM cycle.
    final activeNyDate = nyWall.hour < 8
        ? DateTime.utc(nyWall.year, nyWall.month, nyWall.day - 1)
        : DateTime.utc(nyWall.year, nyWall.month, nyWall.day);
    final nextNyDate = DateTime.utc(
      activeNyDate.year,
      activeNyDate.month,
      activeNyDate.day + 1,
    );

    final cycleKey =
        '${activeNyDate.year.toString().padLeft(4, '0')}-'
        '${activeNyDate.month.toString().padLeft(2, '0')}-'
        '${activeNyDate.day.toString().padLeft(2, '0')}';

    return NewsBriefingCycle(
      cycleKey: cycleKey,
      cycleStartUtc: _easternWallClockToUtc(
        activeNyDate.year,
        activeNyDate.month,
        activeNyDate.day,
        8,
      ),
      nextResetUtc: _easternWallClockToUtc(
        nextNyDate.year,
        nextNyDate.month,
        nextNyDate.day,
        8,
      ),
      batchWindowStartUtc: _easternWallClockToUtc(
        activeNyDate.year,
        activeNyDate.month,
        activeNyDate.day,
        4,
      ),
      batchWindowEndUtc: _easternWallClockToUtc(
        nextNyDate.year,
        nextNyDate.month,
        nextNyDate.day,
        4,
      ),
    );
  }

  static Future<Map<String, NewsSwipeAction>> _loadLocalInteractions(
    String userId,
    String cycleKey,
  ) async {
    if (_cachedUserId == userId &&
        _cachedCycleKey == cycleKey &&
        _cachedInteractions.isNotEmpty) {
      return Map<String, NewsSwipeAction>.from(_cachedInteractions);
    }

    final result = <String, NewsSwipeAction>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefsKeyPrefix$userId');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic> &&
            decoded['cycleKey'] == cycleKey &&
            decoded['items'] is Map<String, dynamic>) {
          final items = decoded['items'] as Map<String, dynamic>;
          for (final entry in items.entries) {
            final action = NewsSwipeAction.fromValue(entry.value?.toString());
            if (action != null) {
              result[entry.key] = action;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('NewsService._loadLocalInteractions note: $e');
    }

    _cachedUserId = userId;
    _cachedCycleKey = cycleKey;
    _cachedInteractions
      ..clear()
      ..addAll(result);
    return result;
  }

  static Future<void> _saveLocalInteractions(
    String userId,
    String cycleKey,
    Map<String, NewsSwipeAction> interactions,
  ) async {
    _cachedUserId = userId;
    _cachedCycleKey = cycleKey;
    _cachedInteractions
      ..clear()
      ..addAll(interactions);

    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode({
        'cycleKey': cycleKey,
        'items': interactions.map((key, value) => MapEntry(key, value.value)),
      });
      await prefs.setString('$_prefsKeyPrefix$userId', encoded);
    } catch (e) {
      debugPrint('NewsService._saveLocalInteractions note: $e');
    }
  }

  /// Splits fetched articles into unread (deck) and saved (liked) lists using
  /// the user's recorded swipe interactions for the active 8:00 AM cycle.
  static NewsFeedResult partitionArticles({
    required List<NewsArticleModel> articles,
    required Map<String, NewsSwipeAction> interactions,
    String cycleKey = '',
    DateTime? nextResetUtc,
  }) {
    final unread = <NewsArticleModel>[];
    final saved = <NewsArticleModel>[];

    for (final article in articles) {
      final action = interactions[article.id];
      if (action == NewsSwipeAction.dismissed) {
        continue;
      } else if (action == NewsSwipeAction.liked) {
        saved.add(article);
      } else {
        unread.add(article);
      }
    }

    return NewsFeedResult(
      unread: unread,
      saved: saved,
      totalFetched: articles.length,
      cycleKey: cycleKey,
      nextResetUtc:
          nextResetUtc ?? DateTime.now().toUtc().add(const Duration(hours: 24)),
    );
  }

  /// Loads today's 8:00 AM Eastern batch of scraped articles from `public.news_articles`
  /// and scopes both unread and saved lists strictly to the current 8:00 AM cycle.
  static Future<NewsFeedResult> fetchFeed({
    int limit = dailyBatchLimit,
    DateTime? now,
  }) async {
    final cycle = currentBriefingCycle(now: now);
    final client = Supabase.instance.client;
    final userId = _currentUserId();
    if (userId == null) {
      return NewsFeedResult(
        unread: const [],
        saved: const [],
        totalFetched: 0,
        cycleKey: cycle.cycleKey,
        nextResetUtc: cycle.nextResetUtc,
      );
    }

    final localInteractions = await _loadLocalInteractions(
      userId,
      cycle.cycleKey,
    );
    final mergedInteractions = Map<String, NewsSwipeAction>.from(
      localInteractions,
    );

    // Fetch remote per-user interactions recorded during the active 8:00 AM cycle.
    try {
      final interactionRows = await client
          .from('user_news_interactions')
          .select('article_id, action, created_at')
          .eq('user_id', userId)
          .gte('created_at', cycle.cycleStartUtc.toIso8601String())
          .timeout(const Duration(seconds: 6));

      for (final row in interactionRows) {
        final map = Map<String, dynamic>.from(row as Map);
        final articleId = (map['article_id'] ?? '').toString();
        final action = NewsSwipeAction.fromValue(map['action']?.toString());
        if (articleId.isNotEmpty && action != null) {
          mergedInteractions[articleId] = action;
        }
      }
      await _saveLocalInteractions(userId, cycle.cycleKey, mergedInteractions);
    } catch (e) {
      debugPrint('user_news_interactions select note: $e');
    }

    // Fetch only the articles scraped for the active 8:00 AM Eastern cycle.
    final rows = await client
        .from('news_articles')
        .select()
        .gte('created_at', cycle.batchWindowStartUtc.toIso8601String())
        .lt('created_at', cycle.batchWindowEndUtc.toIso8601String())
        .order('created_at', ascending: false)
        .limit(limit)
        .timeout(const Duration(seconds: 8));

    final articles = rows
        .map<NewsArticleModel>(
          (row) => NewsArticleModel.fromMap(
            Map<String, dynamic>.from(row as Map),
          ),
        )
        .where((a) => a.id.isNotEmpty && a.title.isNotEmpty)
        .toList();

    return partitionArticles(
      articles: articles,
      interactions: mergedInteractions,
      cycleKey: cycle.cycleKey,
      nextResetUtc: cycle.nextResetUtc,
    );
  }

  /// Persists a user's swipe action locally (for the current 8:00 AM cycle)
  /// and in Supabase `user_news_interactions`.
  static Future<void> recordSwipe({
    required NewsArticleModel article,
    required NewsSwipeAction action,
  }) async {
    final userId = _currentUserId();
    if (userId == null) return;

    final cycle = currentBriefingCycle();
    final interactions = await _loadLocalInteractions(userId, cycle.cycleKey);
    interactions[article.id] = action;
    await _saveLocalInteractions(userId, cycle.cycleKey, interactions);

    try {
      Posthog().capture(
        eventName: action == NewsSwipeAction.liked
            ? 'news_article_swiped_right'
            : 'news_article_swiped_left',
        properties: {
          'article_id': article.id,
          'source': article.displaySource,
          'cycle_key': cycle.cycleKey,
        },
      );
    } catch (_) {}

    try {
      await Supabase.instance.client
          .from('user_news_interactions')
          .upsert(
            {
              'user_id': userId,
              'article_id': article.id,
              'action': action.value,
              'created_at': DateTime.now().toUtc().toIso8601String(),
            },
            onConflict: 'user_id,article_id',
          )
          .timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('user_news_interactions upsert note: $e');
    }
  }

  /// Removes a previous swipe interaction.
  static Future<void> undoSwipe(String articleId) async {
    final userId = _currentUserId();
    if (userId == null) return;

    final cycle = currentBriefingCycle();
    final interactions = await _loadLocalInteractions(userId, cycle.cycleKey);
    interactions.remove(articleId);
    await _saveLocalInteractions(userId, cycle.cycleKey, interactions);

    try {
      await Supabase.instance.client
          .from('user_news_interactions')
          .delete()
          .eq('user_id', userId)
          .eq('article_id', articleId)
          .timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('user_news_interactions delete note: $e');
    }
  }
}
