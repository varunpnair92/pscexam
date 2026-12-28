import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'keyword_search_controller.dart';
import 'math_formula.dart';
import 'smart_explanation_card.dart';
import 'study_mode_page.dart';
import 'read_mode_page.dart';
import 'page_guide_helper.dart';
import 'spotlight_tour.dart';
import 'syllabus_offline_store.dart';
import 'auth_controller.dart';
import 'ad_controller.dart';

class KeywordSearchPage extends StatelessWidget {
  final KeywordSearchController ctrl = Get.put(KeywordSearchController());

  // ─── Green + White Palette ────────────────────────────────────
  static const _bg = Color(0xFFF4FBF4);            // off-white background
  static const _green1 = Color(0xFF1B8A4E);        // deep green
  static const _textDark = Color(0xFF0D3320);      // dark green text
  static const _textMid = Color(0xFF4D7A5E);

  KeywordSearchPage({super.key});

  void _openStudyPage({String? keyword}) {
    final String kw = (keyword != null && keyword.trim().isNotEmpty)
        ? keyword.trim()
        : (ctrl.selectedKeyword.value.isNotEmpty
            ? ctrl.selectedKeyword.value
            : (ctrl.keywordsList.isNotEmpty ? ctrl.keywordsList.last : ""));
    if (kw.isEmpty) {
      Get.snackbar("Notice", "Search a topic first");
      return;
    }
    final List<String> targetKws = (keyword != null && keyword.trim().isNotEmpty)
        ? [keyword.trim()]
        : (ctrl.selectedKeyword.value.isNotEmpty
            ? [ctrl.selectedKeyword.value]
            : ctrl.keywordsList.toList());
    StudyModeHelper.openStudyPage(
      keyword: kw,
      keywords: targetKws,
      initialTab: 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SpotlightTourHost(
      tourKey: 'keyword_search',
      keyNames: const ['searchInput', 'keywordChips', 'pointControls', 'studyAction'],
      stepsBuilder: (_) {
        final hasRiver = ctrl.keywordsList.any((k) => k.contains('നദികൾ'));
        final hasKerala = ctrl.keywordsList.any((k) => k.contains('കേരളം'));
        return [
          SpotlightStep(
            keyName: 'searchInput',
            title: !hasRiver
                ? '1. Search First Keyword (e.g. നദികൾ)'
                : !hasKerala
                    ? 'Now Add Second Keyword (കേരളം)!'
                    : 'Search & Combine Keywords',
            description: !hasRiver
                ? 'Type a topic like "നദികൾ" here and tap search. Then search a second keyword like "കേരളം" to combine them!'
                : !hasKerala
                    ? '"നദികൾ" is loaded! Now search "കേരളം" here so results narrow down strictly to "നദികൾ" related to "കേരളം".'
                    : 'Type more keywords anytime to combine and filter exact PSC questions & notes.',
            exampleText: 'Example: Search "നദികൾ" → then add "കേരളം"',
            tapHint: 'Type & Search!',
            borderRadius: 16,
            primaryActionLabel: !hasRiver
                ? 'Demo: നദികൾ →'
                : (!hasKerala ? 'Demo: + കേരളം →' : null),
            onTargetTap: (!hasRiver || !hasKerala)
                ? () => ctrl.processSearchQuery(!hasRiver ? 'നദികൾ' : 'കേരളം')
                : null,
          ),
          const SpotlightStep(
            keyName: 'keywordChips',
            title: '2. Switch or Combine Keyword Chips',
            description:
                'Tap "All Topics" to see combined results (നദികൾ + കേരളം), or tap an individual chip to inspect that topic alone.',
            tapHint: 'Tap Chips!',
            borderRadius: 20,
          ),
          const SpotlightStep(
            keyName: 'pointControls',
            title: '3. Show Points & Study Mode',
            description:
                'Tick "Show Point" for crisp bullet points or switch to Study Mode for focused revision.',
            tapHint: 'Toggle View',
            borderRadius: 12,
          ),
          const SpotlightStep(
            keyName: 'studyAction',
            title: '4. Open Full Study Page',
            description:
                'Tap the book icon anytime to open full notes, flashcards, and Mind Map for your selected keywords.',
            tapHint: 'Study Mode',
            borderRadius: 20,
          ),
        ];
      },
      builder: (context, tourKeys, _) => Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: _textDark, size: 20),
          onPressed: ctrl.handleBack,
        ),
        title: Obx(() {
          if (ctrl.keywordsList.isEmpty) {
            return const Text("Keyword Search", style: TextStyle(color: _textDark, fontWeight: FontWeight.bold, fontSize: 16));
          }
          if (ctrl.selectedKeyword.value.isNotEmpty) {
            return Text(ctrl.selectedKeyword.value, style: const TextStyle(color: _textDark, fontWeight: FontWeight.bold, fontSize: 16));
          }
          return Text(
            ctrl.keywordsList.join(", "),
            style: const TextStyle(color: _textDark, fontWeight: FontWeight.bold, fontSize: 16),
            overflow: TextOverflow.ellipsis,
          );
        }),
        centerTitle: true,
        actions: [
          Obx(() {
            if (!ctrl.offlineDownloadEnabled.value) {
              return const SizedBox.shrink();
            }
            final kws = ctrl.selectedKeyword.value.isNotEmpty
                ? [ctrl.selectedKeyword.value]
                : ctrl.keywordsList.toList();
            final title = kws.isNotEmpty ? kws.join(', ') : 'Offline Search Pack';
            return OfflineDownloadButton(
              packType: 'search',
              title: title,
              keywords: kws,
              nodeId: ctrl.nodeId.value,
              rootKeyword: AuthController.instance.selectedCourseName.value.trim(),
              route: '/keywordSearch',
              iconColor: _green1,
            );
          }),
          IconButton(
            key: tourKeys['studyAction'],
            icon: const Icon(Icons.auto_stories_rounded, color: _green1),
            tooltip: "Open Study Page",
            onPressed: () => _openStudyPage(),
          ),
          IconButton(
            icon: const Icon(Icons.hub_rounded, color: _green1),
            tooltip: "Open Graph View",
            onPressed: () {
              final kw = ctrl.selectedKeyword.value.isNotEmpty
                  ? ctrl.selectedKeyword.value
                  : (ctrl.keywordsList.isNotEmpty ? ctrl.keywordsList.first : "");
              Get.toNamed('/graphView', arguments: {"keyword": kw});
            },
          ),
          PageGuideHelper.helpButton(context, PageGuides.keywordSearch, color: _green1),
        ],
      ),
      bottomNavigationBar: NodeAdBanner.forCurrentRoute(
        navHints: const ['keywordSearch', 'keywordsearch'],
      ),
      body: Column(
        children: [
          // ── Search bar to initiate new searches ──
          KeyedSubtree(key: tourKeys['searchInput'], child: _searchBar()),

          const PageGuideBanner(guide: PageGuides.keywordSearch),

          // ── Keyword Tiles for Multiple Keywords ──
          _keywordTiles(chipsKey: tourKeys['keywordChips']),

          // ── Checkbox: Show Point ──
          KeyedSubtree(key: tourKeys['pointControls'], child: _showPointCheckbox()),
          
          Expanded(
            child: Obx(() {
              if (ctrl.showStudyMode.value) {
                return _buildStudyModeView();
              }
              if (ctrl.showPoint.value) {
                return _buildPointsView();
              }

              if (ctrl.isLoading.value && ctrl.questions.isEmpty && ctrl.associatedKeywords.isEmpty) {
                return const Center(child: CircularProgressIndicator(color: _green1));
              }

              final bool hasAssoc = ctrl.associatedKeywords.isNotEmpty;
              final bool hasSummaryNote = ctrl.searchNoteSummary.value.isNotEmpty ||
                  ctrl.searchNoteDescription.value.isNotEmpty;

              if (ctrl.questions.isEmpty && !hasAssoc && !hasSummaryNote && !ctrl.isAssociatedLoading.value) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.search_off_rounded, size: 64, color: Colors.grey.shade300),
                      const SizedBox(height: 16),
                      Text("No results found", style: TextStyle(color: Colors.grey.shade400, fontSize: 16)),
                    ],
                  ),
                );
              }

