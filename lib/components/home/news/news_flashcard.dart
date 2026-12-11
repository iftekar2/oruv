import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:oruv/components/home/models/news_article_model.dart';

class NewsFlashcard extends StatelessWidget {
  final NewsArticleModel article;

  /// Normalized horizontal drag progress in [-1.0, 1.0].
  /// Negative values indicate swiping left (skip); positive values indicate swiping right (read).
  final double swipeProgress;
  final bool isInteractive;

  const NewsFlashcard({
    super.key,
    required this.article,
    this.swipeProgress = 0.0,
    this.isInteractive = true,
  });

  static const Color _inkPrimary = Color(0xFF1B1B1D);
  static const Color _inkSecondary = Color(0xFF5D595C);
  static const Color _inkMuted = Color(0xFF8B868A);
  static const Color _borderColor = Color(0xFFE9E4DF);
  static const Color _emerald = Color(0xFF1D6F58);
  static const Color _emeraldTint = Color(0xFFEEF6F3);
  static const Color _skipColor = Color(0xFFC84B31);

  @override
  Widget build(BuildContext context) {
    final readOpacity = swipeProgress > 0
        ? (swipeProgress.abs() * 1.35).clamp(0.0, 1.0)
        : 0.0;
    final skipOpacity = swipeProgress < 0
        ? (swipeProgress.abs() * 1.35).clamp(0.0, 1.0)
        : 0.0;

    final Color dynamicBorder = readOpacity > 0.08
        ? Color.lerp(_borderColor, _emerald, readOpacity * 0.75)!
        : skipOpacity > 0.08
        ? Color.lerp(_borderColor, _skipColor, skipOpacity * 0.75)!
        : _borderColor;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: dynamicBorder, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1B1B1D).withValues(alpha: 0.06),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(27),
        child: Stack(
          children: [
            // Subtle warm top accent band
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 5,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF1D6F58), Color(0xFF3E947B)],
                  ),
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Metadata row: Source pill + relative date + read time
                  Row(
                    children: [
                      Flexible(
                        child: Container(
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
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: _emerald,
                              letterSpacing: 0.1,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${article.relativeTimeLabel()} · ${article.estimatedReadTime}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: _inkMuted,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // Editorial headline
                  Text(
                    article.title,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.lora(
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      height: 1.28,
                      color: _inkPrimary,
                    ),
                  ),

                  const SizedBox(height: 16),

                  Container(
                    height: 1,
                    width: 44,
                    color: const Color(0xFFE5DFD9),
                  ),

                  const SizedBox(height: 16),

                  // Short summary body
                  Expanded(
                    child: Text(
                      article.displaySummary,
                      maxLines: 8,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        height: 1.6,
                        color: _inkSecondary,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Subtle swipe hint footer
                  if (isInteractive)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF8F6),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFF0EBE6),
                          width: 1,
                        ),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.arrow_back_rounded,
                                size: 15,
                                color: _inkMuted,
                              ),
                              SizedBox(width: 5),
                              Text(
                                'Swipe left to skip',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: _inkMuted,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Swipe right to read',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _emerald,
                                ),
                              ),
                              SizedBox(width: 5),
                              Icon(
                                Icons.arrow_forward_rounded,
                                size: 15,
                                color: _emerald,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            // "READ" stamp overlay when dragging right
            if (readOpacity > 0.04)
              Positioned(
                top: 26,
                left: 22,
                child: Opacity(
                  opacity: readOpacity,
                  child: Transform.rotate(
                    angle: -0.18,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _emerald.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.menu_book_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'READ',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // "SKIP" stamp overlay when dragging left
            if (skipOpacity > 0.04)
              Positioned(
                top: 26,
                right: 22,
                child: Opacity(
                  opacity: skipOpacity,
                  child: Transform.rotate(
                    angle: 0.18,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _skipColor.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'SKIP',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
