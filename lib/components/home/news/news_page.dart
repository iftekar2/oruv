import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:oruv/components/home/models/news_article_model.dart';
import 'package:oruv/components/home/news/news_article_reader_page.dart';
import 'package:oruv/components/home/news/news_flashcard.dart';
import 'package:oruv/services/news_service.dart';

class NewsPage extends StatefulWidget {
  final bool isActiveTab;

  const NewsPage({super.key, this.isActiveTab = false});

  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const Color _inkPrimary = Color(0xFF1B1B1D);
  static const Color _inkSecondary = Color(0xFF6E6A6E);
  static const Color _borderColor = Color(0xFFECE8E4);
  static const Color _emerald = Color(0xFF1D6F58);
  static const Color _emeraldTint = Color(0xFFEEF6F3);
  static const Color _skipColor = Color(0xFFC84B31);

  List<NewsArticleModel> _deck = [];
  List<NewsArticleModel> _savedArticles = [];
  String _activeCycleKey = '';
  int _totalFetchedInCycle = 0;

  Timer? _morningResetTimer;
  Timer? _scraperArrivalPollTimer;
  int _scraperPollAttempts = 0;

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

    WidgetsBinding.instance.addObserver(this);
    _scheduleMorningResetTimer();
    _loadNews();
  }

  @override
  void didUpdateWidget(covariant NewsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActiveTab && !oldWidget.isActiveTab) {
      _checkMorningCycleOrPendingBatch();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleMorningResetTimer();
      _checkMorningCycleOrPendingBatch();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _morningResetTimer?.cancel();
    _scraperArrivalPollTimer?.cancel();
    _cardAnimController.dispose();
    super.dispose();
  }

  void _scheduleMorningResetTimer([DateTime? targetResetUtc]) {
    _morningResetTimer?.cancel();
    final nextReset =
        targetResetUtc ?? NewsService.currentBriefingCycle().nextResetUtc;
    final delay = nextReset.difference(DateTime.now().toUtc());
    final safeDelay = delay.isNegative
        ? const Duration(seconds: 1)
        : delay + const Duration(seconds: 1);

    _morningResetTimer = Timer(safeDelay, () {
      if (!mounted) return;
      _handleMorningReset();
    });
  }

  Future<void> _handleMorningReset() async {
    if (!mounted) return;
    setState(() {
      _deck = [];
      _savedArticles = [];
      _totalFetchedInCycle = 0;
      _dragOffset = Offset.zero;
      _isAnimatingOut = false;
    });

    await _loadNews();
    if (!mounted) return;
    _scheduleMorningResetTimer();

    // If the 8:00 AM scraper takes a moment to finish inserting rows, poll
    // quietly for up to ~2 minutes until the morning batch arrives.
    if (_totalFetchedInCycle == 0) {
      _startScraperArrivalPolling();
    }
  }

  void _startScraperArrivalPolling() {
    _scraperArrivalPollTimer?.cancel();
    _scraperPollAttempts = 0;
    _scraperArrivalPollTimer = Timer.periodic(const Duration(seconds: 20), (
      timer,
    ) async {
      _scraperPollAttempts++;
      if (!mounted || _totalFetchedInCycle > 0 || _scraperPollAttempts > 6) {
        timer.cancel();
        return;
      }
      await _loadNews(showLoadingSpinner: false);
      if (_totalFetchedInCycle > 0) {
        timer.cancel();
      }
    });
  }

  void _checkMorningCycleOrPendingBatch() {
    final currentCycle = NewsService.currentBriefingCycle();
    if (_activeCycleKey.isNotEmpty && currentCycle.cycleKey != _activeCycleKey) {
      _handleMorningReset();
    } else if (!_isLoading && _totalFetchedInCycle == 0) {
      _loadNews(showLoadingSpinner: false);
    }
  }

  Future<void> _loadNews({bool showLoadingSpinner = true}) async {
    if (showLoadingSpinner) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final result = await NewsService.fetchFeed();
      if (!mounted) return;
      setState(() {
        _activeCycleKey = result.cycleKey;
        _totalFetchedInCycle = result.totalFetched;
        _deck = List<NewsArticleModel>.from(result.unread);
        _savedArticles = List<NewsArticleModel>.from(result.saved);
        _isLoading = false;
        _errorMessage = null;
      });
      _scheduleMorningResetTimer(result.nextResetUtc);
    } catch (e) {
      debugPrint('NewsPage._loadNews error: $e');
      if (!mounted) return;
      if (showLoadingSpinner) {
        setState(() {
          _isLoading = false;
          _errorMessage =
              'Could not load today\'s articles. Please check your connection and try again.';
        });
      }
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
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Saved Articles',
                      style: GoogleFonts.lora(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        color: _inkPrimary,
                      ),
                    ),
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
                            return _buildSavedArticleTile(
                              article,
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                _openArticleReader(article);
                              },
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
                ? _buildCaughtUpSavedView()
                : _buildDeckAndControls(),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final remainingCount = _deck.length;
    final isCaughtUp = !_isLoading && _errorMessage == null && _deck.isEmpty;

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
                    : _totalFetchedInCycle == 0
                    ? 'Refreshes daily at 8:00 AM EST'
                    : remainingCount == 0
                    ? 'You\'re all caught up'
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
        if (!isCaughtUp)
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
      ],
    );
  }

  Widget _buildSavedArticleTile(
    NewsArticleModel article, {
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      onLongPress: () => _showArticleSummaryPreview(article),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFFAF8F6),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _borderColor, width: 1),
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
              style: GoogleFonts.lora(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: _inkPrimary,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showArticleSummaryPreview(NewsArticleModel article) {
    HapticFeedback.mediumImpact();

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Hide preview',
      barrierColor: Colors.black.withValues(alpha: 0.45),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, _, __) {
        final maxCardHeight = MediaQuery.of(dialogContext).size.height * 0.72;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(dialogContext).pop(),
          child: SizedBox.expand(
            child: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 24,
                  ),
                  child: GestureDetector(
                    onTap: () {}, // Prevent taps inside the card from dismissing
                    child: Material(
                      type: MaterialType.transparency,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 420,
                          maxHeight: maxCardHeight,
                        ),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF232225),
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.32),
                                blurRadius: 32,
                                offset: const Offset(0, 14),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Top preview bar (source + Hide preview)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 12,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        article.displaySource,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w500,
                                          color: Color(0xFFB5B0B4),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () =>
                                          Navigator.of(dialogContext).pop(),
                                      child: const Text(
                                        'Hide preview',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w500,
                                          color: Color(0xFFDAD5D9),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // Inner white article summary card
                              Flexible(
                                child: Container(
                                  width: double.infinity,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: SingleChildScrollView(
                                    padding: const EdgeInsets.fromLTRB(
                                      22,
                                      22,
                                      22,
                                      24,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 11,
                                                      vertical: 5,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: _emeraldTint,
                                                  borderRadius:
                                                      BorderRadius.circular(20),
                                                ),
                                                child: Text(
                                                  article.displaySource,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: _emerald,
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
                                                color: _inkSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 18),
                                        Text(
                                          article.title,
                                          style: GoogleFonts.lora(
                                            fontSize: 21,
                                            fontWeight: FontWeight.w700,
                                            height: 1.3,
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
                                        Text(
                                          article.displaySummary,
                                          style: const TextStyle(
                                            fontSize: 15.5,
                                            height: 1.62,
                                            color: Color(0xFF4A4649),
                                            fontWeight: FontWeight.w400,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (_, animation, __, child) {
        final fade = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        final scale = Tween<double>(begin: 0.93, end: 1.0).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
        );

        return FadeTransition(
          opacity: fade,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: ScaleTransition(scale: scale, child: child),
          ),
        );
      },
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
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionButtons(double cardWidth) {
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

        const SizedBox(width: 32),

        // Save (Swipe Right)
        _CircleActionButton(
          icon: Icons.bookmark_rounded,
          label: 'Save',
          iconColor: Colors.white,
          backgroundColor: _emerald,
          borderColor: _emerald,
          size: 58,
          onTap: () => _animateSwipeOut(isRight: true, cardWidth: cardWidth),
        ),
      ],
    );
  }

  Widget _buildCaughtUpSavedView() {
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            color: _emerald,
            onRefresh: _loadNews,
            child: _savedArticles.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 48,
                    ),
                    children: [
                      Text(
                        _totalFetchedInCycle == 0
                            ? 'Today\'s 8:00 AM EST briefing hasn\'t arrived yet. Pull down to check again.'
                            : 'No saved articles from today\'s briefing.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14.5,
                          height: 1.5,
                          color: _inkSecondary,
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(0, 4, 0, 16),
                    itemCount: _savedArticles.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, index) {
                      final article = _savedArticles[index];
                      return _buildSavedArticleTile(
                        article,
                        onTap: () => _openArticleReader(article),
                      );
                    },
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              Icon(
                Icons.schedule_rounded,
                size: 15,
                color: _inkSecondary,
              ),
              SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Every morning at 8:00 AM EST you\'ll see new articles',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: _inkSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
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
