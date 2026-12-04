import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'math_formula.dart';
import 'smart_explanation_card.dart';
import 'smart_note_parser.dart';
import 'read_mode_page.dart';
import 'study_controller.dart';
import 'summary_card_model.dart';

/// Shared helper to launch Study Mode from anywhere in the app.
class StudyModeHelper {
  static void open({
    required String keyword,
    List<String>? keywords,
    int? kid,
    String? description,
    String? summary,
    String? point,
    String? category,
    String? title,
    List<String>? summaryLines,
    List<dynamic>? pointByPoint,
    bool strictPreloaded = false,
  }) {
    final cleanKw = keyword.trim();
    Get.toNamed('/studyMode', arguments: {
      'keyword': cleanKw,
      if (keywords != null && keywords.isNotEmpty) 'keywords': keywords,
      if (kid != null) 'kid': kid,
      if (description != null) 'description': description,
      if (summary != null) 'summary': summary,
      if (point != null) 'point': point,
      if (category != null) 'category': category,
      if (title != null) 'title': title,
      if (summaryLines != null) 'summaryLines': summaryLines,
      if (pointByPoint != null) 'pointByPoint': pointByPoint,
      if (strictPreloaded) 'strictPreloaded': true,
    });
  }

  /// Opens the full tabbed Study Page (`/studyFull`) directly on the Note (Study Mode) tab,
  /// allowing progression through Note -> Questions -> Practice Exam.
  static void openStudyPage({
    required String keyword,
    List<String>? keywords,
    int initialTab = 0,
  }) {
    final cleanKw = keyword.trim();
    final List<String> kws = (keywords != null && keywords.isNotEmpty)
        ? keywords.map((e) => e.trim()).where((e) => e.isNotEmpty).toList()
        : (cleanKw.isNotEmpty ? [cleanKw] : <String>[]);
    final String title = cleanKw.isNotEmpty
        ? cleanKw
        : (kws.isNotEmpty ? kws.last : 'Study');
    if (title.isEmpty && kws.isEmpty) return;

    if (Get.isRegistered<StudyController>()) {
      Get.delete<StudyController>();
    }
    Get.toNamed('/studyFull', arguments: {
      'title': title,
      'keywords': kws.isNotEmpty ? kws : [title],
      if (cleanKw.isNotEmpty) 'noteKeyword': cleanKw,
      'initialTab': initialTab,
    });
  }
}

/// Reusable, attractive Study Mode widget displaying both Description and Summary
/// together using classified sections (`# Category #` cards + Core Fact / Fast Facts / Study Points).
class ClassifiedStudyContentWidget extends StatefulWidget {
  final String keyword;
  final String description;
  final String summary;
  final List<String> summaryLines;
  final List<dynamic> pointByPoint;
  final String? point;
  final String? category;
  final bool isLoading;
  final bool showFilterBar;
  final bool compactHeader;
  final ValueChanged<String>? onKeywordTap;

  const ClassifiedStudyContentWidget({
    super.key,
    required this.keyword,
    required this.description,
    required this.summary,
    this.summaryLines = const [],
    this.pointByPoint = const [],
    this.point,
    this.category,
    this.isLoading = false,
    this.showFilterBar = true,
    this.compactHeader = false,
    this.onKeywordTap,
  });

  @override
  State<ClassifiedStudyContentWidget> createState() =>
      _ClassifiedStudyContentWidgetState();
}

