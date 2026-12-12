import 'package:flutter_test/flutter_test.dart';
import 'package:oruv/components/home/models/news_article_model.dart';
import 'package:oruv/services/news_service.dart';

void main() {
  group('NewsArticleModel', () {
    test('uses explicit summary when present', () {
      final article = NewsArticleModel.fromMap({
        'id': 'a1',
        'title': 'Focus Habits Study',
        'source': 'Oruv Journal',
        'published_date': '2026-12-11T10:00:00Z',
        'direct_url': 'https://example.com/focus-habits',
        'summary': 'Short curated summary from the scraper.',
        'content': 'A much longer article body that spans multiple paragraphs.',
      });

      expect(article.displaySummary, 'Short curated summary from the scraper.');
      expect(article.displaySource, 'Oruv Journal');
    });

    test('falls back to clean content excerpt when summary is missing', () {
      const content =
          'Deep work requires uninterrupted blocks of time away from notifications. '
          'Recent cognitive research shows that even a brief phone check can cost twenty minutes of focus. '
          'Teams that adopt daily focus anchors report higher satisfaction and lower burnout.';

      final article = NewsArticleModel.fromMap({
        'id': 'a2',
        'title': 'Why Focus Anchors Matter',
        'direct_url': 'https://www.techdaily.example/article/1',
        'content': content,
      });

      expect(article.displaySource, 'techdaily.example');
      expect(article.displaySummary.length, lessThanOrEqualTo(221));
      expect(
        article.displaySummary.endsWith('.') ||
            article.displaySummary.endsWith('…'),
        isTrue,
      );
    });

    test('splits multi-paragraph content cleanly', () {
      const article = NewsArticleModel(
        id: 'a3',
        title: 'Paragraph Test',
        directUrl: 'https://example.com/p',
        content: 'First paragraph here.\n\nSecond paragraph here.\n\nThird.',
      );

      expect(article.paragraphs, [
        'First paragraph here.',
        'Second paragraph here.',
        'Third.',
      ]);
    });

    test('formats relative time labels accurately', () {
      final now = DateTime(2026, 12, 11, 14, 0);
      final recent = NewsArticleModel(
        id: 'a4',
        title: 'Recent',
        directUrl: 'https://example.com/r',
        content: 'Body',
        publishedDate: DateTime(2026, 12, 11, 11, 0),
      );
      final yesterday = NewsArticleModel(
        id: 'a5',
        title: 'Yesterday',
        directUrl: 'https://example.com/y',
        content: 'Body',
        publishedDate: DateTime(2026, 12, 10, 18, 0),
      );

      expect(recent.relativeTimeLabel(now: now), '3h ago');
      expect(yesterday.relativeTimeLabel(now: now), 'Yesterday');
    });
  });

  group('NewsService.partitionArticles', () {
    test('excludes dismissed articles and separates liked articles', () {
      const articles = [
        NewsArticleModel(
          id: '1',
          title: 'Unread One',
          directUrl: 'https://example.com/1',
          content: 'Body 1',
        ),
        NewsArticleModel(
          id: '2',
          title: 'Dismissed One',
          directUrl: 'https://example.com/2',
          content: 'Body 2',
        ),
        NewsArticleModel(
          id: '3',
          title: 'Liked One',
          directUrl: 'https://example.com/3',
          content: 'Body 3',
        ),
      ];

      final result = NewsService.partitionArticles(
        articles: articles,
        interactions: const {
          '2': NewsSwipeAction.dismissed,
          '3': NewsSwipeAction.liked,
        },
      );

      expect(result.unread.map((a) => a.id).toList(), ['1']);
      expect(result.saved.map((a) => a.id).toList(), ['3']);
      expect(result.totalFetched, 3);
    });
  });

  group('NewsService.currentBriefingCycle (8:00 AM Eastern reset)', () {
    test('stays on previous day cycle before 8:00 AM EST (winter)', () {
      // Dec 12, 2026 at 7:59 AM EST == 12:59 UTC
      final pre8AmEst = DateTime.utc(2026, 12, 12, 12, 59);
      final cycle = NewsService.currentBriefingCycle(now: pre8AmEst);

      expect(cycle.cycleKey, '2026-12-11');
      expect(cycle.cycleStartUtc, DateTime.utc(2026, 12, 11, 13, 0));
      expect(cycle.nextResetUtc, DateTime.utc(2026, 12, 12, 13, 0));
    });

    test('rolls over at 8:00 AM EST sharp (winter)', () {
      // Dec 12, 2026 at 8:00 AM EST == 13:00 UTC
      final at8AmEst = DateTime.utc(2026, 12, 12, 13, 0);
      final cycle = NewsService.currentBriefingCycle(now: at8AmEst);

      expect(cycle.cycleKey, '2026-12-12');
      expect(cycle.cycleStartUtc, DateTime.utc(2026, 12, 12, 13, 0));
      expect(cycle.nextResetUtc, DateTime.utc(2026, 12, 13, 13, 0));
      expect(cycle.batchWindowStartUtc, DateTime.utc(2026, 12, 12, 9, 0));
      expect(cycle.batchWindowEndUtc, DateTime.utc(2026, 12, 13, 9, 0));
    });

    test('handles EDT (UTC-4) during summer Daylight Saving Time', () {
      // Jul 15, 2026 at 8:00 AM EDT == 12:00 UTC
      final at8AmEdt = DateTime.utc(2026, 7, 15, 12, 0);
      final cycle = NewsService.currentBriefingCycle(now: at8AmEdt);

      expect(cycle.cycleKey, '2026-07-15');
      expect(cycle.cycleStartUtc, DateTime.utc(2026, 7, 15, 12, 0));
      expect(cycle.nextResetUtc, DateTime.utc(2026, 7, 16, 12, 0));
    });
  });
}
