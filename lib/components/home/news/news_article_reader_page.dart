import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:oruv/components/home/models/news_article_model.dart';
import 'package:url_launcher/url_launcher.dart';

class NewsArticleReaderPage extends StatelessWidget {
  final NewsArticleModel article;

  const NewsArticleReaderPage({super.key, required this.article});

  static const Color _inkPrimary = Color(0xFF1B1B1D);
  static const Color _inkBody = Color(0xFF2E2B2D);
  static const Color _inkMuted = Color(0xFF7B767A);
  static const Color _borderColor = Color(0xFFECE8E4);
  static const Color _emerald = Color(0xFF1D6F58);
  static const Color _emeraldTint = Color(0xFFEEF6F3);

  Future<void> _openOriginalArticle(BuildContext context) async {
    final uri = Uri.tryParse(article.directUrl);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Original article link is unavailable.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open the original article link.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open the original article link.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final paragraphs = article.paragraphs;
    final hasValidUrl = article.directUrl.startsWith('http');

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: _inkPrimary,
            size: 20,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          article.displaySource,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.lora(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: _inkPrimary,
          ),
        ),
        centerTitle: true,
        actions: [
          if (hasValidUrl)
            IconButton(
              tooltip: 'Open original article',
              icon: const Icon(
                Icons.open_in_new_rounded,
                color: _inkPrimary,
                size: 21,
              ),
              onPressed: () => _openOriginalArticle(context),
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Metadata row
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _emeraldTint,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      article.displaySource,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: _emerald,
                      ),
                    ),
                  ),
                  Text(
                    '${article.relativeTimeLabel()} · ${article.estimatedReadTime}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: _inkMuted,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 18),

              // Headline
              Text(
                article.title,
                style: GoogleFonts.lora(
                  fontSize: 27,
                  fontWeight: FontWeight.w700,
                  height: 1.26,
                  color: _inkPrimary,
                ),
              ),

              const SizedBox(height: 20),

              const Divider(color: _borderColor, height: 1, thickness: 1),

              const SizedBox(height: 22),

              // Article body paragraphs
              if (paragraphs.isEmpty)
                const Text(
                  'No article content available.',
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.7,
                    color: _inkMuted,
                  ),
                )
              else
                ...paragraphs.map(
                  (paragraph) => Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Text(
                      paragraph,
                      style: const TextStyle(
                        fontSize: 16.5,
                        height: 1.72,
                        color: _inkBody,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ),

              if (hasValidUrl) ...[
                const SizedBox(height: 12),
                const Divider(color: _borderColor, height: 1, thickness: 1),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _openOriginalArticle(context),
                    icon: const Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: _emerald,
                    ),
                    label: Text(
                      'Read Original on ${article.displaySource}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: _emerald,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        vertical: 15,
                        horizontal: 18,
                      ),
                      side: const BorderSide(color: _emerald, width: 1.3),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
