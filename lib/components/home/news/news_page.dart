import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:oruv/components/home/models/news_article_model.dart';
import 'package:oruv/components/home/news/news_article_reader_page.dart';
import 'package:oruv/components/home/news/news_flashcard.dart';
import 'package:oruv/services/news_service.dart';

class NewsPage extends StatefulWidget {
  const NewsPage({super.key});

  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage>
    with SingleTickerProviderStateMixin {
  static const Color _inkPrimary = Color(0xFF1B1B1D);
  static const Color _inkSecondary = Color(0xFF6E6A6E);
  static const Color _borderColor = Color(0xFFECE8E4);
  static const Color _emerald = Color(0xFF1D6F58);
  static const Color _emeraldTint = Color(0xFFEEF6F3);
  static const Color _skipColor = Color(0xFFC84B31);

  List<NewsArticleModel> _deck = [];
  List<NewsArticleModel> _savedArticles = [];
  final List<NewsArticleModel> _dismissedHistory = [];

  bool _isLoading = true;
  String? _errorMessage;

  // Drag & fling animation state
  Offset _dragOffset = Offset.zero;
  bool _hasTriggeredThresholdHaptic = false;
  bool _isAnimatingOut = false;

  late final AnimationController _cardAnimController;
  Animation<Offset>? _offsetAnimation;
  VoidCallback? _pendingExitComplete;

  @override
  void initState() {
    super.initState();
    _cardAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
        final anim = _offsetAnimation;
        if (anim != null && mounted) {
          setState(() {
            _dragOffset = anim.value;
          });
        }
      });

