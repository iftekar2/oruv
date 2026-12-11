class NewsArticleModel {
  final String id;
  final String title;
  final String? source;
  final DateTime? publishedDate;
  final String directUrl;
  final String content;
  final String? summary;
  final DateTime? createdAt;

  const NewsArticleModel({
    required this.id,
    required this.title,
    this.source,
    this.publishedDate,
    required this.directUrl,
    required this.content,
    this.summary,
    this.createdAt,
  });

  factory NewsArticleModel.fromMap(Map<String, dynamic> map) {
    DateTime? parseDate(dynamic raw) {
      if (raw == null) return null;
      if (raw is DateTime) return raw.toLocal();
      final str = raw.toString().trim();
      if (str.isEmpty) return null;
      return DateTime.tryParse(str)?.toLocal();
    }

    return NewsArticleModel(
      id: (map['id'] ?? '').toString(),
      title: (map['title'] ?? '').toString().trim(),
      source: map['source']?.toString().trim(),
      publishedDate: parseDate(map['published_date']),
      directUrl: (map['direct_url'] ?? '').toString().trim(),
      content: (map['content'] ?? '').toString().trim(),
      summary: map['summary']?.toString().trim(),
      createdAt: parseDate(map['created_at']),
    );
  }

  /// Clean source label, falling back to the article URL's host if `source` is empty.
  String get displaySource {
    final trimmed = source?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return trimmed;
    }
    final uri = Uri.tryParse(directUrl);
    final host = uri?.host.trim() ?? '';
    if (host.isNotEmpty) {
      return host.startsWith('www.') ? host.substring(4) : host;
    }
    return 'Oruv Briefing';
  }

  /// Short summary for the flashcard: uses the DB `summary` column when present,
  /// otherwise extracts a clean excerpt from `content`.
  String get displaySummary {
    final explicit = summary?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return _normalizeWhitespace(explicit);
    }
    return buildSummaryExcerpt(content);
  }

  static String _normalizeWhitespace(String text) {
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Extracts a readable 2–3 sentence or ~220-character preview from full article text.
  static String buildSummaryExcerpt(String rawContent, {int maxChars = 220}) {
    final normalized = _normalizeWhitespace(rawContent);
    if (normalized.isEmpty) return '';
    if (normalized.length <= maxChars) return normalized;

    final slice = normalized.substring(0, maxChars);

    // Prefer ending cleanly at a sentence boundary if one appears after 90 chars.
    final sentenceMatches = RegExp(r'[.!?](?:\s|$)').allMatches(slice).toList();
    for (final match in sentenceMatches.reversed) {
      if (match.end >= 90) {
        return slice.substring(0, match.start + 1).trim();
      }
    }

    // Otherwise trim at the last word boundary and add an ellipsis.
    final lastSpace = slice.lastIndexOf(' ');
    final cutoff = lastSpace > 60 ? lastSpace : maxChars;
    final trimmed = slice
        .substring(0, cutoff)
        .replaceAll(RegExp(r'[,;:\-]+$'), '')
        .trim();
    return '$trimmed…';
  }

  /// Estimated reading time based on 220 words per minute.
  String get estimatedReadTime {
    final words = content
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    final minutes = (words / 220).ceil().clamp(1, 60);
    return '$minutes min read';
  }

  /// Human-friendly relative timestamp for cards and the reader header.
  String relativeTimeLabel({DateTime? now}) {
    final timestamp = publishedDate ?? createdAt;
    if (timestamp == null) return 'Today';

    final current = now ?? DateTime.now();
    final diff = current.difference(timestamp);

    if (diff.isNegative || diff.inMinutes < 1) {
      return 'Just now';
    }
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m ago';
    }
    if (diff.inHours < 24 && current.day == timestamp.day) {
      return '${diff.inHours}h ago';
    }
    final yesterday = current.subtract(const Duration(days: 1));
    if (timestamp.year == yesterday.year &&
        timestamp.month == yesterday.month &&
        timestamp.day == yesterday.day) {
      return 'Yesterday';
    }

    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[timestamp.month - 1]} ${timestamp.day}';
  }

  /// Splits `content` into clean paragraphs for the full article reader.
  List<String> get paragraphs {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return const [];

    final doubleSplit = trimmed
        .split(RegExp(r'\r?\n\s*\r?\n+'))
        .map((p) => p.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((p) => p.isNotEmpty)
        .toList();

    if (doubleSplit.length > 1) return doubleSplit;

    final singleSplit = trimmed
        .split(RegExp(r'\r?\n+'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();

    return singleSplit.isNotEmpty ? singleSplit : [trimmed];
  }
}
