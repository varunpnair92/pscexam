import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'news_controller.dart';
import 'news_model.dart';

class NewsFeederPage extends StatelessWidget {
  final NewsController newsCtrl = Get.isRegistered<NewsController>()
      ? Get.find<NewsController>()
      : Get.put(NewsController());

  static const _bg = Color(0xFFF3FAF5);
  static const _green1 = Color(0xFF1B8A4E);
  static const _green2 = Color(0xFF27AE60);

  NewsFeederPage({super.key});

  void _openQuickReads(BuildContext context, List<NewsItem> items, int initialIndex) {
    if (items.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => QuickReadsPage(
          items: items,
          initialIndex: initialIndex.clamp(0, items.length - 1),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        title: const Text(
          "Flash & API News",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: _green1,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white),
          onPressed: () => Get.back(),
        ),
        actions: [
          Obx(() {
            final items = newsCtrl.filteredNews;
            if (items.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: TextButton.icon(
                onPressed: () => _openQuickReads(context, items, 0),
                style: TextButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.18),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                ),
                icon: const Icon(Icons.auto_stories_rounded, size: 17),
                label: const Text(
                  "Quick Reads",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
              ),
            );
          }),
          IconButton(
            tooltip: "Refresh News",
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: () => newsCtrl.refreshNews(),
          ),
        ],
      ),
      body: Obx(() {
        final allItems = newsCtrl.newsList;
        final flashCount = allItems.where((n) => !n.isApi).length;
        final apiCount = allItems.where((n) => n.isApi).length;
        final days = newsCtrl.availableDays;
        final visibleItems = newsCtrl.filteredNews;

        return Column(
          children: [
            // ── Source Filter Tabs (All / Current Flash News / News from API) ──
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _SourceTabChip(
                          label: "All (${allItems.length})",
                          selected: newsCtrl.selectedSource.value == 'all',
                          onTap: () => newsCtrl.setSourceFilter('all'),
                        ),
                        const SizedBox(width: 8),
                        _SourceTabChip(
                          label: "Flash News ($flashCount)",
                          selected: newsCtrl.selectedSource.value == 'flash',
                          onTap: () => newsCtrl.setSourceFilter('flash'),
                        ),
                        const SizedBox(width: 8),
                        _SourceTabChip(
                          label: "News from API ($apiCount)",
                          selected: newsCtrl.selectedSource.value == 'api',
                          onTap: () => newsCtrl.setSourceFilter('api'),
                        ),
                      ],
                    ),
                  ),
                  if (days.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 34,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _DayFilterChip(
                            label: "All Days",
                            selected: newsCtrl.selectedDay.value == 'all',
                            onTap: () => newsCtrl.setDayFilter('all'),
                          ),
                          ...days.map((d) => Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: _DayFilterChip(
                                  label: _formatDayChipLabel(d),
                                  selected: newsCtrl.selectedDay.value == d,
                                  onTap: () => newsCtrl.setDayFilter(d),
                                ),
                              )),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // ── Quick Reads Banner ──
            if (visibleItems.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _openQuickReads(context, visibleItems, 0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [_green1, _green2],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: _green1.withValues(alpha: 0.22),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                "Quick Reads Story Mode",
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                "Read ${visibleItems.length} updates one by one with Play / Pause / Stop",
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 15),
                      ],
                    ),
                  ),
                ),
              ),

            // ── News List ──
            Expanded(
              child: newsCtrl.isLoading.value && allItems.isEmpty
                  ? const Center(child: CircularProgressIndicator(color: _green1))
                  : visibleItems.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.newspaper_rounded, size: 54, color: Colors.grey.shade400),
                              const SizedBox(height: 10),
                              Text(
                                "No updates available for this filter",
                                style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          color: _green1,
                          onRefresh: () => newsCtrl.refreshNews(),
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                            itemCount: visibleItems.length,
                            itemBuilder: (context, index) {
                              final item = visibleItems[index];
                              return _NewsCard(
                                item: item,
                                index: index,
                                onTap: () => _openQuickReads(context, visibleItems, index),
                              );
                            },
                          ),
                        ),
            ),
          ],
        );
      }),
    );
  }

  static String _formatDayChipLabel(String dayStr) {
    final dt = DateTime.tryParse(dayStr);
    if (dt == null) return dayStr;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return "Today";
    if (diff == 1) return "Yesterday";
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return "${dt.day} ${months[dt.month - 1]}";
  }
}

