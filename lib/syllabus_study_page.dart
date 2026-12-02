import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'app_config.dart';
import 'app_theme.dart';
import 'auth_controller.dart';
import 'modern_study_card.dart';
import 'read_mode_page.dart';
import 'study_mode_page.dart';

/// Course-wise Book-style Syllabus Page (navigation: `syllabusstudy`).
/// Loads ONLY strictly mapped hierarchy chapters, topics, notes, and questions
/// under the main hierarchy keyword (e.g. LDC, LGS, RRB).
class SyllabusStudyPage extends StatefulWidget {
  const SyllabusStudyPage({super.key});

  @override
  State<SyllabusStudyPage> createState() => _SyllabusStudyPageState();
}

class _SyllabusStudyPageState extends State<SyllabusStudyPage> {
  static const Color _paperBg = Color(0xFFFBF8F1);
  static const Color _sheetBg = Color(0xFFFFFDF8);
  static const Color _inkDark = Color(0xFF132A1E);
  static const Color _inkMid = Color(0xFF4A6657);
  static const Color _green1 = Color(0xFF1B8A4E);
  static const Color _green2 = Color(0xFF27AE60);

  bool _isLoading = true;
  String _errorMessage = '';
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<int> _expandedChapterIds = <int>{};

  Map<String, dynamic> _root = {};
  List<Map<String, dynamic>> _chapters = [];
  int _totalChapters = 0;
  int _totalTopics = 0;
  int _totalMappedQuestions = 0;

  String _requestedTitle = 'Syllabus Book';
  String _requestedKeyword = '';
  int? _requestedKid;

  @override
  void initState() {
    super.initState();
    _initFromArgs();
  }

