import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'math_formula.dart';
import 'smart_explanation_card.dart';
import 'summary_card_model.dart';

/// Helper to launch swipeable Read Mode from anywhere in the app.
class ReadModeHelper {
  static void open({
    required String keyword,
    int? kid,
    String? title,
    String? description,
    String? summary,
    List<String>? summaryLines,
    List<dynamic>? pointByPoint,
    String? point,
    String? category,
    List<SummaryCardModel>? cards,
    int initialPage = 0,
  }) {
    final cleanKw = keyword.trim();
    Get.toNamed('/readMode', arguments: {
      'keyword': cleanKw,
      if (kid != null) 'kid': kid,
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      if (description != null) 'description': description,
      if (summary != null) 'summary': summary,
      if (summaryLines != null) 'summaryLines': summaryLines,
      if (pointByPoint != null) 'pointByPoint': pointByPoint,
      if (point != null) 'point': point,
      if (category != null) 'category': category,
      if (cards != null && cards.isNotEmpty) 'cards': cards,
      'initialPage': initialPage,
    });
  }
}

class _ReadPageSection {
  final String heading;
  final List<SummaryItem> items;
  final String bodyText;
  final Color accent;
  final IconData icon;

  const _ReadPageSection({
    required this.heading,
    this.items = const [],
    this.bodyText = '',
    required this.accent,
    required this.icon,
  });

  String toCopyText() {
    final buffer = StringBuffer();
    buffer.writeln(heading);
    buffer.writeln('-' * heading.length.clamp(6, 30));
    if (items.isNotEmpty) {
      for (final item in items) {
        if (item.hasValue) {
          buffer.writeln('${item.label} - ${item.value}');
        } else {
          buffer.writeln(item.rawText);
        }
      }
    } else if (bodyText.trim().isNotEmpty) {
      buffer.writeln(bodyText.trim());
    }
    return buffer.toString().trim();
  }
}

/// Distraction-free, book-like swipeable Read Mode for delimited summaries and study notes.
/// Each `# Heading #` delimited summary section renders on its own swipeable page with:
///  - Highlighted section heading banner
///  - Clean, adjustable-size reading layout
///  - `Continued →` footer when more pages follow, and `End` when on the final page.
class ReadModePage extends StatefulWidget {
  const ReadModePage({super.key});

  @override
  State<ReadModePage> createState() => _ReadModePageState();
}

class _ReadModePageState extends State<ReadModePage> {
  late PageController _pageController;
  int _currentIndex = 0;
  double _fontSize = 15.5;
  bool _isLoading = false;

  String _keyword = '';
  String _title = 'Read Mode';
  String? _category;
  int? _kid;

  String _description = '';
  String _summary = '';
  String _point = '';
  List<String> _summaryLines = [];
  List<dynamic> _pointByPoint = [];
  List<SummaryCardModel> _providedCards = [];

  List<_ReadPageSection> _pages = [];

  static const Color _bgPaper = Color(0xFFF6FAF7);
  static const Color _textDark = Color(0xFF0F2419);
  static const Color _textMid = Color(0xFF3E5F4D);