    _cardAnimController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        final callback = _pendingExitComplete;
        _pendingExitComplete = null;
        if (callback != null) {
          callback();
        }
      }
    });

    _loadNews();
  }

  @override
  void dispose() {
    _cardAnimController.dispose();
    super.dispose();
  }

  Future<void> _loadNews() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final result = await NewsService.fetchFeed();
      if (!mounted) return;
      setState(() {
        _deck = List<NewsArticleModel>.from(result.unread);
        _savedArticles = List<NewsArticleModel>.from(result.saved);
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('NewsPage._loadNews error: $e');
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage =
            'Could not load today\'s articles. Please check your connection and try again.';
      });
    }
  }

  void _onPanStart(DragStartDetails details) {
    if (_isAnimatingOut || _deck.isEmpty) return;
    _cardAnimController.stop();
    _pendingExitComplete = null;
    _hasTriggeredThresholdHaptic = false;
  }

  void _onPanUpdate(DragUpdateDetails details, double cardWidth) {
    if (_isAnimatingOut || _deck.isEmpty) return;
    final nextOffset = _dragOffset + details.delta;
    final threshold = cardWidth * 0.28;
    final crossed = nextOffset.dx.abs() >= threshold;

    if (crossed && !_hasTriggeredThresholdHaptic) {
      HapticFeedback.selectionClick();
      _hasTriggeredThresholdHaptic = true;
    } else if (!crossed && _hasTriggeredThresholdHaptic) {
      _hasTriggeredThresholdHaptic = false;
    }

    setState(() {
      _dragOffset = nextOffset;
    });
  }

  void _onPanEnd(DragEndDetails details, double cardWidth) {
    if (_isAnimatingOut || _deck.isEmpty) return;
    final velocityX = details.velocity.pixelsPerSecond.dx;
    final threshold = cardWidth * 0.28;

    if (_dragOffset.dx > threshold || velocityX > 650) {
      _animateSwipeOut(isRight: true, cardWidth: cardWidth);
    } else if (_dragOffset.dx < -threshold || velocityX < -650) {
      _animateSwipeOut(isRight: false, cardWidth: cardWidth);
    } else {
      _animateSpringBack();
    }
  }

  void _animateSpringBack() {
    _offsetAnimation = Tween<Offset>(
      begin: _dragOffset,
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _cardAnimController, curve: Curves.easeOutBack),
    );
    _pendingExitComplete = null;
    _cardAnimController
      ..duration = const Duration(milliseconds: 260)
      ..forward(from: 0);
  }

  void _animateSwipeOut({required bool isRight, required double cardWidth}) {
    if (_isAnimatingOut || _deck.isEmpty) return;
    _isAnimatingOut = true;
    HapticFeedback.lightImpact();

    final targetX = (isRight ? 1 : -1) * (cardWidth * 1.45);
    final targetY = _dragOffset.dy + 30;

    _offsetAnimation = Tween<Offset>(
      begin: _dragOffset,
      end: Offset(targetX, targetY),
    ).animate(
      CurvedAnimation(parent: _cardAnimController, curve: Curves.easeOutCubic),
    );

    final swipedArticle = _deck.first;
    _pendingExitComplete = () {
      if (!mounted) return;
      setState(() {
        if (_deck.isNotEmpty && _deck.first.id == swipedArticle.id) {
          _deck.removeAt(0);
        }
        if (isRight) {
          _savedArticles.removeWhere((a) => a.id == swipedArticle.id);
          _savedArticles.insert(0, swipedArticle);
        } else {
          _dismissedHistory.add(swipedArticle);
        }
        _dragOffset = Offset.zero;
        _isAnimatingOut = false;
      });

      NewsService.recordSwipe(
        article: swipedArticle,
        action: isRight ? NewsSwipeAction.liked : NewsSwipeAction.dismissed,
      );

      if (isRight) {
        _openArticleReader(swipedArticle);
      }
    };

    _cardAnimController
      ..duration = const Duration(milliseconds: 230)
      ..forward(from: 0);
  }

  Future<void> _handleUndo() async {
    if (_isAnimatingOut || _dismissedHistory.isEmpty) return;
    HapticFeedback.selectionClick();
    final restored = _dismissedHistory.removeLast();
    setState(() {
      _deck.insert(0, restored);
      _dragOffset = Offset.zero;
    });
    await NewsService.undoSwipe(restored.id);
  }

  void _openArticleReader(NewsArticleModel article) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NewsArticleReaderPage(article: article),
      ),
    );
  }

  void _openSavedArticlesSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.88,
          expand: false,
          builder: (_, scrollController) {
            return Column(
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFDDD8D3),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 12),
                  child: Row(
                    children: [
                      Text(
                        'Saved Articles',
                        style: GoogleFonts.lora(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          color: _inkPrimary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${_savedArticles.length}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(color: _borderColor, height: 1),
                Expanded(
                  child: _savedArticles.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(28),
                            child: Text(
                              'Articles you swipe right on will appear here so you can re-read them anytime.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14.5,
                                height: 1.5,
                                color: _inkSecondary,
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollController,
                          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                          itemCount: _savedArticles.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, index) {
                            final article = _savedArticles[index];
                            return InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                _openArticleReader(article);
                              },
                              child: Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFAF8F6),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: _borderColor,
                                    width: 1,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          article.displaySource,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: _emerald,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          article.relativeTimeLabel(),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: _inkSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      article.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.lora(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: _inkPrimary,
                                        height: 1.3,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(),
          const SizedBox(height: 14),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: _emerald),
                  )
                : _errorMessage != null
                ? _buildErrorState()
                : _deck.isEmpty
                ? _buildEmptyState()
                : _buildDeckAndControls(),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final remainingCount = _deck.length;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Daily Briefing',
                style: GoogleFonts.lora(
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                  color: _inkPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _isLoading
                    ? 'Loading today\'s stories...'
                    : remainingCount == 0
                    ? 'All caught up'
                    : '$remainingCount ${remainingCount == 1 ? 'article' : 'articles'} left to review',
                style: const TextStyle(
                  fontSize: 13.5,
                  color: _inkSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        InkWell(
          onTap: _openSavedArticlesSheet,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _emeraldTint,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.bookmarks_outlined,
                  size: 17,
                  color: _emerald,
                ),
                const SizedBox(width: 5),
                Text(
                  'Saved (${_savedArticles.length})',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _emerald,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          tooltip: 'Refresh articles',
          onPressed: _isLoading ? null : _loadNews,
          icon: const Icon(
            Icons.refresh_rounded,
            color: _inkPrimary,
            size: 22,
          ),
          style: IconButton.styleFrom(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(50),
              side: const BorderSide(color: _borderColor, width: 1.2),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDeckAndControls() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = constraints.maxWidth;
        final swipeProgress = (_dragOffset.dx / (cardWidth * 0.35)).clamp(
          -1.0,
          1.0,
        );
        final dragFraction = swipeProgress.abs();

        // Render up to 3 cards in the stack (back to front).
        final visibleCount = math.min(3, _deck.length);

        return Column(
          children: [
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  for (int i = visibleCount - 1; i >= 0; i--)
                    _buildPositionedCard(
                      index: i,
                      cardWidth: cardWidth,
                      swipeProgress: swipeProgress,
                      dragFraction: dragFraction,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _buildActionButtons(cardWidth),
            const SizedBox(height: 6),
          ],
        );
      },
    );
  }

  Widget _buildPositionedCard({
    required int index,
    required double cardWidth,
    required double swipeProgress,
    required double dragFraction,
  }) {
    final article = _deck[index];

    if (index == 0) {
      final rotationAngle = (_dragOffset.dx / cardWidth) * 0.22;
      return Positioned.fill(
        child: GestureDetector(
          onPanStart: _onPanStart,
          onPanUpdate: (details) => _onPanUpdate(details, cardWidth),
          onPanEnd: (details) => _onPanEnd(details, cardWidth),
          onTap: () {
            if (!_isAnimatingOut) {
              _animateSwipeOut(isRight: true, cardWidth: cardWidth);
            }
          },
          child: Transform.translate(
            offset: _dragOffset,
            child: Transform.rotate(
              angle: rotationAngle,
              child: NewsFlashcard(
                key: ValueKey(article.id),
                article: article,
                swipeProgress: swipeProgress,
                isInteractive: true,
              ),
            ),
          ),
        ),
      );
    }

    // Background cards smoothly rise & scale up as the top card is dragged.
    final baseScale = 1.0 - (index * 0.045);
    final nextScale = 1.0 - ((index - 1) * 0.045);
    final scale = baseScale + (nextScale - baseScale) * dragFraction;

    final baseOffsetY = index * 14.0;
    final nextOffsetY = (index - 1) * 14.0;
    final offsetY = baseOffsetY + (nextOffsetY - baseOffsetY) * dragFraction;

    return Positioned.fill(
      child: IgnorePointer(
        child: Transform.translate(
          offset: Offset(0, offsetY),
          child: Transform.scale(
            scale: scale,
            child: Opacity(
              opacity: (1.0 - index * 0.14).clamp(0.6, 1.0),
              child: NewsFlashcard(
                key: ValueKey(article.id),
                article: article,
                isInteractive: false,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionButtons(double cardWidth) {
    final canUndo = _dismissedHistory.isNotEmpty && !_isAnimatingOut;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Skip (Swipe Left)
        _CircleActionButton(
          icon: Icons.close_rounded,
          label: 'Skip',
          iconColor: _skipColor,
          backgroundColor: Colors.white,
          borderColor: _borderColor,
          size: 58,
          onTap: () => _animateSwipeOut(isRight: false, cardWidth: cardWidth),
        ),

        const SizedBox(width: 22),

        // Undo last skip
        _CircleActionButton(
          icon: Icons.undo_rounded,
          label: 'Undo',
          iconColor: canUndo ? _inkPrimary : const Color(0xFFBEB8B4),
          backgroundColor: const Color(0xFFFAF8F6),
          borderColor: _borderColor,
          size: 46,
          onTap: canUndo ? _handleUndo : null,
        ),

        const SizedBox(width: 22),

        // Read (Swipe Right)
        _CircleActionButton(
          icon: Icons.menu_book_rounded,
          label: 'Read',
          iconColor: Colors.white,
          backgroundColor: _emerald,
          borderColor: _emerald,
          size: 58,
          onTap: () => _animateSwipeOut(isRight: true, cardWidth: cardWidth),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 34),
        decoration: BoxDecoration(
          color: const Color(0xFFFAF8F6),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: _borderColor, width: 1.2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: _emeraldTint,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_rounded,
                size: 32,
                color: _emerald,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'You\'re all caught up',
              style: GoogleFonts.lora(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: _inkPrimary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'You\'ve reviewed all available articles for now. Fresh stories arrive daily.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.55,
                color: _inkSecondary,
              ),
            ),
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_dismissedHistory.isNotEmpty) ...[
                  OutlinedButton.icon(
                    onPressed: _handleUndo,
                    icon: const Icon(Icons.undo_rounded, size: 17),
                    label: const Text('Undo Last'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _inkPrimary,
                      side: const BorderSide(color: _borderColor, width: 1.2),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                ElevatedButton.icon(
                  onPressed: _loadNews,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Check Again'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _emerald,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.wifi_off_rounded,
              size: 40,
              color: _inkSecondary,
            ),
            const SizedBox(height: 14),
            Text(
              _errorMessage ?? 'Something went wrong.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                height: 1.5,
                color: _inkSecondary,
              ),
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: _loadNews,
              style: ElevatedButton.styleFrom(
                backgroundColor: _emerald,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color iconColor;
  final Color backgroundColor;
  final Color borderColor;
  final double size;
  final VoidCallback? onTap;

  const _CircleActionButton({
    required this.icon,
    required this.label,
    required this.iconColor,
    required this.backgroundColor,
    required this.borderColor,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: backgroundColor,
            shape: BoxShape.circle,
            border: Border.all(color: borderColor, width: 1.4),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1B1B1D).withValues(alpha: 0.06),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(icon, color: iconColor, size: size * 0.44),
        ),
      ),
    );
  }
}