class _ClassifiedStudyContentWidgetState
    extends State<ClassifiedStudyContentWidget> {
  // 0 = Both (All), 1 = Description, 2 = Summary, 3 = Quick Facts
  int _selectedMode = 0;
  String? _selectedCategory;
  bool _showRawDescription = false;

  static const Color _bgSurface = Color(0xFFF6F9F7);
  static const Color _textDark = Color(0xFF0F2419);
  static const Color _textMid = Color(0xFF3E5F4D);

  static const List<Color> _cardAccents = [
    Color(0xFF1B8A4E),
    Color(0xFF0284C7),
    Color(0xFF7C3AED),
    Color(0xFFD97706),
    Color(0xFF0D9488),
    Color(0xFFE11D48),
  ];

  bool _hasMeaningfulText(String? val) {
    if (val == null) return false;
    final clean = val.trim();
    return clean.isNotEmpty &&
        clean.toLowerCase() != 'null' &&
        clean.toLowerCase() != 'none';
  }

  Color _accentForIndex(int idx) => _cardAccents[idx % _cardAccents.length];

  List<SummaryCardModel> _parseSectionCards(
    String rawText, {
    List<String> rawLines = const [],
  }) {
    if (!_hasMeaningfulText(rawText) && rawLines.isEmpty) return [];
    final cards = SummaryCardModel.parse(
      rawText,
      rawLines: rawLines.isNotEmpty ? rawLines : null,
    );
    return cards;
  }

  /// Strips `# Header #` lines before running plain-text SmartExplanationCard classification
  String _stripHeaderBlocks(String rawText) {
    final buffer = StringBuffer();
    bool skipSection = false;
    for (final line in rawText.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.startsWith('#') && trimmed.endsWith('#') && trimmed.length > 2) {
        skipSection = true;
        continue;
      }
      if (!skipSection) {
        buffer.writeln(line);
      }
    }
    return buffer.toString().trim();
  }

  @override
  Widget build(BuildContext context) {
    final Color primaryAccent =
        SmartExplanationCard.topicColor(widget.category, widget.keyword);

    final bool hasDesc = _hasMeaningfulText(widget.description);
    final bool hasSummaryText = _hasMeaningfulText(widget.summary);
    final bool hasPoint = _hasMeaningfulText(widget.point);

    // Parse Description (supports `# Category #` blocks AND plain classified facts/points)
    final descCategoryCards =
        hasDesc ? _parseSectionCards(widget.description) : <SummaryCardModel>[];
    final bool descHasCategoryHeaders = descCategoryCards.isNotEmpty;
    final String descForPoints =
        descHasCategoryHeaders ? _stripHeaderBlocks(widget.description) : widget.description;
    final ClassifiedNotes descClassified = _hasMeaningfulText(descForPoints)
        ? SmartExplanationCard.classifyText(
            descForPoints,
            topicTitle: widget.keyword.isNotEmpty ? widget.keyword : 'Description',
          )
        : const ClassifiedNotes(fastFacts: [], studyPoints: [], topicTitle: '');

    // Parse Summary (`# Category #` blocks via SummaryCardModel + fallback ClassifiedNotes)
    final summaryCategoryCards = _parseSectionCards(
      widget.summary,
      rawLines: widget.summaryLines,
    );
    final bool summaryHasCategories = summaryCategoryCards.isNotEmpty;
    final String rawSummaryFallback = hasSummaryText
        ? widget.summary
        : widget.summaryLines.join('\n');
    final ClassifiedNotes summaryClassified =
        (!summaryHasCategories && _hasMeaningfulText(rawSummaryFallback))
            ? SmartExplanationCard.classifyText(
                rawSummaryFallback,
                topicTitle: widget.keyword.isNotEmpty ? widget.keyword : 'Summary',
              )
            : const ClassifiedNotes(fastFacts: [], studyPoints: [], topicTitle: '');

    final bool hasSummary =
        summaryCategoryCards.isNotEmpty ||
        !summaryClassified.isEmpty ||
        widget.pointByPoint.isNotEmpty;

    final List<String> allCategoryNames = [
      ...descCategoryCards.map((c) => c.cleanTitle),
      ...summaryCategoryCards.map((c) => c.cleanTitle),
    ].toSet().toList();

    if (widget.isLoading && !hasDesc && !hasSummary && !hasPoint) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Color(0xFF1B8A4E)),
              SizedBox(height: 14),
              Text(
                'Preparing classified Study Mode...',
                style: TextStyle(
                  color: _textMid,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (!hasDesc && !hasSummary && !hasPoint) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_stories_outlined, size: 42, color: Colors.grey.shade400),
            const SizedBox(height: 10),
            Text(
              'No Description or Summary available yet for "${widget.keyword}".',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    final bool showDescSection = _selectedMode == 0 || _selectedMode == 1;
    final bool showSummarySection = _selectedMode == 0 || _selectedMode == 2;
    final bool showQuickFactsOnly = _selectedMode == 3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.isLoading)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                minHeight: 3,
                color: primaryAccent,
                backgroundColor: primaryAccent.withValues(alpha: 0.12),
              ),
            ),
          ),

        // ─── Study Mode Header Stats + Copy Button ──────────────────────
        if (!widget.compactHeader)
          _buildOverviewBanner(
            primaryAccent: primaryAccent,
            hasDesc: hasDesc,
            hasSummary: hasSummary,
            descCount: descClassified.totalPointsCount +
                descCategoryCards.fold<int>(0, (s, c) => s + c.items.length),
            summaryCount: summaryCategoryCards.fold<int>(0, (s, c) => s + c.items.length) +
                summaryClassified.totalPointsCount +
                widget.pointByPoint.length,
            onCopyAll: () => _copyCombinedStudyNote(
              descClassified: descClassified,
              descCards: descCategoryCards,
              summaryCards: summaryCategoryCards,
              summaryClassified: summaryClassified,
            ),
          ),

        // ─── Mode Filter Tabs (All / Description / Summary / Quick Facts) ─
        if (widget.showFilterBar) ...[
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                _buildModePill(0, 'Study All', Icons.auto_awesome_rounded, primaryAccent),
                const SizedBox(width: 8),
                if (hasDesc) ...[
                  _buildModePill(1, 'Description', Icons.description_rounded, primaryAccent),
                  const SizedBox(width: 8),
                ],
                if (hasSummary) ...[
                  _buildModePill(2, 'Summary', Icons.dashboard_customize_rounded, primaryAccent),
                  const SizedBox(width: 8),
                ],
                _buildModePill(3, 'Quick Facts', Icons.bolt_rounded, primaryAccent),
                const SizedBox(width: 8),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      ReadModeHelper.open(
                        keyword: widget.keyword,
                        title: widget.keyword,
                        description: widget.description,
                        summary: widget.summary,
                        summaryLines: widget.summaryLines,
                        pointByPoint: widget.pointByPoint,
                        point: widget.point,
                        category: widget.category,
                      );
                    },
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            primaryAccent,
                            primaryAccent.withValues(alpha: 0.85),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: primaryAccent.withValues(alpha: 0.22),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.chrome_reader_mode_rounded, size: 14, color: Colors.white),
                          SizedBox(width: 5),
                          Text(
                            'Read Mode',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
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
        ],

        // ─── Category Filter Chips (only when 2+ `# Category #` headings exist) ─
        if (allCategoryNames.length > 1 && !showQuickFactsOnly) ...[
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                _buildCategoryChip(null, 'All Categories (${allCategoryNames.length})', primaryAccent),
                ...allCategoryNames.map((cat) => Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: _buildCategoryChip(cat, cat, primaryAccent),
                    )),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),

        // ─── Core Point Spotlight (skip if already duplicated in summary) ─
        if (hasPoint && !_isPointRedundantWithSummary(widget.point!, widget.summary, widget.summaryLines)) ...[
          _buildKeyPointSpotlight(widget.point!.trim(), primaryAccent),
          const SizedBox(height: 14),
        ],

        // ─── Mode 3: Quick Facts Rapid Revision Grid ──────────────────
        if (showQuickFactsOnly)
          _buildQuickFactsMode(
            primaryAccent: primaryAccent,
            descClassified: descClassified,
            descCards: descCategoryCards,
            summaryCards: summaryCategoryCards,
            summaryClassified: summaryClassified,
          )
        else ...[
          // ─── DESCRIPTION SECTION (Classified) ────────────────────────
          if (showDescSection && hasDesc) ...[
            _buildSectionHeader(
              icon: Icons.description_rounded,
              title: 'Description • വിവരണം',
              subtitle: 'Classified Core Fact, Fast Facts & Study Points',
              accent: primaryAccent,
              trailing: TextButton.icon(
                onPressed: () => setState(() => _showRawDescription = !_showRawDescription),
                icon: Icon(
                  _showRawDescription ? Icons.visibility_off_rounded : Icons.article_outlined,
                  size: 15,
                  color: primaryAccent,
                ),
                label: Text(
                  _showRawDescription ? 'Classified' : 'Paragraph',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: primaryAccent,
                  ),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: primaryAccent.withValues(alpha: 0.08),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (_showRawDescription)
              _buildRawParagraphCard(widget.description.trim(), primaryAccent)
            else ...[
              if (descHasCategoryHeaders)
                ..._buildFilteredCategoryCards(descCategoryCards, startIndex: 0),
              if (!descClassified.isEmpty)
                _buildClassifiedNotesBlock(descClassified, primaryAccent),
            ],
            const SizedBox(height: 20),
          ],

          // ─── SUMMARY SECTION (Classified) ────────────────────────────
          if (showSummarySection && hasSummary) ...[
            _buildSectionHeader(
              icon: Icons.dashboard_customize_rounded,
              title: 'Classified Summary • സംഗ്രഹം',
              subtitle: summaryHasCategories
                  ? '${summaryCategoryCards.length} classified categories'
                  : 'Structured revision highlights',
              accent: const Color(0xFF0284C7),
            ),
            const SizedBox(height: 10),
            if (summaryCategoryCards.isNotEmpty)
              ..._buildFilteredCategoryCards(
                summaryCategoryCards,
                startIndex: descCategoryCards.length,
              ),
            if (!summaryClassified.isEmpty)
              _buildClassifiedNotesBlock(summaryClassified, const Color(0xFF0284C7)),
            if (widget.pointByPoint.isNotEmpty && _selectedCategory == null) ...[
              const SizedBox(height: 10),
              _buildPointByPointStrip(widget.pointByPoint, primaryAccent),
            ],
          ],
        ],
      ],
    );
  }

  List<Widget> _buildFilteredCategoryCards(
    List<SummaryCardModel> cards, {
    required int startIndex,
  }) {
    final filtered = _selectedCategory == null
        ? cards
        : cards.where((c) => c.cleanTitle == _selectedCategory).toList();
    return [
      for (int i = 0; i < filtered.length; i++) ...[
        _buildCategoryCard(filtered[i], _accentForIndex(startIndex + i)),
        const SizedBox(height: 12),
      ],
    ];
  }

  Widget _buildOverviewBanner({
    required Color primaryAccent,
    required bool hasDesc,
    required bool hasSummary,
    required int descCount,
    required int summaryCount,
    required VoidCallback onCopyAll,
  }) {
    final String statusLabel = hasDesc && hasSummary
        ? 'Description + Summary Combined'
        : (hasDesc ? 'Classified Description' : 'Classified Summary');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            primaryAccent,
            Color.lerp(primaryAccent, const Color(0xFF0D3B24), 0.35)!,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: primaryAccent.withValues(alpha: 0.22),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(Icons.auto_stories_rounded, color: Colors.white, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      statusLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      widget.keyword.isNotEmpty
                          ? widget.keyword
                          : (widget.category ?? 'Study Mode'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: onCopyAll,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.copy_all_rounded, color: Colors.white, size: 15),
                      SizedBox(width: 4),
                      Text(
                        'Copy',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (hasDesc)
                _buildBannerBadge(
                  Icons.description_rounded,
                  'Description: $descCount points',
                ),
              if (hasSummary)
                _buildBannerBadge(
                  Icons.dashboard_customize_rounded,
                  'Summary: $summaryCount facts',
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBannerBadge(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 12),
          const SizedBox(width: 5),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModePill(int index, String label, IconData icon, Color accent) {
    final bool selected = _selectedMode == index;
    return ChoiceChip(
      selected: selected,
      onSelected: (_) => setState(() => _selectedMode = index),
      avatar: Icon(
        icon,
        size: 16,
        color: selected ? Colors.white : accent,
      ),
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : _textDark,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      selectedColor: accent,
      backgroundColor: Colors.white,
      side: BorderSide(
        color: selected ? accent : Colors.grey.shade300,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }

  Widget _buildCategoryChip(String? catValue, String label, Color accent) {
    final bool selected = _selectedCategory == catValue;
    return FilterChip(
      selected: selected,
      onSelected: (_) => setState(() => _selectedCategory = catValue),
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : _textMid,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      selectedColor: accent,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? accent : Colors.grey.shade300),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color accent,
    Widget? trailing,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: accent, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: _textDark,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
        if (trailing != null) trailing,
      ],
    );
  }

  bool _isPointRedundantWithSummary(
    String pointText,
    String summaryText,
    List<String> summaryLines,
  ) {
    final normPt = SmartNoteParser.normalizeForDedup(pointText);
    if (normPt.isEmpty) return true;
    final combinedSummary = summaryText.trim().isNotEmpty
        ? summaryText
        : summaryLines.join(' ');
    final normSum = SmartNoteParser.normalizeForDedup(combinedSummary);
    if (normSum.isEmpty) return false;
    return normPt.length > 90 && (normSum.contains(normPt) || normPt.contains(normSum));
  }

  Widget _buildKeyPointSpotlight(String pointText, Color accent) {
    final List<String> rawParts = pointText.contains(';') || pointText.contains('|')
        ? SmartNoteParser.splitDenseLineIntoPoints(pointText)
        : (pointText.length > 90 &&
                SmartNoteParser.splitTopLevel(pointText, ',', respectQuotes: true).length >= 2)
            ? SmartNoteParser.splitTopLevel(pointText, ',', respectQuotes: true)
            : [pointText];
    final bool isMulti = rawParts.length > 1;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFFFEF3C7),
            Color(0xFFFFFBEB),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.push_pin_rounded, color: Color(0xFFB45309), size: 16),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isMulti
                      ? 'KEY POINTS • പ്രധാന പോയിന്റുകൾ (${rawParts.length})'
                      : 'ONE-LINE KEY POINT • പ്രധാന പോയിന്റ്',
                  style: const TextStyle(
                    color: Color(0xFFB45309),
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 6),
                if (!isMulti)
                  MathText(
                    text: pointText,
                    style: const TextStyle(
                      color: Color(0xFF451A03),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                    ),
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (int i = 0; i < rawParts.length; i++) ...[
                        if (i > 0) const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 19,
                              height: 19,
                              margin: const EdgeInsets.only(top: 1, right: 7),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B).withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${i + 1}',
                                style: const TextStyle(
                                  color: Color(0xFF92400E),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Expanded(
                              child: MathText(
                                text: rawParts[i],
                                style: const TextStyle(
                                  color: Color(0xFF451A03),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.42,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRawParagraphCard(String rawText, Color accent) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: SelectableText(
        rawText,
        style: const TextStyle(
          color: _textDark,
          fontSize: 14.5,
          height: 1.65,
        ),
      ),
    );
  }

  Widget _buildCategoryCard(SummaryCardModel card, Color accent) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.24), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  accent.withValues(alpha: 0.14),
                  accent.withValues(alpha: 0.04),
                ],
              ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
            ),
            child: Row(
              children: [
                Icon(Icons.label_important_rounded, color: accent, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    card.cleanTitle,
                    style: TextStyle(
                      color: accent,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${card.items.length}',
                    style: TextStyle(
                      color: accent,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                for (int i = 0; i < card.items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _buildSummaryItemRow(card.items[i], accent, i + 1),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryItemRow(SummaryItem item, Color accent, int number) {
    final bool canTapKeyword =
        widget.onKeywordTap != null && item.label.trim().isNotEmpty && item.label.trim().length <= 45;

    return InkWell(
      onTap: canTapKeyword ? () => widget.onKeywordTap!(item.label.trim()) : null,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: _bgSurface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: accent.withValues(alpha: 0.12)),
        ),
        child: item.hasValue
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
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
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: MathText(
                                text: item.label,
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (canTapKeyword)
                              Icon(Icons.arrow_forward_ios_rounded, size: 11, color: accent),
                          ],
                        ),
                        const SizedBox(height: 2),
                        MathText(
                          text: item.value ?? '',
                          style: const TextStyle(
                            color: _textDark,
                            fontSize: 13.8,
                            fontWeight: FontWeight.w500,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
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
                  const SizedBox(width: 9),
                  Expanded(
                    child: MathText(
                      text: item.rawText,
                      style: const TextStyle(
                        color: _textDark,
                        fontSize: 13.8,
                        fontWeight: FontWeight.w500,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildClassifiedNotesBlock(ClassifiedNotes notes, Color accent) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (notes.coreFact != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: accent.withValues(alpha: 0.22)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.stars_rounded, size: 15, color: accent),
                      const SizedBox(width: 6),
                      Text(
                        'പ്രധാന വസ്തുത • Core Fact',
                        style: TextStyle(
                          color: accent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  MathText(
                    text: notes.coreFact!,
                    style: const TextStyle(
                      color: _textDark,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
            if (notes.fastFacts.isNotEmpty || notes.studyPoints.isNotEmpty)
              const SizedBox(height: 12),
          ],
          if (notes.fastFacts.isNotEmpty) ...[
            Row(
              children: [
                Icon(Icons.bolt_rounded, size: 16, color: accent),
                const SizedBox(width: 5),
                Text(
                  'ഫാക്ട് ഫയൽ • Fast Facts (${notes.fastFacts.length})',
                  style: TextStyle(
                    color: accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (int i = 0; i < notes.fastFacts.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _buildFastFactRow(notes.fastFacts[i], accent),
            ],
            if (notes.studyPoints.isNotEmpty) const SizedBox(height: 12),
          ],
          if (notes.studyPoints.isNotEmpty) ...[
            Row(
              children: [
                Icon(Icons.lightbulb_outline_rounded, size: 16, color: accent),
                const SizedBox(width: 5),
                Text(
                  'പഠന പോയിന്റുകൾ • Study Points (${notes.studyPoints.length})',
                  style: TextStyle(
                    color: accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (int i = 0; i < notes.studyPoints.length; i++) ...[
              if (i > 0) const SizedBox(height: 7),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        color: accent,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: MathText(
                      text: notes.studyPoints[i].text,
                      style: const TextStyle(
                        color: _textDark,
                        fontSize: 13.8,
                        height: 1.48,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildFastFactRow(FastFact fact, Color accent) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: _bgSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.14)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              fact.label,
              style: TextStyle(
                color: accent,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: MathText(
                text: fact.value,
                style: const TextStyle(
                  color: _textDark,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPointByPointStrip(List<dynamic> items, Color accent) {
    final List<Map<String, String>> parsed = [];
    for (final raw in items) {
      if (raw is Map) {
        final k = (raw['keyword'] ?? raw['name'] ?? '').toString().trim();
        final p = (raw['point'] ?? '').toString().trim();
        if (k.isNotEmpty || p.isNotEmpty) {
          parsed.add({'keyword': k, 'point': p});
        }
      } else {
        final text = raw.toString().trim();
        if (text.isNotEmpty) {
          parsed.add({'keyword': '', 'point': text});
        }
      }
    }
    if (parsed.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.flash_on_rounded, color: accent, size: 17),
              const SizedBox(width: 6),
              Text(
                'Point-by-Point Revision (${parsed.length})',
                style: TextStyle(
                  color: accent,
                  fontSize: 13.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < parsed.length; i++) ...[
            if (i > 0) const SizedBox(height: 7),
            InkWell(
              onTap: (widget.onKeywordTap != null && parsed[i]['keyword']!.isNotEmpty)
                  ? () => widget.onKeywordTap!(parsed[i]['keyword']!)
                  : null,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: _bgSurface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${i + 1}.',
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        parsed[i]['keyword']!.isNotEmpty && parsed[i]['point']!.isNotEmpty
                            ? "${parsed[i]['keyword']} — ${parsed[i]['point']}"
                            : (parsed[i]['keyword']!.isNotEmpty
                                ? parsed[i]['keyword']!
                                : parsed[i]['point']!),
                        style: const TextStyle(
                          color: _textDark,
                          fontSize: 13.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQuickFactsMode({
    required Color primaryAccent,
    required ClassifiedNotes descClassified,
    required List<SummaryCardModel> descCards,
    required List<SummaryCardModel> summaryCards,
    required ClassifiedNotes summaryClassified,
  }) {
    final List<FastFact> combinedFacts = [
      ...descClassified.fastFacts,
      ...summaryClassified.fastFacts,
      for (final card in [...descCards, ...summaryCards])
        for (final item in card.items)
          if (item.hasValue)
            FastFact(label: item.label, value: item.value ?? '', rawText: item.rawText),
    ];

    final List<String> combinedPoints = [
      if (descClassified.coreFact != null) descClassified.coreFact!,
      if (summaryClassified.coreFact != null) summaryClassified.coreFact!,
      ...descClassified.studyPoints.map((p) => p.text),
      ...summaryClassified.studyPoints.map((p) => p.text),
      for (final card in [...descCards, ...summaryCards])
        for (final item in card.items)
          if (!item.hasValue) item.rawText,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (combinedFacts.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: primaryAccent.withValues(alpha: 0.24)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.bolt_rounded, color: primaryAccent, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      'All Key Facts (${combinedFacts.length})',
                      style: TextStyle(
                        color: primaryAccent,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (int i = 0; i < combinedFacts.length; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  _buildFastFactRow(combinedFacts[i], primaryAccent),
                ],
              ],
            ),
          ),
        if (combinedPoints.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.24)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.checklist_rounded, color: Color(0xFF0284C7), size: 18),
                    SizedBox(width: 6),
                    Text(
                      'Rapid Revision Points',
                      style: TextStyle(
                        color: Color(0xFF0284C7),
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (int i = 0; i < combinedPoints.length; i++) ...[
                  if (i > 0) const SizedBox(height: 7),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${i + 1}. ',
                        style: const TextStyle(
                          color: Color(0xFF0284C7),
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      Expanded(
                        child: MathText(
                          text: combinedPoints[i],
                          style: const TextStyle(
                            color: _textDark,
                            fontSize: 13.8,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
        if (widget.pointByPoint.isNotEmpty) ...[
          const SizedBox(height: 12),
          _buildPointByPointStrip(widget.pointByPoint, primaryAccent),
        ],
      ],
    );
  }

  void _copyCombinedStudyNote({
    required ClassifiedNotes descClassified,
    required List<SummaryCardModel> descCards,
    required List<SummaryCardModel> summaryCards,
    required ClassifiedNotes summaryClassified,
  }) {
    final buf = StringBuffer();
    buf.writeln('📖 ${widget.keyword} — Study Mode Note');
    buf.writeln('═══════════════════════════');
    if (_hasMeaningfulText(widget.point)) {
      buf.writeln('\n📌 Key Point: ${widget.point!.trim()}');
    }
    if (!descClassified.isEmpty || descCards.isNotEmpty) {
      buf.writeln('\n📝 DESCRIPTION:');
      if (descClassified.coreFact != null) {
        buf.writeln('• ${descClassified.coreFact}');
      }
      for (final f in descClassified.fastFacts) {
        buf.writeln('• ${f.label}: ${f.value}');
      }
      for (final p in descClassified.studyPoints) {
        buf.writeln('• ${p.text}');
      }
      for (final c in descCards) {
        buf.writeln('\n# ${c.cleanTitle} #');
        for (final it in c.items) {
          buf.writeln(it.hasValue ? '• ${it.label}: ${it.value ?? ''}' : '• ${it.rawText}');
        }
      }
    }
    if (summaryCards.isNotEmpty || !summaryClassified.isEmpty) {
      buf.writeln('\n📊 CLASSIFIED SUMMARY:');
      for (final c in summaryCards) {
        buf.writeln('\n# ${c.cleanTitle} #');
        for (final it in c.items) {
          buf.writeln(it.hasValue ? '• ${it.label}: ${it.value ?? ''}' : '• ${it.rawText}');
        }
      }
      for (final f in summaryClassified.fastFacts) {
        buf.writeln('• ${f.label}: ${f.value}');
      }
      for (final p in summaryClassified.studyPoints) {
        buf.writeln('• ${p.text}');
      }
    }
    Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    Get.snackbar(
      'Copied',
      'Description + Summary Study Note copied!',
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 2),
      backgroundColor: const Color(0xFF0F2419),
      colorText: Colors.white,
    );
  }
}

/// Full-screen Study Mode page showing classified Description + Summary side-by-side
/// in a single scrolling experience, with automatic API enrichment.
class StudyModePage extends StatefulWidget {
  const StudyModePage({super.key});

  @override
  State<StudyModePage> createState() => _StudyModePageState();
}

class _StudyModePageState extends State<StudyModePage> {
  String _keyword = '';
  int? _kid;
  String? _category;
  List<String> _keywordsList = [];

  String _description = '';
  String _summary = '';
  String? _point;
  List<String> _summaryLines = [];
  List<dynamic> _pointByPoint = [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    final args = (Get.arguments is Map) ? Map<String, dynamic>.from(Get.arguments) : <String, dynamic>{};

    _keyword = (args['keyword'] ?? args['title'] ?? args['category'] ?? '').toString().trim();
    _category = args['category']?.toString();
    _kid = args['kid'] is int ? args['kid'] as int : int.tryParse(args['kid']?.toString() ?? '');
    if (args['keywords'] is List) {
      _keywordsList = List<String>.from(args['keywords'])
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (_keyword.isEmpty && _keywordsList.isNotEmpty) {
        _keyword = _keywordsList.first;
      }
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

    final bool strictPreloaded = args['strictPreloaded'] == true &&
        (_description.isNotEmpty ||
            _summary.isNotEmpty ||
            (_point != null && _point!.isNotEmpty) ||
            _pointByPoint.isNotEmpty);
    if (!strictPreloaded && (_keyword.isNotEmpty || _kid != null)) {
      _fetchStudyData();
    }
  }

  String _cleanStr(dynamic val) {
    if (val == null) return '';
    final s = val.toString().trim();
    if (s.isEmpty || s.toLowerCase() == 'null' || s.toLowerCase() == 'none') {
      return '';
    }
    return s;
  }

  Future<void> _fetchStudyData({bool clearExisting = false}) async {
    if (clearExisting) {
      setState(() {
        _description = '';
        _summary = '';
        _point = '';
        _summaryLines = [];
        _pointByPoint = [];
      });
    }
    setState(() => _isLoading = true);

    try {
      final Uri summaryUri = _kid != null
          ? Uri.parse(AppConfig.keywordSearchSummary)
              .replace(queryParameters: {'kid': _kid.toString()})
          : Uri.parse(AppConfig.keywordSearchSummary)
              .replace(queryParameters: {'keyword': _keyword});

      final res = await AppHttpClient.get(
        summaryUri,
        ttl: const Duration(minutes: 15),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final fetchedDesc = _cleanStr(decoded['description']);
          final fetchedSummary = _cleanStr(decoded['summary']);
          final fetchedPoint = _cleanStr(decoded['point']);
          final fetchedKw = _cleanStr(decoded['keyword']);

          if (mounted) {
            setState(() {
              if (fetchedKw.isNotEmpty) _keyword = fetchedKw;
              if (fetchedDesc.isNotEmpty) _description = fetchedDesc;
              if (fetchedSummary.isNotEmpty) _summary = fetchedSummary;
              if (fetchedPoint.isNotEmpty) _point = fetchedPoint;
              if (decoded['summary_lines'] is List) {
                _summaryLines = List<String>.from(
                  (decoded['summary_lines'] as List).map((e) => e.toString()),
                );
              }
              if (decoded['point_by_point'] is List) {
                _pointByPoint = List<dynamic>.from(decoded['point_by_point'] as List);
              }
            });
          }
        }
      }

      // Fallback to kbkeyword/ endpoint if description is still missing
      if (_description.isEmpty && _keyword.isNotEmpty) {
        final descRes = await AppHttpClient.get(
          Uri.parse('${AppConfig.keywordDesc}${Uri.encodeComponent(_keyword)}/'),
          ttl: const Duration(minutes: 15),
        );
        if (descRes.statusCode == 200) {
          final d = jsonDecode(descRes.body);
          String extraDesc = '';
          if (d is Map && d['description'] != null) {
            extraDesc = _cleanStr(d['description']);
          } else if (d is List && d.isNotEmpty && d.first is Map) {
            extraDesc = _cleanStr(d.first['description']);
          }
          if (extraDesc.isNotEmpty && mounted) {
            setState(() => _description = extraDesc);
          }
        }
      }
    } catch (_) {
      // Preserve already loaded arguments on transient network failures
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = SmartExplanationCard.topicColor(_category, _keyword);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F9F7),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Color(0xFF0F2419), size: 20),
          onPressed: () => Get.back(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Study Mode',
              style: TextStyle(
                color: Color(0xFF0F2419),
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (_keyword.isNotEmpty)
              Text(
                _keyword,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        actions: [
          if (_keyword.isNotEmpty || _keywordsList.isNotEmpty) ...[
            IconButton(
              tooltip: 'Read Mode (Swipe Pages)',
              onPressed: () {
                final targetKw = _keyword.isNotEmpty ? _keyword : _keywordsList.first;
                ReadModeHelper.open(
                  keyword: targetKw,
                  title: targetKw,
                  description: _description,
                  summary: _summary,
                  summaryLines: _summaryLines,
                  pointByPoint: _pointByPoint,
                  point: _point,
                  category: _category,
                );
              },
              icon: Icon(Icons.chrome_reader_mode_rounded, size: 20, color: accent),
            ),
            TextButton.icon(
              onPressed: () {
                final targetKw = _keyword.isNotEmpty ? _keyword : _keywordsList.first;
                StudyModeHelper.openStudyPage(
                  keyword: targetKw,
                  keywords: _keywordsList.isNotEmpty ? _keywordsList : [targetKw],
                  initialTab: 0,
                );
              },
              icon: Icon(Icons.school_rounded, size: 16, color: accent),
              label: Text(
                'Study Page',
                style: TextStyle(
                  color: accent,
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (_keyword.isNotEmpty)
              IconButton(
                tooltip: 'Summary',
                onPressed: () => Get.toNamed('/keywordSummary', arguments: {'keyword': _keyword}),
                icon: Icon(Icons.menu_book_rounded, size: 19, color: accent),
              ),
          ],
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          if (_keywordsList.length > 1)
            Container(
              width: double.infinity,
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _keywordsList.map((kw) {
                    final bool isSel = kw.toLowerCase() == _keyword.toLowerCase();
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        selected: isSel,
                        onSelected: (_) {
                          if (!isSel) {
                            _keyword = kw;
                            _kid = null;
                            _fetchStudyData(clearExisting: true);
                          }
                        },
                        label: Text(
                          kw,
                          style: TextStyle(
                            color: isSel ? Colors.white : const Color(0xFF0F2419),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        selectedColor: accent,
                        backgroundColor: const Color(0xFFF1F5F3),
                        showCheckmark: false,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClassifiedStudyContentWidget(
                    keyword: _keyword,
                    description: _description,
                    summary: _summary,
                    summaryLines: _summaryLines,
                    pointByPoint: _pointByPoint,
                    point: _point,
                    category: _category,
                    isLoading: _isLoading,
                    onKeywordTap: (subKw) {
                      StudyModeHelper.open(keyword: subKw, category: _category);
                    },
                  ),
                  if (_keyword.isNotEmpty || _keywordsList.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      onPressed: () {
                        final targetKw = _keyword.isNotEmpty ? _keyword : _keywordsList.first;
                        StudyModeHelper.openStudyPage(
                          keyword: targetKw,
                          keywords: _keywordsList.isNotEmpty ? _keywordsList : [targetKw],
                          initialTab: 0,
                        );
                      },
                      icon: const Icon(Icons.school_rounded, size: 18),
                      label: const Text(
                        'Progress to Full Study Page (Notes • Questions • Exam)',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
