import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'news_controller.dart';
import 'news_model.dart';

class NewsTickerWidget extends StatefulWidget {
  const NewsTickerWidget({super.key});

  @override
  State<NewsTickerWidget> createState() => _NewsTickerWidgetState();
}

class _NewsTickerWidgetState extends State<NewsTickerWidget> {
  final NewsController newsCtrl = Get.put(NewsController());
  late PageController _pageController;
  Timer? _timer;
  int _currentPage = 0;
  bool _isPaused = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (_isPaused || newsCtrl.newsList.isEmpty) return;
      
      if (_currentPage < newsCtrl.newsList.length - 1) {
        _currentPage++;
      } else {
        _currentPage = 0;
      }
      
      if (_pageController.hasClients) {
        _pageController.animateToPage(
          _currentPage,
          duration: const Duration(milliseconds: 800),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (newsCtrl.newsList.isEmpty) return const SizedBox.shrink();

      return GestureDetector(
        onTap: () => Get.toNamed('/newsfeeder'),
        child: Container(
          height: 44,
          margin: const EdgeInsets.symmetric(vertical: 4), // 🔥 Up to border (no horizontal margin)
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
            border: Border.all(color: const Color(0xFF1B8A4E).withValues(alpha: 0.08)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ─── FLASH NEWS Label ───
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF1B8A4E), Color(0xFF27AE60)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(11),
                    bottomLeft: Radius.circular(11),
                  ),
                ),
                alignment: Alignment.center,
                child: const Text(
                  "FLASH",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.0,
                  ),
                ),
              ),

              const SizedBox(width: 10),

              // ─── Single-Line Heading Scroller ───
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  scrollDirection: Axis.vertical,
                  itemCount: newsCtrl.newsList.length,
                  physics: const NeverScrollableScrollPhysics(),
                  itemBuilder: (context, index) {
                    final item = newsCtrl.newsList[index];
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: _SingleLineHeadlineMarquee(
                        key: ValueKey('ticker_${item.id}_${item.title}'),
                        item: item,
                        isPaused: _isPaused,
                      ),
                    );
                  },
                ),
              ),

              GestureDetector(
                onTap: () => setState(() => _isPaused = !_isPaused),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(
                    _isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    color: const Color(0xFF1B8A4E),
                    size: 18,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF1B8A4E), size: 18),
              const SizedBox(width: 8),
            ],
          ),
        ),
      );
    });
  }
}

class _SingleLineHeadlineMarquee extends StatefulWidget {
  final NewsItem item;
  final bool isPaused;

  const _SingleLineHeadlineMarquee({
    super.key,
    required this.item,
    required this.isPaused,
  });

  @override
  State<_SingleLineHeadlineMarquee> createState() => _SingleLineHeadlineMarqueeState();
}

class _SingleLineHeadlineMarqueeState extends State<_SingleLineHeadlineMarquee>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollCtrl = ScrollController();
  AnimationController? _animCtrl;
  Timer? _pauseTimer;

  static String _extractHeadline(NewsItem item) {
    final lines = item.content
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (lines.isNotEmpty) return lines.first;
    return item.title.trim();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initMarquee());
  }

  @override
  void didUpdateWidget(covariant _SingleLineHeadlineMarquee oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPaused != widget.isPaused) {
      if (widget.isPaused) {
        _pauseTimer?.cancel();
        _animCtrl?.stop();
      } else {
        _initMarquee();
      }
    }
  }

  void _initMarquee() {
    if (!mounted || widget.isPaused || !_scrollCtrl.hasClients) return;
    final maxScroll = _scrollCtrl.position.maxScrollExtent;
    if (maxScroll <= 4) return;

    _animCtrl?.dispose();
    final ms = ((maxScroll / 42.0).clamp(2.2, 10.0) * 1000).round();
    final ctrl = AnimationController(vsync: this, duration: Duration(milliseconds: ms));
    _animCtrl = ctrl;

    ctrl.addListener(() {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(ctrl.value * maxScroll);
      }
    });
    ctrl.addStatusListener((status) {
      if (!mounted || widget.isPaused) return;
      if (status == AnimationStatus.completed) {
        _pauseTimer?.cancel();
        _pauseTimer = Timer(const Duration(milliseconds: 550), () {
          if (!mounted || widget.isPaused) return;
          if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
          ctrl.forward(from: 0);
        });
      }
    });

    _pauseTimer?.cancel();
    _pauseTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted || widget.isPaused) return;
      ctrl.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _pauseTimer?.cancel();
    _animCtrl?.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final headline = _extractHeadline(widget.item);
    final tag = widget.item.title.trim().toUpperCase();

    return SingleChildScrollView(
      controller: _scrollCtrl,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tag.isNotEmpty) ...[
            Text(
              "#$tag",
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                color: Color(0xFF3498DB),
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            headline,
            maxLines: 1,
            softWrap: false,
            style: const TextStyle(
              color: Color(0xFF0D3320),
              fontSize: 13,
              fontWeight: FontWeight.bold,
              height: 1.2,
            ),
          ),
          const SizedBox(width: 24),
        ],
      ),
    );
  }
}