  void _initFromArgs() {
    final args = (Get.arguments is Map)
        ? Map<String, dynamic>.from(Get.arguments)
        : <String, dynamic>{};

    final String rawTitle = (args['title'] ?? '').toString().trim();
    String kw = (args['keyword'] ?? '').toString().trim();

    if (kw.isEmpty && args['keywords'] is List && (args['keywords'] as List).isNotEmpty) {
      kw = (args['keywords'] as List).last.toString().trim();
    } else if (kw.isEmpty && args['keywords'] is String) {
      kw = args['keywords'].toString().trim();
    }

    if (kw.isEmpty && rawTitle.isNotEmpty) {
      kw = rawTitle;
    }
    if (kw.isEmpty) {
      kw = AuthController.instance.selectedCourseName.value.trim();
    }

    int? kid;
    if (args['kid'] != null) {
      kid = int.tryParse(args['kid'].toString());
    }

    _requestedKeyword = kw;
    _requestedKid = kid;
    _requestedTitle = rawTitle.isNotEmpty ? rawTitle : (kw.isNotEmpty ? kw : 'Syllabus Book');

    _fetchSyllabusBook();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchSyllabusBook() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final Map<String, String> qp = {};
      if (_requestedKid != null && _requestedKid! > 0) {
        qp['kid'] = _requestedKid.toString();
      } else if (_requestedKeyword.isNotEmpty) {
        qp['keyword'] = _requestedKeyword;
      }

      if (qp.isEmpty) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'No syllabus keyword configured on this node.';
        });
        return;
      }

      final uri = Uri.parse(AppConfig.syllabusStudy).replace(queryParameters: qp);
      final res = await http.get(uri).timeout(const Duration(seconds: 12));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          final rootMap = (decoded['root'] is Map)
              ? Map<String, dynamic>.from(decoded['root'])
              : <String, dynamic>{};
          final rawChapters = (decoded['chapters'] is List) ? (decoded['chapters'] as List) : const [];
          final parsedChapters = rawChapters
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();

          if (mounted) {
            setState(() {
              _root = rootMap;
              _chapters = parsedChapters;
              _totalChapters = int.tryParse((decoded['total_chapters'] ?? parsedChapters.length).toString()) ?? parsedChapters.length;
              _totalTopics = int.tryParse((decoded['total_topics'] ?? parsedChapters.length).toString()) ?? parsedChapters.length;
              _totalMappedQuestions = int.tryParse((decoded['total_mapped_questions'] ?? 0).toString()) ?? 0;
              if (parsedChapters.length == 1) {
                final firstId = int.tryParse((parsedChapters.first['id'] ?? 0).toString()) ?? 0;
                if (firstId > 0) _expandedChapterIds.add(firstId);
              }
              _isLoading = false;
            });
          }
          return;
        }
      }

      String err = 'Syllabus data not found (${res.statusCode})';
      try {
        final errBody = jsonDecode(utf8.decode(res.bodyBytes));
        if (errBody is Map && errBody['error'] != null) {
          err = errBody['error'].toString();
        }
      } catch (_) {}

      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = err;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Unable to load syllabus book. Check your connection.';
        });
      }
    }
  }

  bool _nodeMatchesQuery(Map<String, dynamic> node, String query) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase();
    final kw = (node['keyword'] ?? '').toString().toLowerCase();
    final mg = (node['keywordmanglish'] ?? '').toString().toLowerCase();
    if (kw.contains(q) || mg.contains(q)) return true;
    final children = node['children'];
    if (children is List) {
      for (final c in children) {
        if (c is Map && _nodeMatchesQuery(Map<String, dynamic>.from(c), query)) {
          return true;
        }
      }
    }
    return false;
  }

  void _openTopicStudy(Map<String, dynamic> topicNode) {
    final int topicId = int.tryParse((topicNode['id'] ?? 0).toString()) ?? 0;
    if (topicId <= 0) return;
    final int rootId = int.tryParse((_root['id'] ?? 0).toString()) ?? 0;
    final String topicTitle = (topicNode['keyword'] ?? _requestedTitle).toString();
    final String bookTitle = (_root['keyword'] ?? _requestedTitle).toString();

    Get.to(
      () => SyllabusTopicStudyPage(
        topicId: topicId,
        rootId: rootId,
        topicTitle: topicTitle,
        bookTitle: bookTitle,
      ),
      transition: Transition.cupertino,
    );
  }

  @override
  Widget build(BuildContext context) {
    final String bookTitle = (_root['keyword'] ?? _requestedTitle).toString();
    final int rootDirectQ = int.tryParse((_root['question_count'] ?? 0).toString()) ?? 0;
    final bool rootHasNote = _root['has_note'] == true;
    final List<Map<String, dynamic>> visibleChapters = _chapters
        .where((c) => _nodeMatchesQuery(c, _searchQuery.trim()))
        .toList();

    return Scaffold(
      backgroundColor: _paperBg,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(bookTitle),
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CircularProgressIndicator(color: _green1),
                          SizedBox(height: 14),
                          Text(
                            'Opening Course Book...',
                            style: TextStyle(color: _inkMid, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    )
                  : _errorMessage.isNotEmpty
                      ? _buildErrorState()
                      : RefreshIndicator(
                          color: _green1,
                          onRefresh: _fetchSyllabusBook,
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(
                              parent: BouncingScrollPhysics(),
                            ),
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                            children: [
                              _buildBookCoverCard(bookTitle, rootDirectQ, rootHasNote),
                              const SizedBox(height: 14),
                              _buildBookSearchBar(),
                              const SizedBox(height: 16),
                              _buildTableOfContentsHeader(visibleChapters.length),
                              const SizedBox(height: 10),
                              if (visibleChapters.isEmpty)
                                _buildEmptyChaptersState()
                              else
                                ...List.generate(visibleChapters.length, (i) {
                                  return _buildChapterBookCard(visibleChapters[i], i + 1);
                                }),
                            ],
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(String title) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _sheetBg,
        border: Border(bottom: BorderSide(color: Colors.brown.withValues(alpha: 0.1))),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Get.back(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: _inkDark, size: 20),
          ),
          const SizedBox(width: 4),
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: _green1.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.menu_book_rounded, color: _green1, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _inkDark,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Text(
                  'Mapped Syllabus Study Book',
                  style: TextStyle(
                    color: _inkMid,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookCoverCard(String bookTitle, int rootDirectQ, bool rootHasNote) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF14532D), _green1, _green2],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: _green1.withValues(alpha: 0.28),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Book spine accent
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: Container(
              width: 12,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.18),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(20),
                  bottomLeft: Radius.circular(20),
                ),
              ),
            ),
          ),
          Positioned(
            right: -12,
            top: -12,
            child: Icon(
              Icons.auto_stories_rounded,
              size: 110,
              color: Colors.white.withValues(alpha: 0.1),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.verified_rounded, color: Colors.white, size: 13),
                      SizedBox(width: 5),
                      Text(
                        'COURSE STUDY EDITION',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  bookTitle,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _coverStatChip(Icons.library_books_rounded, '$_totalChapters Chapters'),
                    if (_totalTopics > _totalChapters)
                      _coverStatChip(Icons.account_tree_rounded, '$_totalTopics Topics'),
                    _coverStatChip(Icons.quiz_rounded, '$_totalMappedQuestions Mapped Qs'),
                  ],
                ),
                if (rootDirectQ > 0 || rootHasNote) ...[
                  const SizedBox(height: 14),
                  InkWell(
                    onTap: () => _openTopicStudy(_root),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.play_lesson_rounded, color: Colors.white, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Full Course Overview ($rootDirectQ direct Qs)',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 16),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _coverStatChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 13),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookSearchBar() {
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: _sheetBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.brown.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: TextField(
        controller: _searchCtrl,
        onChanged: (val) => setState(() => _searchQuery = val),
        style: const TextStyle(color: _inkDark, fontSize: 14, fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          hintText: 'Search chapters inside book...',
          hintStyle: TextStyle(color: Colors.grey.shade500, fontSize: 13),
          prefixIcon: const Icon(Icons.search_rounded, color: _green1, size: 20),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.grey, size: 18),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
        ),
      ),
    );
  }

  Widget _buildTableOfContentsHeader(int count) {
    return Row(
      children: [
        const Icon(Icons.format_list_numbered_rounded, color: _green1, size: 19),
        const SizedBox(width: 8),
        const Text(
          'TABLE OF CONTENTS',
          style: TextStyle(
            color: _inkDark,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.9,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 1,
            color: Colors.brown.withValues(alpha: 0.16),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '$count units',
          style: const TextStyle(
            color: _inkMid,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildChapterBookCard(Map<String, dynamic> chapter, int chapterNumber) {
    final int chapterId = int.tryParse((chapter['id'] ?? 0).toString()) ?? 0;
    final String title = (chapter['keyword'] ?? '').toString();
    final String preview = (chapter['preview'] ?? '').toString().trim();
    final int directQ = int.tryParse((chapter['question_count'] ?? 0).toString()) ?? 0;
    final int subtreeQ = int.tryParse((chapter['subtree_question_count'] ?? directQ).toString()) ?? directQ;
    final bool hasNote = chapter['has_note'] == true;
    final List<Map<String, dynamic>> rawChildren = (chapter['children'] is List)
        ? (chapter['children'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((c) => _nodeMatchesQuery(c, _searchQuery.trim()))
            .toList()
        : const [];

    final bool hasChildren = rawChildren.isNotEmpty;
    final bool isExpanded = _searchQuery.trim().isNotEmpty || _expandedChapterIds.contains(chapterId);
    final String chapNoStr = chapterNumber.toString().padLeft(2, '0');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _sheetBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.brown.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.brown.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Book spine strip per chapter
            Container(
              width: 5,
              decoration: const BoxDecoration(
                color: _green1,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(14),
                  bottomLeft: Radius.circular(14),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _openTopicStudy(chapter),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _green1.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: _green1.withValues(alpha: 0.25)),
                            ),
                            child: Text(
                              chapNoStr,
                              style: const TextStyle(
                                color: _green1,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: const TextStyle(
                                    color: _inkDark,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.3,
                                  ),
                                ),
                                if (preview.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    preview,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: _inkMid,
                                      fontSize: 12,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    if (hasNote)
                                      _miniBadge(
                                        Icons.menu_book_rounded,
                                        'Note',
                                        const Color(0xFF0284C7),
                                      ),
                                    if (subtreeQ > 0)
                                      _miniBadge(
                                        Icons.quiz_outlined,
                                        '$subtreeQ Questions',
                                        _green1,
                                      ),
                                    if (!hasNote && subtreeQ == 0)
                                      _miniBadge(
                                        Icons.bookmark_border_rounded,
                                        'Chapter',
                                        Colors.brown.shade500,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (hasChildren)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                isExpanded
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                color: _green1,
                              ),
                              onPressed: () {
                                setState(() {
                                  if (_expandedChapterIds.contains(chapterId)) {
                                    _expandedChapterIds.remove(chapterId);
                                  } else {
                                    _expandedChapterIds.add(chapterId);
                                  }
                                });
                              },
                            )
                          else
                            const Padding(
                              padding: EdgeInsets.only(top: 6, left: 4),
                              child: Icon(
                                Icons.arrow_forward_ios_rounded,
                                size: 14,
                                color: _inkMid,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (hasChildren && isExpanded) ...[
                    Divider(
                      height: 1,
                      indent: 14,
                      endIndent: 14,
                      color: Colors.brown.withValues(alpha: 0.12),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 8, 12, 12),
                      child: Column(
                        children: List.generate(rawChildren.length, (subIdx) {
                          return _buildSubTopicRow(
                            rawChildren[subIdx],
                            '$chapterNumber.${subIdx + 1}',
                          );
                        }),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubTopicRow(Map<String, dynamic> node, String sectionNum) {
    final String title = (node['keyword'] ?? '').toString();
    final int qCount = int.tryParse((node['subtree_question_count'] ?? node['question_count'] ?? 0).toString()) ?? 0;
    final bool hasNote = node['has_note'] == true;
    final List<Map<String, dynamic>> nested = (node['children'] is List)
        ? (node['children'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((c) => _nodeMatchesQuery(c, _searchQuery.trim()))
            .toList()
        : const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _openTopicStudy(node),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: Row(
              children: [
                Text(
                  sectionNum,
                  style: const TextStyle(
                    color: _green1,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: _inkDark,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (hasNote)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(Icons.notes_rounded, size: 15, color: const Color(0xFF0284C7)),
                  ),
                if (qCount > 0)
                  Text(
                    '$qCount Qs',
                    style: const TextStyle(
                      color: _green1,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right_rounded, size: 17, color: _inkMid),
              ],
            ),
          ),
        ),
        if (nested.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 18),
            child: Column(
              children: List.generate(nested.length, (i) {
                return _buildSubTopicRow(nested[i], '$sectionNum.${i + 1}');
              }),
            ),
          ),
      ],
    );
  }

  Widget _miniBadge(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyChaptersState() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: _sheetBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.brown.withValues(alpha: 0.14)),
      ),
      child: Column(
        children: [
          Icon(Icons.menu_book_outlined, size: 48, color: Colors.brown.shade300),
          const SizedBox(height: 10),
          Text(
            _searchQuery.isNotEmpty
                ? 'No chapters matching "$_searchQuery"'
                : 'No chapters mapped under this syllabus yet',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _inkDark,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.library_books_outlined, size: 54, color: Colors.brown.shade300),
            const SizedBox(height: 12),
            Text(
              _errorMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _inkDark,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _fetchSyllabusBook,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retry'),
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
}

/// Topic Study Page inside Syllabus Book.
/// Mirrors all StudyPage tabs & features (Note, Questions, Exam, Read Mode, Study Mode, Practice Exam),
/// fed strictly with mapped data from `/api/syllabus-study/topic/`.
class SyllabusTopicStudyPage extends StatefulWidget {
  final int topicId;
  final int rootId;
  final String topicTitle;
  final String bookTitle;

  const SyllabusTopicStudyPage({
    super.key,
    required this.topicId,
    required this.rootId,
    required this.topicTitle,
    required this.bookTitle,
  });

  @override
  State<SyllabusTopicStudyPage> createState() => _SyllabusTopicStudyPageState();
}

class _SyllabusTopicStudyPageState extends State<SyllabusTopicStudyPage> {
  bool _isLoading = true;
  String _errorMessage = '';
  String _keyword = '';
  String _description = '';
  String _summary = '';
  String _point = '';
  List<String> _summaryLines = [];
  List<dynamic> _pointByPoint = [];
  List<Map<String, dynamic>> _children = [];
  List<dynamic> _questions = [];

  @override
  void initState() {
    super.initState();
    _keyword = widget.topicTitle;
    _fetchMappedTopic();
  }

  String _cleanText(dynamic val) {
    if (val == null) return '';
    final cleaned = val
        .toString()
        .replaceAll(RegExp(r'\[citation:\s*\d+\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[citation:[^\]]+\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[\d+\]'), '')
        .trim();
    if (cleaned.toLowerCase() == 'null' || cleaned.toLowerCase() == 'none') return '';
    return cleaned;
  }

  Future<void> _fetchMappedTopic() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final uri = Uri.parse(AppConfig.syllabusStudyTopic).replace(
        queryParameters: {
          'kid': widget.topicId.toString(),
          if (widget.rootId > 0) 'root_kid': widget.rootId.toString(),
        },
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 12));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          if (mounted) {
            setState(() {
              final kw = (decoded['keyword'] ?? '').toString().trim();
              if (kw.isNotEmpty) _keyword = kw;
              _description = _cleanText(decoded['description']);
              _summary = _cleanText(decoded['summary']);
              _point = _cleanText(decoded['point']);
              _summaryLines = (decoded['summary_lines'] is List)
                  ? (decoded['summary_lines'] as List).map((e) => e.toString()).toList()
                  : [];
              _pointByPoint = (decoded['point_by_point'] is List)
                  ? List<dynamic>.from(decoded['point_by_point'])
                  : [];
              _children = (decoded['children'] is List)
                  ? (decoded['children'] as List)
                      .whereType<Map>()
                      .map((e) => Map<String, dynamic>.from(e))
                      .toList()
                  : [];
              _questions = (decoded['questions'] is List)
                  ? List<dynamic>.from(decoded['questions'])
                  : [];
              _isLoading = false;
            });
          }
          return;
        }
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to load mapped topic (${res.statusCode})';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Network error while loading topic.';
        });
      }
    }
  }

  void _openChildOrStudyMode(String subKw) {
    final cleanSub = subKw.trim().toLowerCase();
    final matchedChild = _children.firstWhereOrNull(
      (c) => (c['keyword'] ?? '').toString().trim().toLowerCase() == cleanSub,
    );
    if (matchedChild != null) {
      final int cid = int.tryParse((matchedChild['id'] ?? 0).toString()) ?? 0;
      if (cid > 0) {
        Get.to(
          () => SyllabusTopicStudyPage(
            topicId: cid,
            rootId: widget.rootId,
            topicTitle: (matchedChild['keyword'] ?? subKw).toString(),
            bookTitle: widget.bookTitle,
          ),
          preventDuplicates: false,
          transition: Transition.cupertino,
        );
        return;
      }
    }
    StudyModeHelper.open(keyword: subKw, category: _keyword);
  }

  @override
  Widget build(BuildContext context) {
    final String topic = _keyword.isNotEmpty ? _keyword : widget.topicTitle;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          AppTheme.buildImmersiveBackground(context),
          Column(
            children: [
              AppTheme.buildPremiumAppBar(
                title: topic,
                onBack: () => Get.back(),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.chrome_reader_mode_rounded, color: AppTheme.primary),
                    tooltip: 'Open Read Mode (Swipe Pages)',
                    onPressed: () {
                      ReadModeHelper.open(
                        keyword: topic,
                        kid: widget.topicId,
                        title: topic,
                        description: _description,
                        summary: _summary,
                        summaryLines: _summaryLines,
                        pointByPoint: _pointByPoint,
                        point: _point,
                      );
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.auto_stories_rounded, color: AppTheme.primary),
                    tooltip: 'Open Study Mode',
                    onPressed: () {
                      StudyModeHelper.open(
                        keyword: topic,
                        kid: widget.topicId,
                        description: _description,
                        summary: _summary,
                        summaryLines: _summaryLines,
                        pointByPoint: _pointByPoint,
                        point: _point,
                        title: topic,
                      );
                    },
                  ),
                ],
              ),
              if (_children.isNotEmpty && !_isLoading) _buildSubTopicsStrip(),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
                    : _errorMessage.isNotEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    _errorMessage,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: AppTheme.textMid),
                                  ),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    onPressed: _fetchMappedTopic,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppTheme.primary,
                                      foregroundColor: Colors.white,
                                    ),
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : DefaultTabController(
                            length: 3,
                            initialIndex: 0,
                            child: Column(
                              children: [
                                Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.5),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                                  ),
                                  child: TabBar(
                                    dividerColor: Colors.transparent,
                                    indicatorSize: TabBarIndicatorSize.tab,
                                    indicator: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      color: AppTheme.primary,
                                      boxShadow: [
                                        BoxShadow(
                                          color: AppTheme.primary.withValues(alpha: 0.2),
                                          blurRadius: 8,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    labelColor: Colors.white,
                                    unselectedLabelColor: AppTheme.textMid,
                                    labelStyle: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                    tabs: const [
                                      Tab(text: 'Note'),
                                      Tab(text: 'Questions'),
                                      Tab(text: 'Exam'),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: TabBarView(
                                    children: [
                                      _buildNoteTab(topic),
                                      _buildQuestionsTab(),
                                      _buildExamTab(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSubTopicsStrip() {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        scrollDirection: Axis.horizontal,
        itemCount: _children.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final ch = _children[index];
          final String cName = (ch['keyword'] ?? '').toString();
          return ActionChip(
            backgroundColor: Colors.white,
            side: BorderSide(color: AppTheme.primary.withValues(alpha: 0.25)),
            avatar: const Icon(Icons.menu_book_rounded, size: 14, color: AppTheme.primary),
            label: Text(
              cName,
              style: const TextStyle(
                color: AppTheme.textDark,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            onPressed: () => _openChildOrStudyMode(cName),
          );
        },
      ),
    );
  }

  Widget _buildNoteTab(String topicName) {
    final bool hasAnyNote = _description.isNotEmpty ||
        _summary.isNotEmpty ||
        _summaryLines.isNotEmpty ||
        _pointByPoint.isNotEmpty ||
        _point.isNotEmpty;

    if (!hasAnyNote) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.notes_rounded, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              const Text(
                'No Note Available',
                style: TextStyle(color: Colors.grey, fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                _questions.isNotEmpty
                    ? 'Switch to Questions tab to view ${_questions.length} question(s).'
                    : 'No questions or notes mapped for this topic.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      child: ClassifiedStudyContentWidget(
        keyword: topicName,
        description: _description,
        summary: _summary,
        summaryLines: _summaryLines,
        pointByPoint: _pointByPoint,
        point: _point,
        category: topicName,
        isLoading: false,
        onKeywordTap: _openChildOrStudyMode,
      ),
    );
  }

  Widget _buildQuestionsTab() {
    if (_questions.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.quiz_outlined, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              const Text(
                'No Questions Mapped',
                style: TextStyle(color: Colors.grey, fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: Row(
            children: [
              const Text(
                'Question Feed',
                style: TextStyle(color: AppTheme.textDark, fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const Spacer(),
              Text(
                '${_questions.length} Items',
                style: const TextStyle(color: AppTheme.primary, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _questions.length,
            physics: const BouncingScrollPhysics(),
            itemBuilder: (_, i) {
              final q = _questions[i];
              return TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: Duration(milliseconds: 400 + (i * 50).clamp(0, 400)),
                curve: Curves.easeOutCubic,
                builder: (context, value, child) {
                  return Transform.translate(
                    offset: Offset(0, 30 * (1 - value)),
                    child: Opacity(opacity: value, child: child),
                  );
                },
                child: ModernStudyCard(q: q, index: i),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildExamTab() {
    if (_questions.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.assignment_outlined, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              const Text(
                'No Questions Available for Practice Exam',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey, fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: AppTheme.background,
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.primary.withValues(alpha: 0.1), width: 2),
            ),
            child: const Icon(Icons.rocket_launch_rounded, size: 64, color: AppTheme.primary),
          ),
          const SizedBox(height: 32),
          const Text(
            'Ready for a Challenge?',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF0D3320)),
          ),
          const SizedBox(height: 12),
          Text(
            'Test your knowledge with a practice session based on these ${_questions.length} questions.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 15, height: 1.5),
          ),
          const SizedBox(height: 48),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: () {
                  Get.toNamed('/studyExam', arguments: _questions.toList());
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Start Practice Mode', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                    SizedBox(width: 8),
                    Icon(Icons.rocket_launch_rounded, size: 18),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Practice makes perfect! 🎯',
            style: TextStyle(
              color: AppTheme.primary.withValues(alpha: 0.6),
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
