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

class NewsFeedResult {
  final List<NewsArticleModel> unread;
  final List<NewsArticleModel> saved;
  final int totalFetched;

  const NewsFeedResult({
    required this.unread,
    required this.saved,
    required this.totalFetched,
  });
}

class NewsService {
  static const String _prefsKeyPrefix = 'oruv_news_interactions_';

  /// In-memory cache of the active user's interactions: articleId -> action.
  static String? _cachedUserId;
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
    _cachedInteractions.clear();
  }

  static Future<Map<String, NewsSwipeAction>> _loadLocalInteractions(
    String userId,
  ) async {
    if (_cachedUserId == userId && _cachedInteractions.isNotEmpty) {
      return Map<String, NewsSwipeAction>.from(_cachedInteractions);
    }

    final result = <String, NewsSwipeAction>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefsKeyPrefix$userId');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          for (final entry in decoded.entries) {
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
    _cachedInteractions
      ..clear()
      ..addAll(result);
    return result;
  }

  static Future<void> _saveLocalInteractions(
    String userId,
    Map<String, NewsSwipeAction> interactions,
  ) async {
    _cachedUserId = userId;
    _cachedInteractions
      ..clear()
      ..addAll(interactions);

    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(
        interactions.map((key, value) => MapEntry(key, value.value)),
      );
      await prefs.setString('$_prefsKeyPrefix$userId', encoded);
    } catch (e) {
      debugPrint('NewsService._saveLocalInteractions note: $e');
    }
  }

  /// Splits fetched articles into unread (deck) and saved (liked) lists using
  /// the user's recorded swipe interactions.
  static NewsFeedResult partitionArticles({
    required List<NewsArticleModel> articles,
    required Map<String, NewsSwipeAction> interactions,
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
    );
  }

  /// Loads recent articles from `public.news_articles` and filters them against
  /// the user's swipe history in `public.user_news_interactions` (plus local cache).
  static Future<NewsFeedResult> fetchFeed({int limit = 30}) async {
    final client = Supabase.instance.client;
    final userId = _currentUserId();
    if (userId == null) {
      return const NewsFeedResult(unread: [], saved: [], totalFetched: 0);
    }

    final localInteractions = await _loadLocalInteractions(userId);
    final mergedInteractions = Map<String, NewsSwipeAction>.from(
      localInteractions,
    );

    // Fetch remote per-user interactions (gracefully falls back to local cache
    // if the table has not been migrated yet or network is spotty).
    try {
      final interactionRows = await client
          .from('user_news_interactions')
          .select('article_id, action')
          .eq('user_id', userId)
          .timeout(const Duration(seconds: 6));

      for (final row in interactionRows) {
        final map = Map<String, dynamic>.from(row as Map);
        final articleId = (map['article_id'] ?? '').toString();
        final action = NewsSwipeAction.fromValue(map['action']?.toString());
        if (articleId.isNotEmpty && action != null) {
          mergedInteractions[articleId] = action;
        }
      }
      await _saveLocalInteractions(userId, mergedInteractions);
    } catch (e) {
      debugPrint('user_news_interactions select note: $e');
    }

    // Fetch latest articles ordered by published_date desc, then created_at desc.
    final rows = await client
        .from('news_articles')
        .select()
        .order('published_date', ascending: false, nullsFirst: false)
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
    );
  }

  /// Persists a user's swipe action locally and in Supabase `user_news_interactions`.
  static Future<void> recordSwipe({
    required NewsArticleModel article,
    required NewsSwipeAction action,
  }) async {
    final userId = _currentUserId();
    if (userId == null) return;

    final interactions = await _loadLocalInteractions(userId);
    interactions[article.id] = action;
    await _saveLocalInteractions(userId, interactions);

    try {
      Posthog().capture(
        eventName: action == NewsSwipeAction.liked
            ? 'news_article_swiped_right'
            : 'news_article_swiped_left',
        properties: {
          'article_id': article.id,
          'source': article.displaySource,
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
            },
            onConflict: 'user_id,article_id',
          )
          .timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('user_news_interactions upsert note: $e');
    }
  }

  /// Removes a previous swipe interaction (used for Undo).
  static Future<void> undoSwipe(String articleId) async {
    final userId = _currentUserId();
    if (userId == null) return;

    final interactions = await _loadLocalInteractions(userId);
    interactions.remove(articleId);
    await _saveLocalInteractions(userId, interactions);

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
