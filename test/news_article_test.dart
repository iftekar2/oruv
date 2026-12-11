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
      final article = NewsArticleModel(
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
      final articles = [
        const NewsArticleModel(
          id: '1',
          title: 'Unread One',
          directUrl: 'https://example.com/1',
          content: 'Body 1',
        ),
        const NewsArticleModel(
          id: '2',
          title: 'Dismissed One',
          directUrl: 'https://example.com/2',
          content: 'Body 2',
        ),
        const NewsArticleModel(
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
}