              final String searchedKw = ctrl.selectedKeyword.value.isNotEmpty
                  ? ctrl.selectedKeyword.value
                  : (ctrl.keywordsList.isNotEmpty ? ctrl.keywordsList.last : "");

              final int headerCount = (hasAssoc ? 1 : 0) +
                  ((ctrl.questions.isEmpty && hasSummaryNote) ? 1 : 0) +
                  (ctrl.isLoading.value && ctrl.questions.isEmpty ? 1 : 0);

              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: headerCount + ctrl.questions.length,
                physics: const BouncingScrollPhysics(),
                itemBuilder: (_, i) {
                  int offset = 0;
                  if (hasAssoc) {
                    if (i == offset) {
                      return _buildAssociatedKeywordsCard(searchedKw);
                    }
                    offset++;
                  }
                  if (ctrl.questions.isEmpty && hasSummaryNote) {
                    if (i == offset) {
                      return _buildSearchNotePreviewCard(searchedKw);
                    }
                    offset++;
                  }
                  if (ctrl.isLoading.value && ctrl.questions.isEmpty) {
                    if (i == offset) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Center(child: CircularProgressIndicator(color: _green1)),
                      );
                    }
                    offset++;
                  }
                  final qIdx = i - offset;
                  final q = ctrl.questions[qIdx];
                  return SearchResultCard(
                    q: q,
                    index: qIdx,
                    searchedKeyword: searchedKw,
                  );
                },
              );
            }),
          ),
        ],
      ),
    ),
    );
  }

  Widget _searchBar() {
    final TextEditingController textCtrl = TextEditingController();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Container(
        height: 50,
        decoration: BoxDecoration(
          color: _bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _green1.withOpacity(0.12), width: 1.5),
        ),
        child: TextField(
          controller: textCtrl,
          textInputAction: TextInputAction.search,
          onSubmitted: (val) {
            if (val.trim().isNotEmpty) {
              ctrl.processSearchQuery(val.trim());
              textCtrl.clear();
            }
          },
          decoration: InputDecoration(
            hintText: "Search & combine topics (e.g. നദികൾ, then കേരളം)...",
            hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
            prefixIcon: const Icon(Icons.search_rounded, color: _green1, size: 20),
            suffixIcon: IconButton(
              icon: const Icon(Icons.arrow_forward_rounded, color: _green1, size: 20),
              onPressed: () {
                if (textCtrl.text.trim().isNotEmpty) {
                  ctrl.processSearchQuery(textCtrl.text.trim());
                  textCtrl.clear();
                }
              },
            ),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ),
    );
  }

  Widget _keywordTiles({Key? chipsKey}) {
    return Obx(() {
      if (ctrl.keywordsList.isEmpty) {
        return const SizedBox.shrink();
      }

      final showAllChip = ctrl.keywordsList.length > 1;
      final isAllSelected = ctrl.selectedKeyword.value.isEmpty;
      final totalItems = ctrl.keywordsList.length + (showAllChip ? 1 : 0);

      return Container(
        key: chipsKey,
        height: 40,
        margin: const EdgeInsets.only(bottom: 8),
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          scrollDirection: Axis.horizontal,
          itemCount: totalItems,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            if (showAllChip && index == 0) {
              return GestureDetector(
                onTap: () => ctrl.selectKeywordTile(""),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: isAllSelected ? _green1 : _bg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isAllSelected ? _green1 : _green1.withOpacity(0.3),
                      width: isAllSelected ? 1.5 : 1,
                    ),
                    boxShadow: isAllSelected
                        ? [
                            BoxShadow(
                              color: _green1.withOpacity(0.25),
                              blurRadius: 6,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : [],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.done_all_rounded,
                        size: 15,
                        color: isAllSelected ? Colors.white : _green1,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        "All Topics",
                        style: TextStyle(
                          color: isAllSelected ? Colors.white : _textDark,
                          fontWeight: isAllSelected ? FontWeight.bold : FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            final kwIndex = showAllChip ? index - 1 : index;
            final kw = ctrl.keywordsList[kwIndex];
            final isSelected = kw.toLowerCase() == ctrl.selectedKeyword.value.toLowerCase();

            return Container(
              decoration: BoxDecoration(
                color: isSelected ? _green1 : _green1.withOpacity(0.08),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isSelected ? _green1 : _green1.withOpacity(0.3),
                  width: isSelected ? 1.5 : 1,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: _green1.withOpacity(0.25),
                          blurRadius: 6,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : [],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: () => ctrl.selectKeywordTile(kw),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isSelected ? Icons.check_circle_rounded : Icons.label_rounded,
                            size: 14,
                            color: isSelected ? Colors.white : _green1,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            kw,
                            style: TextStyle(
                              color: isSelected ? Colors.white : _textDark,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => ctrl.removeKeywordTile(kw),
                    child: Container(
                      margin: const EdgeInsets.only(right: 6, left: 2),
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: isSelected ? Colors.white.withOpacity(0.25) : Colors.red.shade50,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 12,
                        color: isSelected ? Colors.white : Colors.red.shade400,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
    });
  }

  Widget _buildAssociatedKeywordsCard(String parentKeyword) {
    final items = ctrl.associatedKeywords;
    if (items.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _green1.withValues(alpha: 0.16), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: _green1.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: _green1.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.account_tree_rounded, color: _green1, size: 17),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  parentKeyword.isNotEmpty
                      ? "Associated Topics — $parentKeyword"
                      : "Associated Topics",
                  style: const TextStyle(
                    color: _textDark,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _green1.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  "${items.length}",
                  style: const TextStyle(
                    color: _green1,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...items.map((item) {
            final String kw = (item['keyword'] ?? '').toString().trim();
            final String pt = (item['point'] ?? '').toString().trim();
            final String desc = (item['description'] ?? '').toString().trim();
            final String sum = (item['summary'] ?? '').toString().trim();
            final String cat = (item['category'] ?? '').toString().trim();
            final int? kid = item['id'] is int ? item['id'] as int : int.tryParse(item['id']?.toString() ?? '');
            final String previewSource = pt.isNotEmpty ? pt : (sum.isNotEmpty ? sum : desc);
            final String previewLine = previewSource
                .split('\n')
                .map((s) => s.trim())
                .firstWhere((s) => s.isNotEmpty && !s.startsWith('#'), orElse: () => '');

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  StudyModeHelper.open(
                    keyword: kw,
                    kid: kid,
                    description: desc.isNotEmpty ? desc : null,
                    summary: sum.isNotEmpty ? sum : null,
                    point: pt.isNotEmpty ? pt : null,
                    category: cat.isNotEmpty ? cat : (parentKeyword.isNotEmpty ? parentKeyword : null),
                    strictPreloaded: desc.isNotEmpty || sum.isNotEmpty || pt.isNotEmpty,
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF6FBF8),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _green1.withValues(alpha: 0.14)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.menu_book_rounded, size: 17, color: _green1),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              kw,
                              style: const TextStyle(
                                color: _textDark,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (previewLine.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                previewLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _textMid,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: "Search \"$kw\"",
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                        icon: const Icon(Icons.search_rounded, size: 18, color: _green1),
                        onPressed: () => ctrl.onHashtagTap(kw),
                      ),
                      const Icon(Icons.chevron_right_rounded, size: 18, color: _textMid),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildSearchNotePreviewCard(String topicKeyword) {
    final String summaryTxt = ctrl.searchNoteSummary.value.trim();
    final String descTxt = ctrl.searchNoteDescription.value.trim();
    final String displayTxt = summaryTxt.isNotEmpty ? summaryTxt : descTxt;
    if (displayTxt.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_stories_rounded, size: 18, color: Color(0xFF0284C7)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  topicKeyword.isNotEmpty ? "$topicKeyword — Notes & Summary" : "Notes & Summary",
                  style: const TextStyle(color: _textDark, fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
              TextButton(
                onPressed: () => ctrl.toggleShowStudyMode(true),
                child: const Text("Study Mode", style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            displayTxt,
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _textMid, fontSize: 13, height: 1.45),
          ),
        ],
      ),
    );
  }

  Widget _showPointCheckbox() {
    return Obx(() {
      final isChecked = ctrl.showPoint.value;
      final isStudyMode = ctrl.showStudyMode.value;
      final bool hasKeyword = ctrl.keywordsList.isNotEmpty || ctrl.selectedKeyword.value.isNotEmpty;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 24,
                    width: 24,
                    child: Checkbox(
                      value: isChecked,
                      activeColor: _green1,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                      onChanged: (val) {
                        ctrl.toggleShowPoint(val ?? false);
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () {
                      ctrl.toggleShowPoint(!isChecked);
                    },
                    child: const Text(
                      "Show Point",
                      style: TextStyle(
                        color: _textDark,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
              InkWell(
                onTap: () => ctrl.toggleShowStudyMode(!isStudyMode),
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(
                    color: isStudyMode ? _green1 : _green1.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _green1.withValues(alpha: isStudyMode ? 1.0 : 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_stories_rounded,
                        size: 14,
                        color: isStudyMode ? Colors.white : _green1,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        "Study Mode",
                        style: TextStyle(
                          color: isStudyMode ? Colors.white : _green1,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (hasKeyword) ...[
                InkWell(
                  onTap: () {
                    final kw = ctrl.selectedKeyword.value.isNotEmpty
                        ? ctrl.selectedKeyword.value
                        : ctrl.keywordsList.last;
                    ReadModeHelper.open(keyword: kw, title: kw);
                  },
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0284C7).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.35),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.chrome_reader_mode_rounded, size: 14, color: Color(0xFF0284C7)),
                        SizedBox(width: 5),
                        Text(
                          "Read Mode",
                          style: TextStyle(
                            color: Color(0xFF0284C7),
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => _openStudyPage(),
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1B8A4E), Color(0xFF27AE60)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: _green1.withValues(alpha: 0.22),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.school_rounded, size: 14, color: Colors.white),
                        SizedBox(width: 5),
                        Text(
                          "Study Page",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(width: 3),
                        Icon(Icons.arrow_forward_rounded, size: 13, color: Colors.white),
                      ],
                    ),
                  ),
                ),
              ],
              if (isChecked && ctrl.pointsList.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: _green1.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    "${ctrl.pointsList.length} points",
                    style: const TextStyle(
                      color: _green1,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildStudyModeView() {
    if (ctrl.isStudyModeLoading.value && ctrl.studyModeItems.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: _green1),
            SizedBox(height: 14),
            Text(
              "Loading Study Mode (Description + Summary)...",
              style: TextStyle(color: _textMid, fontSize: 14),
            ),
          ],
        ),
      );
    }

    if (ctrl.studyModeItems.isEmpty) {
      return Center(
        child: Text(
          "Search a keyword above to view classified Description & Summary.",
          style: TextStyle(color: _textMid.withOpacity(0.8), fontSize: 14),
          textAlign: TextAlign.center,
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      itemCount: ctrl.studyModeItems.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: 16),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1B8A4E), Color(0xFF27AE60)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: _green1.withValues(alpha: 0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _openStudyPage(),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.school_rounded, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Progress to Study Page",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          "Open Notes, Questions & Practice Exam",
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 16),
                ],
              ),
            ),
          );
        }

        final item = ctrl.studyModeItems[index - 1];
        final String itemKw = (item['keyword'] ?? '').toString();
        return ClassifiedStudyContentWidget(
          keyword: itemKw,
          description: (item['description'] ?? '').toString(),
          summary: (item['summary'] ?? '').toString(),
          summaryLines: List<String>.from(item['summaryLines'] ?? const []),
          pointByPoint: List<dynamic>.from(item['pointByPoint'] ?? const []),
          point: item['point']?.toString(),
          isLoading: ctrl.isStudyModeLoading.value,
          onKeywordTap: (subKw) {
            _openStudyPage(keyword: subKw);
          },
        );
      },
    );
  }

  Widget _buildPointsView() {
    if (ctrl.isPointsLoading.value) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: _green1),
            SizedBox(height: 14),
            Text(
              "Loading points...",
              style: TextStyle(color: _textMid, fontSize: 13.5),
            ),
          ],
        ),
      );
    }

    if (ctrl.pointsList.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.format_list_bulleted_rounded, size: 56, color: Colors.grey.shade300),
              const SizedBox(height: 14),
              const Text(
                "No 'keyword - point' facts found",
                style: TextStyle(color: _textDark, fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 6),
              Text(
                "Try searching another keyword or uncheck 'Show Point'",
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => ctrl.toggleShowPoint(false),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text("View Questions"),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green1,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        // Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: _green1.withOpacity(0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _green1.withOpacity(0.2)),
          ),
          child: Row(
            children: [
              const Icon(Icons.stars_rounded, color: _green1, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Point by Point (കീവേഡും പോയിന്റും)",
                      style: TextStyle(
                        color: _textDark,
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      "Showing only keyword & point (${ctrl.pointsList.length} items)",
                      style: const TextStyle(
                        color: _textMid,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.copy_rounded, size: 18, color: _green1),
                tooltip: "Copy all points",
                onPressed: () {
                  final text = ctrl.pointsList
                      .map((e) => "${e['keyword']} - ${e['point']}")
                      .join("\n");
                  Clipboard.setData(ClipboardData(text: text));
                  Get.snackbar(
                    "Copied",
                    "${ctrl.pointsList.length} points copied to clipboard",
                    snackPosition: SnackPosition.BOTTOM,
                    backgroundColor: _textDark,
                    colorText: Colors.white,
                    duration: const Duration(seconds: 2),
                  );
                },
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // List of points
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: ctrl.pointsList.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final item = ctrl.pointsList[i];
            final kw = item['keyword'] ?? '';
            final pt = item['point'] ?? '';

            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _green1.withOpacity(0.15),
                  width: 1.1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _green1.withOpacity(0.04),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  Get.toNamed('/keywordSummary', arguments: {'keyword': kw});
                },
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      margin: const EdgeInsets.only(top: 1),
                      decoration: BoxDecoration(
                        color: _green1.withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        "${i + 1}",
                        style: const TextStyle(
                          color: _green1,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MathText(
                            text: kw,
                            style: const TextStyle(
                              color: _textDark,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              height: 1.35,
                            ),
                          ),
                          if (pt.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            MathText(
                              text: pt,
                              style: const TextStyle(
                                color: _green1,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class SearchResultCard extends StatefulWidget {
  final Map<String, dynamic> q;
  final int index;
  final String searchedKeyword;

  const SearchResultCard({
    super.key,
    required this.q,
    required this.index,
    this.searchedKeyword = "",
  });

  @override
  State<SearchResultCard> createState() => _SearchResultCardState();
}

class _SearchResultCardState extends State<SearchResultCard> {
  bool isRevealed = false;

  @override
  Widget build(BuildContext context) {
    final q = widget.q;
    final index = widget.index;
    final String description = (q["description"] ?? "").toString().trim();
    final String answer = (q["answer"] ?? "").toString().trim();
    final String category = (q["category"] ?? "").toString().trim();
    final String studyTargetKw = widget.searchedKeyword.trim().isNotEmpty
        ? widget.searchedKeyword.trim()
        : category;

    const Color _green1 = Color(0xFF1B8A4E);
    const Color _green2 = Color(0xFF27AE60);
    const Color _textDark = Color(0xFF0D3320);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade100, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Question ID & Number ──
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text("Question ${index + 1}", style: TextStyle(color: _green1, fontSize: 12, fontWeight: FontWeight.bold)),
                Text("#${q['id']}", style: TextStyle(color: Colors.grey.shade300, fontSize: 10, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 12),

            // ── Question ──
            MathText(
              text: q["question"] ?? "No question text",
              style: const TextStyle(color: _textDark, fontSize: 16, fontWeight: FontWeight.bold, height: 1.4),
            ),
            const SizedBox(height: 20),

            // ── Answer Reveal ──
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 300),
              crossFadeState: isRevealed ? CrossFadeState.showSecond : CrossFadeState.showFirst,
              firstChild: GestureDetector(
                onTap: () => setState(() => isRevealed = true),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.grey.shade200, style: BorderStyle.solid),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.visibility_rounded, color: Colors.grey.shade400, size: 24),
                      const SizedBox(height: 4),
                      Text(
                        "Tap to Reveal Answer",
                        style: TextStyle(color: Colors.grey.shade500, fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
              secondChild: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _green2.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _green2.withOpacity(0.2), width: 1),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded, color: _green2, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: MathText(
                            text: answer,
                            style: const TextStyle(color: _green1, fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ── Smart Explanation Card ──
                  if (description.isNotEmpty && description.toLowerCase() != "null") ...[
                    const SizedBox(height: 8),
                    SmartExplanationCard(
                      description: description,
                      category: category.isNotEmpty ? category : null,
                      keyword: studyTargetKw.isNotEmpty ? studyTargetKw : null,
                    ),
                  ],
                ],
              ),
            ),

            if (studyTargetKw.isNotEmpty) ...[
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  InkWell(
                    onTap: () {
                      ReadModeHelper.open(
                        keyword: studyTargetKw,
                        title: studyTargetKw,
                        description: description,
                        category: category.isNotEmpty ? category : null,
                      );
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.28)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.chrome_reader_mode_rounded, size: 14, color: Color(0xFF0284C7)),
                          SizedBox(width: 5),
                          Text(
                            "Read Mode",
                            style: TextStyle(
                              color: Color(0xFF0284C7),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () {
                      StudyModeHelper.openStudyPage(
                        keyword: studyTargetKw,
                        keywords: [studyTargetKw],
                        initialTab: 0,
                      );
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: _green1.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _green1.withValues(alpha: 0.28)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.auto_stories_rounded, size: 14, color: _green1),
                          SizedBox(width: 6),
                          Text(
                            "Study Mode",
                            style: TextStyle(
                              color: _green1,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(Icons.arrow_forward_rounded, size: 13, color: _green1),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