class _SourceTabChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SourceTabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF1B8A4E) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFF334155),
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _DayFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DayFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFE6F6EC) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFF1B8A4E) : Colors.grey.shade300,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFF1B8A4E) : Colors.grey.shade700,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _NewsCard extends StatelessWidget {
  final NewsItem item;
  final int index;
  final VoidCallback onTap;

  const _NewsCard({
    required this.item,
    required this.index,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final badgeColor = item.isApi ? const Color(0xFF0284C7) : const Color(0xFF1B8A4E);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
        border: Border.all(color: Colors.grey.shade100),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      item.source.toUpperCase(),
                      style: TextStyle(
                        color: badgeColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    "${item.date.day} ${_getMonth(item.date.month)} ${item.date.year}",
                    style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: item.content,
                      style: const TextStyle(
                        color: Color(0xFF0D3320),
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        height: 1.55,
                      ),
                    ),
                    if (item.title.trim().isNotEmpty)
                      TextSpan(
                        text: " #${item.title.toUpperCase()}",
                        style: const TextStyle(
                          color: Color(0xFF3498DB),
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.auto_stories_rounded, size: 14, color: Colors.grey.shade500),
                  const SizedBox(width: 5),
                  Text(
                    "Tap to read in Quick Reads",
                    style: TextStyle(
                      color: Colors.grey.shade600,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Icon(Icons.chevron_right_rounded, size: 18, color: Colors.grey.shade500),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _getMonth(int month) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return months[(month - 1).clamp(0, 11)];
  }
}

enum _QuickReadPlayback { playing, paused, stopped }

class QuickReadsPage extends StatefulWidget {
  final List<NewsItem> items;
  final int initialIndex;

  const QuickReadsPage({
    super.key,
    required this.items,
    this.initialIndex = 0,
  });

  @override
  State<QuickReadsPage> createState() => _QuickReadsPageState();
}

class _QuickReadsPageState extends State<QuickReadsPage> with SingleTickerProviderStateMixin {
  late PageController _pageController;
  late AnimationController _progressCtrl;
  late int _currentIndex;
  _QuickReadPlayback _playback = _QuickReadPlayback.playing;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.items.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
    _progressCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _playback == _QuickReadPlayback.playing) {
          _advanceToNext(auto: true);
        }
      });
    _startProgress();
  }

  void _startProgress() {
    _progressCtrl.forward(from: 0);
  }

  void _advanceToNext({bool auto = false}) {
    if (!mounted) return;
    if (_currentIndex < widget.items.length - 1) {
      _goToPage(_currentIndex + 1);
    } else if (auto) {
      setState(() {
        _playback = _QuickReadPlayback.stopped;
        _progressCtrl.value = 1.0;
      });
    }
  }

  void _goToPage(int index) {
    final target = index.clamp(0, widget.items.length - 1);
    _pageController.animateToPage(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void _togglePauseResume() {
    setState(() {
      if (_playback == _QuickReadPlayback.playing) {
        _progressCtrl.stop();
        _playback = _QuickReadPlayback.paused;
      } else if (_playback == _QuickReadPlayback.paused) {
        _playback = _QuickReadPlayback.playing;
        _progressCtrl.forward();
      } else {
        _playback = _QuickReadPlayback.playing;
        _progressCtrl.forward(from: 0);
      }
    });
  }

  void _stopPlayback() {
    setState(() {
      _progressCtrl.stop();
      _progressCtrl.value = 0.0;
      _playback = _QuickReadPlayback.stopped;
    });
  }

  @override
  void dispose() {
    _progressCtrl.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.items.length;
    final String statusLabel = _playback == _QuickReadPlayback.playing
        ? "Auto-Playing"
        : (_playback == _QuickReadPlayback.paused ? "Paused" : "Stopped");

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF072315), Color(0xFF0F3D24), Color(0xFF165B37)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // ── Top Story Progress Bars ──
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: AnimatedBuilder(
                  animation: _progressCtrl,
                  builder: (context, child) {
                    return Row(
                      children: List.generate(total, (i) {
                        double fill = 0.0;
                        if (i < _currentIndex) {
                          fill = 1.0;
                        } else if (i == _currentIndex) {
                          fill = _progressCtrl.value;
                        }
                        return Expanded(
                          child: Container(
                            height: 3.5,
                            margin: EdgeInsets.only(right: i == total - 1 ? 0 : 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.24),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: fill.clamp(0.0, 1.0),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF6EE7B7),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    );
                  },
                ),
              ),

              // ── Header Bar ──
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 12, 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        "Quick Reads • ${_currentIndex + 1} / $total",
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: _playback == _QuickReadPlayback.playing
                            ? const Color(0xFF10B981).withValues(alpha: 0.25)
                            : (_playback == _QuickReadPlayback.paused
                                ? Colors.amber.withValues(alpha: 0.25)
                                : Colors.redAccent.withValues(alpha: 0.28)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        statusLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: "Close Quick Reads",
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 24),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),

              // ── One-by-One Story Cards ──
              Expanded(
                child: GestureDetector(
                  onLongPressStart: (_) {
                    if (_playback == _QuickReadPlayback.playing) _togglePauseResume();
                  },
                  onLongPressEnd: (_) {
                    if (_playback == _QuickReadPlayback.paused) _togglePauseResume();
                  },
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: total,
                    onPageChanged: (idx) {
                      setState(() {
                        _currentIndex = idx;
                        if (_playback == _QuickReadPlayback.playing) {
                          _startProgress();
                        } else {
                          _progressCtrl.value = 0.0;
                        }
                      });
                    },
                    itemBuilder: (_, index) {
                      return _buildQuickReadCard(widget.items[index], index, total);
                    },
                  ),
                ),
              ),

              // ── Bottom Controls: Prev | Pause/Resume | Stop | Next ──
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _QuickControlButton(
                      icon: Icons.skip_previous_rounded,
                      label: "Prev",
                      onTap: _currentIndex > 0 ? () => _goToPage(_currentIndex - 1) : null,
                    ),
                    Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: _togglePauseResume,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _playback == _QuickReadPlayback.playing
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                          ),
                          icon: Icon(
                            _playback == _QuickReadPlayback.playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 20,
                          ),
                          label: Text(
                            _playback == _QuickReadPlayback.playing
                                ? "Pause"
                                : (_playback == _QuickReadPlayback.paused ? "Resume" : "Play"),
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          onPressed: _playback == _QuickReadPlayback.stopped ? null : _stopPlayback,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFEF4444),
                            disabledBackgroundColor: Colors.white.withValues(alpha: 0.14),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                          ),
                          icon: const Icon(Icons.stop_rounded, size: 19),
                          label: const Text(
                            "Stop",
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                          ),
                        ),
                      ],
                    ),
                    _QuickControlButton(
                      icon: Icons.skip_next_rounded,
                      label: "Next",
                      onTap: _currentIndex < total - 1 ? () => _goToPage(_currentIndex + 1) : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickReadCard(NewsItem item, int index, int total) {
    final lines = item.content.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final headline = lines.isNotEmpty ? lines.first : item.title;
    final body = lines.length > 1 ? lines.sublist(1).join('\n\n') : '';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final dateText = "${item.date.day} ${months[(item.date.month - 1).clamp(0, 11)]} ${item.date.year}";

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 22,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Accent Header
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
                decoration: BoxDecoration(
                  color: item.isApi ? const Color(0xFFEFF6FF) : const Color(0xFFECFDF5),
                  border: Border(
                    bottom: BorderSide(
                      color: item.isApi
                          ? const Color(0xFFBFDBFE)
                          : const Color(0xFFA7F3D0),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: item.isApi ? const Color(0xFF0284C7) : const Color(0xFF1B8A4E),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        item.source.toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Icon(Icons.calendar_today_rounded, size: 13, color: Colors.grey.shade600),
                    const SizedBox(width: 5),
                    Text(
                      dateText,
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              // Editorial Content
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        headline,
                        style: const TextStyle(
                          color: Color(0xFF0D3320),
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          height: 1.45,
                        ),
                      ),
                      if (body.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Container(
                          width: 44,
                          height: 3.5,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1B8A4E),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          body,
                          style: const TextStyle(
                            color: Color(0xFF334155),
                            fontSize: 15.5,
                            height: 1.65,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      if (item.title.trim().isNotEmpty && item.title.trim() != item.source.trim()) ...[
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            "#${item.title.trim()}",
                            style: const TextStyle(
                              color: Color(0xFF0284C7),
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Footer Hint
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                color: const Color(0xFFF8FAFC),
                child: Text(
                  "Swipe left/right for next story • Hold card to pause",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.grey.shade500,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickControlButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _QuickControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: enabled ? 0.16 : 0.06),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: enabled ? Colors.white : Colors.white38, size: 19),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: enabled ? Colors.white : Colors.white38,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