  @override
  void initState() {
    super.initState();
    final args = Get.arguments as Map<String, dynamic>? ?? {};
    _keyword = _cleanStr(args['keyword']);
    _title = _cleanStr(args['title']).isNotEmpty
        ? _cleanStr(args['title'])
        : (_keyword.isNotEmpty ? _keyword : 'Read Mode');
    _category = _cleanStr(args['category']).isNotEmpty ? _cleanStr(args['category']) : null;
    if (args['kid'] != null) {
      _kid = int.tryParse(args['kid'].toString());
    }

    _description = _cleanStr(args['description']);
    _summary = _cleanStr(args['summary']);
    _point = _cleanStr(args['point']);
    if (args['summaryLines'] is List) {
      _summaryLines = List<String>.from(args['summaryLines'].map((e) => e.toString()));
    }
    if (args['pointByPoint'] is List) {
      _pointByPoint = List<dynamic>.from(args['pointByPoint']);
    }
    if (args['cards'] is List<SummaryCardModel>) {
      _providedCards = List<SummaryCardModel>.from(args['cards']);
    } else if (args['cards'] is List) {
      _providedCards = (args['cards'] as List).whereType<SummaryCardModel>().toList();
    }

    final int requestedPage = int.tryParse((args['initialPage'] ?? 0).toString()) ?? 0;
    _rebuildPages();
    _currentIndex = _pages.isEmpty ? 0 : requestedPage.clamp(0, _pages.length - 1);
    _pageController = PageController(initialPage: _currentIndex);

    // Fetch fresh summary/description from API if nothing was preloaded (or if summary missing)
    final bool needsFetch = _providedCards.isEmpty &&
        _summary.isEmpty &&
        _summaryLines.isEmpty &&
        _description.isEmpty &&
        (_keyword.isNotEmpty || _kid != null);
    if (needsFetch) {
      _fetchReadData();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  String _cleanStr(dynamic val) {
    if (val == null) return '';
    final s = val.toString().trim();
    if (s.isEmpty || s.toLowerCase() == 'null' || s.toLowerCase() == 'none') {
      return '';
    }
    return s;
  }

  String _stripCitations(String text) {
    return text
        .replaceAll(RegExp(r'\[citation:\s*\d+\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[citation:[^\]]+\]', caseSensitive: false), '')
        .trim();
  }

  Future<void> _fetchReadData() async {
    setState(() => _isLoading = true);
    try {
      final Uri uri = _kid != null
          ? Uri.parse(AppConfig.keywordSearchSummary).replace(queryParameters: {'kid': _kid.toString()})
          : Uri.parse(AppConfig.keywordSearchSummary).replace(queryParameters: {'keyword': _keyword});
      final res = await AppHttpClient.get(
        uri,
        ttl: const Duration(minutes: 15),
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) {
          final fetchedDesc = _cleanStr(decoded['description']);
          final fetchedSum = _cleanStr(decoded['summary']);
          final fetchedPt = _cleanStr(decoded['point']);
          final fetchedKw = _cleanStr(decoded['keyword']);
          if (mounted) {
            setState(() {
              if (fetchedKw.isNotEmpty) {
                _keyword = fetchedKw;
                if (_title == 'Read Mode') _title = fetchedKw;
              }
              if (fetchedDesc.isNotEmpty) _description = fetchedDesc;
              if (fetchedSum.isNotEmpty) _summary = fetchedSum;
              if (fetchedPt.isNotEmpty) _point = fetchedPt;
              if (decoded['summary_lines'] is List) {
                _summaryLines = List<String>.from(
                  (decoded['summary_lines'] as List).map((e) => e.toString()),
                );
              }
              if (decoded['point_by_point'] is List) {
                _pointByPoint = List<dynamic>.from(decoded['point_by_point'] as List);
              }
              _rebuildPages();
            });
          }
        }
      }

      if (_pages.isEmpty && _keyword.isNotEmpty) {
        final descRes = await AppHttpClient.get(
          Uri.parse('${AppConfig.keywordDesc}${Uri.encodeComponent(_keyword)}/'),
          ttl: const Duration(minutes: 15),
          timeout: const Duration(seconds: 6),
        );
        if (descRes.statusCode == 200) {
          final d = jsonDecode(utf8.decode(descRes.bodyBytes));
          String extraDesc = '';
          if (d is Map && d['description'] != null) {
            extraDesc = _cleanStr(d['description']);
          } else if (d is List && d.isNotEmpty && d.first is Map) {
            extraDesc = _cleanStr(d.first['description']);
          }
          if (extraDesc.isNotEmpty && mounted) {
            setState(() {
              _description = extraDesc;
              _rebuildPages();
            });
          }
        }
      }
    } catch (_) {
      // Keep any preloaded content on network failure
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _rebuildPages() {
    final List<_ReadPageSection> built = [];
    final Set<String> seenHeadings = {};

    void addCardModel(SummaryCardModel card) {
      final heading = card.cleanTitle;
      final key = heading.toLowerCase();
      if (seenHeadings.contains(key) && card.items.isEmpty) return;
      seenHeadings.add(key);
      built.add(_ReadPageSection(
        heading: heading,
        items: card.items,
        bodyText: card.items.isEmpty ? card.rawBlock.trim() : '',
        accent: card.accentColor,
        icon: card.icon,
      ));
    }

    // 1. Delimited Summary Cards (either passed directly or parsed from `# ... #` blocks)
    if (_providedCards.isNotEmpty) {
      for (final card in _providedCards) {
        addCardModel(card);
      }
    } else {
      final parsedSummary = SummaryCardModel.parse(
        _stripCitations(_summary),
        rawLines: _summaryLines,
      );
      for (final card in parsedSummary) {
        addCardModel(card);
      }
    }

    // 2. Also include any `# ... #` delimited cards found inside description if not duplicated
    if (_description.contains('#')) {
      final parsedDesc = SummaryCardModel.parse(_stripCitations(_description));
      for (final card in parsedDesc) {
        if (!seenHeadings.contains(card.cleanTitle.toLowerCase())) {
          addCardModel(card);
        }
      }
    }

    // 3. Fallback when there are NO `# ... #` delimited sections: build readable pages
    //    from Key Points, Summary Lines, and Description chunks so Read Mode always works.
    if (built.isEmpty) {
      final Color fallbackAccent = SmartExplanationCard.topicColor(_category, _keyword);
      final IconData fallbackIcon = SmartExplanationCard.topicIcon(_category, _keyword);

      if (_point.isNotEmpty || _pointByPoint.isNotEmpty || _summaryLines.isNotEmpty) {
        final List<SummaryItem> items = [];
        if (_point.isNotEmpty) {
          items.add(SummaryItem(
            label: _keyword.isNotEmpty ? _keyword : 'Key Point',
            value: _point,
            rawText: _point,
          ));
        }
        for (final entry in _pointByPoint) {
          if (entry is Map) {
            final k = (entry['keyword'] ?? '').toString().trim();
            final p = (entry['point'] ?? '').toString().trim();
            if (k.isNotEmpty && p.isNotEmpty) {
              items.add(SummaryItem(label: k, value: p, rawText: '$k - $p'));
            }
          }
        }
        for (final rawLine in _summaryLines) {
          final line = _stripCitations(rawLine.trim());
          if (line.isEmpty || line.startsWith('#')) continue;
          if (line.contains(' - ')) {
            final idx = line.indexOf(' - ');
            items.add(SummaryItem(
              label: line.substring(0, idx).trim(),
              value: line.substring(idx + 3).trim(),
              rawText: line,
            ));
          } else if (line.contains(' : ')) {
            final idx = line.indexOf(' : ');
            items.add(SummaryItem(
              label: line.substring(0, idx).trim(),
              value: line.substring(idx + 3).trim(),
              rawText: line,
            ));
          } else {
            items.add(SummaryItem(label: line, value: null, rawText: line));
          }
        }

        // Chunk large flat item lists into comfortable pages (8 items per page)
        const int itemsPerPage = 8;
        for (int i = 0; i < items.length; i += itemsPerPage) {
          final chunk = items.sublist(i, (i + itemsPerPage).clamp(0, items.length));
          final int partNo = (i ~/ itemsPerPage) + 1;
          final int totalParts = (items.length / itemsPerPage).ceil();
          built.add(_ReadPageSection(
            heading: totalParts > 1 ? '$_title (Part $partNo)' : _title,
            items: chunk,
            accent: fallbackAccent,
            icon: fallbackIcon,
          ));
        }
      } else if (_summary.isNotEmpty) {
        _appendChunkedProsePages(
          target: built,
          rawText: _stripCitations(_summary),
          baseHeading: _title,
          accent: fallbackAccent,
          icon: fallbackIcon,
        );
      }

      if (_description.isNotEmpty && !_description.contains('#')) {
        _appendChunkedProsePages(
          target: built,
          rawText: _stripCitations(_description),
          baseHeading: built.isEmpty ? _title : '$_title • വിവരണം (Description)',
          accent: fallbackAccent,
          icon: Icons.description_rounded,
        );
      }
    }

    _pages = built;
    if (_currentIndex >= _pages.length) {
      _currentIndex = _pages.isEmpty ? 0 : _pages.length - 1;
    }
  }

  void _appendChunkedProsePages({
    required List<_ReadPageSection> target,
    required String rawText,
    required String baseHeading,
    required Color accent,
    required IconData icon,
  }) {
    final clean = rawText.trim();
    if (clean.isEmpty) return;

    // Split on sentences/newlines so pages stay concise & comfortable to swipe
    final List<String> lines = clean
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final List<String> segments = [];
    for (final line in lines) {
      if (line.length > 520 && line.contains('. ')) {
        final parts = line.split(RegExp(r'(?<=\.)\s+'));
        String buf = '';
        for (final p in parts) {
          if (buf.isEmpty) {
            buf = p;
          } else if (buf.length + p.length + 1 <= 450) {
            buf = '$buf $p';
          } else {
            segments.add(buf);
            buf = p;
          }
        }
        if (buf.isNotEmpty) segments.add(buf);
      } else {
        segments.add(line);
      }
    }

    final List<List<String>> chunks = [];
    List<String> curr = [];
    int currChars = 0;
    for (final seg in segments) {
      if (curr.isNotEmpty && (currChars + seg.length > 550 || curr.length >= 6)) {
        chunks.add(curr);
        curr = [];
        currChars = 0;
      }
      curr.add(seg);
      currChars += seg.length;
    }
    if (curr.isNotEmpty) chunks.add(curr);

    for (int i = 0; i < chunks.length; i++) {
      target.add(_ReadPageSection(
        heading: chunks.length > 1 ? '$baseHeading (Page ${i + 1})' : baseHeading,
        bodyText: chunks[i].join('\n\n'),
        accent: accent,
        icon: icon,
      ));
    }
  }

  void _goToPage(int pageIndex) {
    if (pageIndex < 0 || pageIndex >= _pages.length) return;
    _pageController.animateToPage(
      pageIndex,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final int totalPages = _pages.length;
    final Color activeAccent =
        totalPages > 0 ? _pages[_currentIndex].accent : const Color(0xFF1B8A4E);

    return Scaffold(
      backgroundColor: _bgPaper,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: _textDark, size: 20),
          onPressed: () => Get.back(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Read Mode',
                  style: TextStyle(
                    color: _textDark,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (totalPages > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: activeAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${_currentIndex + 1} / $totalPages',
                      style: TextStyle(
                        color: activeAccent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (_title.isNotEmpty)
              Text(
                _title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: activeAccent,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Decrease Font Size',
            onPressed: _fontSize > 13.0
                ? () => setState(() => _fontSize = (_fontSize - 1.0).clamp(13.0, 22.0))
                : null,
            icon: const Icon(Icons.text_decrease_rounded, size: 19, color: _textMid),
          ),
          IconButton(
            tooltip: 'Increase Font Size',
            onPressed: _fontSize < 22.0
                ? () => setState(() => _fontSize = (_fontSize + 1.0).clamp(13.0, 22.0))
                : null,
            icon: const Icon(Icons.text_increase_rounded, size: 19, color: _textMid),
          ),
          if (totalPages > 0)
            IconButton(
              tooltip: 'Copy Page',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: _pages[_currentIndex].toCopyText()));
                Get.snackbar(
                  'Copied',
                  '"${_pages[_currentIndex].heading}" copied to clipboard',
                  snackPosition: SnackPosition.BOTTOM,
                  duration: const Duration(seconds: 2),
                  backgroundColor: _textDark,
                  colorText: Colors.white,
                );
              },
              icon: Icon(Icons.copy_rounded, size: 18, color: activeAccent),
            ),
        ],
        bottom: totalPages > 0
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(
                  value: (_currentIndex + 1) / totalPages,
                  minHeight: 3,
                  color: activeAccent,
                  backgroundColor: activeAccent.withValues(alpha: 0.12),
                ),
              )
            : null,
      ),
      body: _isLoading && _pages.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(color: activeAccent),
                  const SizedBox(height: 14),
                  const Text(
                    'Loading Read Mode...',
                    style: TextStyle(color: _textMid, fontSize: 14),
                  ),
                ],
              ),
            )
          : _pages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.chrome_reader_mode_outlined,
                            size: 56, color: Colors.grey.shade400),
                        const SizedBox(height: 12),
                        Text(
                          'No summary or reading content available yet for "$_title".',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    // ── Quick section jump pills when there are multiple delimited sections ──
                    if (totalPages > 1)
                      Container(
                        width: double.infinity,
                        color: Colors.white,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          child: Row(
                            children: List.generate(totalPages, (idx) {
                              final page = _pages[idx];
                              final bool isActive = idx == _currentIndex;
                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () => _goToPage(idx),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: isActive
                                          ? page.accent
                                          : page.accent.withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: isActive
                                            ? page.accent
                                            : page.accent.withValues(alpha: 0.28),
                                      ),
                                    ),
                                    child: Text(
                                      '${idx + 1}. ${page.heading}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isActive ? Colors.white : page.accent,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),

                    // ── Swipeable Pages ──
                    Expanded(
                      child: PageView.builder(
                        controller: _pageController,
                        physics: const BouncingScrollPhysics(),
                        itemCount: totalPages,
                        onPageChanged: (idx) => setState(() => _currentIndex = idx),
                        itemBuilder: (context, index) {
                          return _buildSingleReadPage(_pages[index], index, totalPages);
                        },
                      ),
                    ),

                    // ── Bottom Pager Bar (Previous | Continued / End) ──
                    _buildBottomBar(totalPages, activeAccent),
                  ],
                ),
    );
  }

  Widget _buildSingleReadPage(_ReadPageSection page, int index, int totalPages) {
    final bool hasNext = index < totalPages - 1;
    final Color accent = page.accent;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Highlighted Page Heading Card ──
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  accent,
                  accent.withValues(alpha: 0.84),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.28),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -12,
                  top: -12,
                  child: Icon(page.icon, size: 90, color: Colors.white.withValues(alpha: 0.12)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'PAGE ${index + 1} OF $totalPages',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Icon(page.icon, color: Colors.white, size: 18),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.only(left: 10),
                        decoration: const BoxDecoration(
                          border: Border(
                            left: BorderSide(color: Color(0xFFFDE047), width: 4),
                          ),
                        ),
                        child: MathText(
                          text: page.heading,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // ── Reading Content Body ──
          if (page.items.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: accent.withValues(alpha: 0.20), width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int i = 0; i < page.items.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Divider(
                          height: 1,
                          color: accent.withValues(alpha: 0.12),
                        ),
                      ),
                    _buildReadingItem(page.items[i], accent, i + 1),
                  ],
                ],
              ),
            )
          else if (page.bodyText.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: accent.withValues(alpha: 0.20), width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: MathText(
                text: page.bodyText,
                style: TextStyle(
                  color: _textDark,
                  fontSize: _fontSize,
                  height: 1.7,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),

          const SizedBox(height: 18),

          // ── Page End Indicator: `Continued` if next page exists, otherwise `End` ──
          _buildPageEndBanner(
            hasNext: hasNext,
            nextHeading: hasNext ? _pages[index + 1].heading : null,
            accent: accent,
            onNextTap: () => _goToPage(index + 1),
          ),
        ],
      ),
    );
  }

  Widget _buildReadingItem(SummaryItem item, Color accent, int number) {
    if (!item.hasValue) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: TextStyle(
                color: accent,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: MathText(
              text: item.rawText,
              style: TextStyle(
                color: _textDark,
                fontSize: _fontSize,
                height: 1.6,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.11),
            borderRadius: BorderRadius.circular(8),
          ),
          child: MathText(
            text: item.label,
            style: TextStyle(
              color: accent,
              fontSize: (_fontSize - 1.5).clamp(12.0, 20.0),
              fontWeight: FontWeight.w800,
              height: 1.35,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: MathText(
            text: item.value!,
            style: TextStyle(
              color: _textDark,
              fontSize: _fontSize,
              height: 1.65,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPageEndBanner({
    required bool hasNext,
    String? nextHeading,
    required Color accent,
    required VoidCallback onNextTap,
  }) {
    if (hasNext) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onNextTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: 0.35), width: 1.2),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Continued',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(width: 4),
                      Icon(Icons.arrow_forward_rounded, size: 14, color: Colors.white),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    nextHeading != null && nextHeading.isNotEmpty
                        ? 'Next: $nextHeading (Swipe →)'
                        : 'Swipe for next page →',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: accent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F2419).withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF0F2419).withValues(alpha: 0.18)),
      ),
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.check_circle_rounded, color: Color(0xFF1B8A4E), size: 18),
          SizedBox(width: 8),
          Text(
            'End • അവസാനിച്ചു',
            style: TextStyle(
              color: _textDark,
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(int totalPages, Color accent) {
    final bool hasPrev = _currentIndex > 0;
    final bool hasNext = _currentIndex < totalPages - 1;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            TextButton.icon(
              onPressed: hasPrev ? () => _goToPage(_currentIndex - 1) : null,
              icon: const Icon(Icons.chevron_left_rounded, size: 20),
              label: const Text('Previous', style: TextStyle(fontWeight: FontWeight.w600)),
              style: TextButton.styleFrom(
                foregroundColor: accent,
                disabledForegroundColor: Colors.grey.shade400,
              ),
            ),
            const Spacer(),
            Text(
              '${_currentIndex + 1} / $totalPages',
              style: const TextStyle(
                color: _textMid,
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
            const Spacer(),
            ElevatedButton.icon(
              onPressed: hasNext ? () => _goToPage(_currentIndex + 1) : () => Get.back(),
              icon: Icon(
                hasNext ? Icons.arrow_forward_rounded : Icons.check_rounded,
                size: 17,
              ),
              label: Text(
                hasNext ? 'Continued' : 'End',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: hasNext ? accent : _textDark,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
