import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'app_config.dart';
import 'app_theme.dart';
import 'auth_controller.dart';
import 'modern_study_card.dart';
import 'read_mode_page.dart';
import 'study_mode_page.dart';

/// Local persistence for per-course progress, bookmarks, last-opened topic, and reading prefs.
class _SyllabusProgressStore {
  static String _doneKey(int rootId) => 'syllabus_done_$rootId';
  static String _bmKey(int rootId) => 'syllabus_bm_$rootId';
  static String _lastKey(int rootId) => 'syllabus_last_$rootId';
  static const String _themeKey = 'syllabus_reader_theme';
  static const String _scaleKey = 'syllabus_reader_scale';

  static Future<Set<int>> getCompleted(int rootId) async {
    if (rootId <= 0) return <int>{};
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_doneKey(rootId)) ?? const [];
    return list.map((e) => int.tryParse(e) ?? 0).where((e) => e > 0).toSet();
  }

  static Future<Set<int>> toggleCompleted(int rootId, int topicId) async {
    final current = await getCompleted(rootId);
    if (current.contains(topicId)) {
      current.remove(topicId);
    } else {
      current.add(topicId);
    }
    if (rootId > 0) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _doneKey(rootId),
        current.map((e) => e.toString()).toList(),
      );
    }
    return current;
  }

  static Future<Set<int>> getBookmarks(int rootId) async {
    if (rootId <= 0) return <int>{};
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_bmKey(rootId)) ?? const [];
    return list.map((e) => int.tryParse(e) ?? 0).where((e) => e > 0).toSet();
  }

  static Future<Set<int>> toggleBookmark(int rootId, int topicId) async {
    final current = await getBookmarks(rootId);
    if (current.contains(topicId)) {
      current.remove(topicId);
    } else {
      current.add(topicId);
    }
    if (rootId > 0) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _bmKey(rootId),
        current.map((e) => e.toString()).toList(),
      );
    }
    return current;
  }

  static Future<Map<String, dynamic>?> getLastOpened(int rootId) async {
    if (rootId <= 0) return null;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastKey(rootId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  static Future<void> setLastOpened(int rootId, int topicId, String title) async {
    if (rootId <= 0 || topicId <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _lastKey(rootId),
      jsonEncode({'id': topicId, 'keyword': title}),
    );
  }

  static Future<(String, double)> getReaderPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final theme = prefs.getString(_themeKey) ?? 'paper';
    final scale = (prefs.getDouble(_scaleKey) ?? 1.0).clamp(0.85, 1.35);
    return (theme, scale);
  }

  static Future<void> saveReaderPrefs(String theme, double scale) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeKey, theme);
    await prefs.setDouble(_scaleKey, scale);
  }
}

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
  // 0 = All, 1 = With Notes, 2 = Unread, 3 = Bookmarked
  int _selectedFilter = 0;

  final TextEditingController _searchCtrl = TextEditingController();
  final Set<int> _expandedChapterIds = <int>{};

  Map<String, dynamic> _root = {};
  List<Map<String, dynamic>> _chapters = [];
  List<Map<String, dynamic>> _orderedStudyTopics = [];
  int _totalChapters = 0;
  int _totalMappedQuestions = 0;

  Set<int> _completedIds = <int>{};
  Set<int> _bookmarkedIds = <int>{};
  Map<String, dynamic>? _lastOpened;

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

  int get _rootId => int.tryParse((_root['id'] ?? 0).toString()) ?? 0;

  Future<void> _loadLocalProgress() async {
    final rid = _rootId;
    if (rid <= 0) return;
    final done = await _SyllabusProgressStore.getCompleted(rid);
    final bms = await _SyllabusProgressStore.getBookmarks(rid);
    final last = await _SyllabusProgressStore.getLastOpened(rid);
    if (mounted) {
      setState(() {
        _completedIds = done;
        _bookmarkedIds = bms;
        _lastOpened = last;
      });
    }
  }

  void _buildOrderedStudyList(List<Map<String, dynamic>> nodes) {
    final List<Map<String, dynamic>> leaves = [];
    void walk(List<Map<String, dynamic>> list) {
      for (final node in list) {
        final children = (node['children'] is List)
            ? (node['children'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : <Map<String, dynamic>>[];
        if (children.isEmpty) {
          leaves.add(node);
        } else {
          walk(children);
        }
      }
    }
    walk(nodes);
    _orderedStudyTopics = leaves;
  }

  void _autoExpandInitialChapters(List<Map<String, dynamic>> parsedChapters) {
    if (parsedChapters.length == 1) {
      final first = parsedChapters.first;
      final firstId = int.tryParse((first['id'] ?? 0).toString()) ?? 0;
      if (firstId > 0) _expandedChapterIds.add(firstId);
      final subChildren = first['children'];
      if (subChildren is List && subChildren.length <= 3) {
        for (final sc in subChildren) {
          if (sc is Map && sc['id'] != null) {
            final scId = int.tryParse(sc['id'].toString()) ?? 0;
            if (scId > 0) _expandedChapterIds.add(scId);
          }
        }
      }
    }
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
              _buildOrderedStudyList(parsedChapters);
              _totalChapters = int.tryParse((decoded['total_chapters'] ?? parsedChapters.length).toString()) ?? parsedChapters.length;
              _totalMappedQuestions = int.tryParse((decoded['total_mapped_questions'] ?? 0).toString()) ?? 0;
              _autoExpandInitialChapters(parsedChapters);
              _isLoading = false;
            });
            await _loadLocalProgress();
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

  bool _selfMatchesFilter(Map<String, dynamic> node) {
    final int id = int.tryParse((node['id'] ?? 0).toString()) ?? 0;
    if (_selectedFilter == 1) return node['has_note'] == true;
    if (_selectedFilter == 2) return !_completedIds.contains(id);
    if (_selectedFilter == 3) return _bookmarkedIds.contains(id);
    return true;
  }

  bool _nodeMatchesQueryAndFilter(Map<String, dynamic> node, String query) {
    final q = query.toLowerCase();
    final kw = (node['keyword'] ?? '').toString().toLowerCase();
    final mg = (node['keywordmanglish'] ?? '').toString().toLowerCase();
    final bool textMatch = q.isEmpty || kw.contains(q) || mg.contains(q);
    final bool filterMatch = _selfMatchesFilter(node);

    if (textMatch && filterMatch && q.isEmpty && _selectedFilter == 0) return true;

    final children = node['children'];
    bool anyChildMatch = false;
    if (children is List) {
      for (final c in children) {
        if (c is Map && _nodeMatchesQueryAndFilter(Map<String, dynamic>.from(c), query)) {
          anyChildMatch = true;
          break;
        }
      }
    }

    if (children is List && children.isNotEmpty) {
      return anyChildMatch || (textMatch && filterMatch && _selectedFilter == 0);
    }
    return textMatch && filterMatch;
  }

  bool get _hasAnyExpandable {
    for (final ch in _chapters) {
      final c = ch['children'];
      if (c is List && c.isNotEmpty) return true;
    }
    return false;
  }

  bool get _allExpanded {
    final expandableIds = <int>[];
    void collect(List<Map<String, dynamic>> list) {
      for (final n in list) {
        final ch = n['children'];
        if (ch is List && ch.isNotEmpty) {
          final id = int.tryParse((n['id'] ?? 0).toString()) ?? 0;
          if (id > 0) expandableIds.add(id);
          collect(ch.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
        }
      }
    }
    collect(_chapters);
    return expandableIds.isNotEmpty && expandableIds.every(_expandedChapterIds.contains);
  }

  void _toggleExpandAll() {
    final expandableIds = <int>[];
    void collect(List<Map<String, dynamic>> list) {
      for (final n in list) {
        final ch = n['children'];
        if (ch is List && ch.isNotEmpty) {
          final id = int.tryParse((n['id'] ?? 0).toString()) ?? 0;
          if (id > 0) expandableIds.add(id);
          collect(ch.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
        }
      }
    }
    collect(_chapters);

    setState(() {
      if (_allExpanded) {
        _expandedChapterIds.clear();
      } else {
        _expandedChapterIds.addAll(expandableIds);
      }
    });
  }

  Future<void> _toggleBookmark(int topicId) async {
    if (topicId <= 0) return;
    final updated = await _SyllabusProgressStore.toggleBookmark(_rootId, topicId);
    if (mounted) {
      setState(() => _bookmarkedIds = updated);
    }
  }

  Future<void> _openTopicStudy(Map<String, dynamic> topicNode) async {
    final int topicId = int.tryParse((topicNode['id'] ?? 0).toString()) ?? 0;
    if (topicId <= 0) return;
    final int rootId = _rootId;
    final String topicTitle = (topicNode['keyword'] ?? _requestedTitle).toString();
    final String bookTitle = (_root['keyword'] ?? _requestedTitle).toString();

    await _SyllabusProgressStore.setLastOpened(rootId, topicId, topicTitle);

    await Get.to(
      () => SyllabusTopicStudyPage(
        topicId: topicId,
        rootId: rootId,
        topicTitle: topicTitle,
        bookTitle: bookTitle,
        orderedTopics: _orderedStudyTopics,
      ),
      transition: Transition.cupertino,
    );

    await _loadLocalProgress();
  }

  @override
  Widget build(BuildContext context) {
    final String bookTitle = (_root['keyword'] ?? _requestedTitle).toString();
    final int rootDirectQ = int.tryParse((_root['question_count'] ?? 0).toString()) ?? 0;
    final bool rootHasNote = _root['has_note'] == true;
    final List<Map<String, dynamic>> visibleChapters = _chapters
        .where((c) => _nodeMatchesQueryAndFilter(c, _searchQuery.trim()))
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
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
                            children: [
                              _buildBookCoverCard(bookTitle, rootDirectQ, rootHasNote),
                              if (_lastOpened != null) ...[
                                const SizedBox(height: 12),
                                _buildContinueReadingCard(_lastOpened!),
                              ],
                              const SizedBox(height: 14),
                              _buildBookSearchBar(),
                              const SizedBox(height: 10),
                              _buildFilterPills(),
                              const SizedBox(height: 14),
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
    final int doneLeaves = _orderedStudyTopics
        .where((t) => _completedIds.contains(int.tryParse((t['id'] ?? 0).toString()) ?? 0))
        .length;
    final int totalLeaves = _orderedStudyTopics.length;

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
          const SizedBox(width: 2),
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
                Text(
                  totalLeaves > 0
                      ? 'Course Book • $doneLeaves/$totalLeaves chapters read'
                      : 'Mapped Syllabus Study Book',
                  style: const TextStyle(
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
    final int totalLeaves = _orderedStudyTopics.length;
    final int doneLeaves = _orderedStudyTopics
        .where((t) => _completedIds.contains(int.tryParse((t['id'] ?? 0).toString()) ?? 0))
        .length;
    final double progress = totalLeaves > 0 ? (doneLeaves / totalLeaves).clamp(0.0, 1.0) : 0.0;
    final int pct = (progress * 100).round();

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
              size: 112,
              color: Colors.white.withValues(alpha: 0.1),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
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
                    const Spacer(),
                    if (totalLeaves > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '$pct% Done',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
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
                    _coverStatChip(Icons.library_books_rounded, '$_totalChapters Units'),
                    if (totalLeaves > 0)
                      _coverStatChip(Icons.article_outlined, '$totalLeaves Lessons'),
                    _coverStatChip(Icons.quiz_rounded, '$_totalMappedQuestions Mapped Qs'),
                  ],
                ),
                if (totalLeaves > 0) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 7,
                            backgroundColor: Colors.white.withValues(alpha: 0.22),
                            valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '$doneLeaves / $totalLeaves',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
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
                              'Full Course Practice ($rootDirectQ Mapped Qs)',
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

  Widget _buildContinueReadingCard(Map<String, dynamic> last) {
    final int tid = int.tryParse((last['id'] ?? 0).toString()) ?? 0;
    final String kw = (last['keyword'] ?? '').toString().trim();
    if (tid <= 0 || kw.isEmpty) return const SizedBox.shrink();

    return InkWell(
      onTap: () => _openTopicStudy(last),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: _sheetBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _green1.withValues(alpha: 0.35), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: _green1.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: _green1.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.play_arrow_rounded, color: _green1, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'CONTINUE STUDYING',
                    style: TextStyle(
                      color: _green1,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    kw,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _inkDark,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _green1,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'Resume',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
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
          hintText: 'Search chapters or lessons inside book...',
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

  Widget _buildFilterPills() {
    final int bmCount = _bookmarkedIds.length;
    final int unreadCount = _orderedStudyTopics
        .where((t) => !_completedIds.contains(int.tryParse((t['id'] ?? 0).toString()) ?? 0))
        .length;

    final List<(int, String, IconData)> pills = [
      (0, 'All', Icons.library_books_rounded),
      (1, 'With Notes', Icons.menu_book_rounded),
      (2, 'Unread ($unreadCount)', Icons.hourglass_bottom_rounded),
      (3, bmCount > 0 ? 'Starred ($bmCount)' : 'Starred', Icons.star_rounded),
    ];

    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: pills.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, idx) {
          final (id, label, icon) = pills[idx];
          final bool active = _selectedFilter == id;
          return GestureDetector(
            onTap: () => setState(() => _selectedFilter = id),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: active ? _green1 : _sheetBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: active ? _green1 : Colors.brown.withValues(alpha: 0.18),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: active ? Colors.white : _inkMid),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: TextStyle(
                      color: active ? Colors.white : _inkDark,
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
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
        if (_hasAnyExpandable)
          InkWell(
            onTap: _toggleExpandAll,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text(
                _allExpanded ? 'Collapse All' : 'Expand All',
                style: const TextStyle(
                  color: _green1,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          )
        else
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
    final bool isDone = _completedIds.contains(chapterId);
    final bool isStarred = _bookmarkedIds.contains(chapterId);

    final List<Map<String, dynamic>> rawChildren = (chapter['children'] is List)
        ? (chapter['children'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((c) => _nodeMatchesQueryAndFilter(c, _searchQuery.trim()))
            .toList()
        : const [];

    final bool hasChildren = rawChildren.isNotEmpty;
    final bool isExpanded = _searchQuery.trim().isNotEmpty ||
        _selectedFilter != 0 ||
        _expandedChapterIds.contains(chapterId);
    final String chapNoStr = chapterNumber.toString().padLeft(2, '0');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _sheetBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDone
              ? _green1.withValues(alpha: 0.35)
              : Colors.brown.withValues(alpha: 0.14),
        ),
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
            Container(
              width: 5,
              decoration: BoxDecoration(
                color: isDone ? _green2 : _green1,
                borderRadius: const BorderRadius.only(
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
                      padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isDone
                                  ? _green1
                                  : _green1.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: _green1.withValues(alpha: 0.25)),
                            ),
                            child: isDone
                                ? const Icon(Icons.check_rounded, color: Colors.white, size: 19)
                                : Text(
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
                                    if (hasChildren)
                                      _miniBadge(
                                        Icons.folder_copy_outlined,
                                        '${rawChildren.length} Chapters',
                                        const Color(0xFF7C3AED),
                                      ),
                                    if (hasNote)
                                      _miniBadge(
                                        Icons.menu_book_rounded,
                                        'Note',
                                        const Color(0xFF0284C7),
                                      ),
                                    if (subtreeQ > 0)
                                      _miniBadge(
                                        Icons.quiz_outlined,
                                        '$subtreeQ Qs',
                                        _green1,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (!hasChildren)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _toggleBookmark(chapterId),
                              icon: Icon(
                                isStarred ? Icons.star_rounded : Icons.star_border_rounded,
                                color: isStarred ? const Color(0xFFF59E0B) : Colors.grey.shade400,
                                size: 20,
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
                              padding: EdgeInsets.only(top: 8, right: 6),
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
                      padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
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
    final int nodeId = int.tryParse((node['id'] ?? 0).toString()) ?? 0;
    final String title = (node['keyword'] ?? '').toString();
    final int qCount = int.tryParse((node['subtree_question_count'] ?? node['question_count'] ?? 0).toString()) ?? 0;
    final bool hasNote = node['has_note'] == true;
    final bool isDone = _completedIds.contains(nodeId);
    final bool isStarred = _bookmarkedIds.contains(nodeId);

    final List<Map<String, dynamic>> nested = (node['children'] is List)
        ? (node['children'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((c) => _nodeMatchesQueryAndFilter(c, _searchQuery.trim()))
            .toList()
        : const [];

    final bool hasNested = nested.isNotEmpty;
    final bool isExpanded = _searchQuery.trim().isNotEmpty ||
        _selectedFilter != 0 ||
        _expandedChapterIds.contains(nodeId) ||
        !hasNested;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _openTopicStudy(node),
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
            decoration: BoxDecoration(
              color: hasNested
                  ? _green1.withValues(alpha: 0.05)
                  : (isDone ? _green1.withValues(alpha: 0.04) : Colors.transparent),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                if (isDone && !hasNested)
                  const Icon(Icons.check_circle_rounded, color: _green1, size: 16)
                else
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: _green1.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      sectionNum,
                      style: const TextStyle(
                        color: _green1,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: _inkDark,
                      fontSize: hasNested ? 14 : 13.5,
                      fontWeight: hasNested ? FontWeight.w700 : FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ),
                if (hasNote)
                  const Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: Icon(Icons.menu_book_rounded, size: 14, color: Color(0xFF0284C7)),
                  ),
                if (qCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      '$qCount Qs',
                      style: const TextStyle(
                        color: _green1,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (!hasNested)
                  GestureDetector(
                    onTap: () => _toggleBookmark(nodeId),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(
                        isStarred ? Icons.star_rounded : Icons.star_border_rounded,
                        size: 18,
                        color: isStarred ? const Color(0xFFF59E0B) : Colors.grey.shade400,
                      ),
                    ),
                  ),
                if (hasNested)
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        if (_expandedChapterIds.contains(nodeId)) {
                          _expandedChapterIds.remove(nodeId);
                        } else {
                          _expandedChapterIds.add(nodeId);
                        }
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(
                        isExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: _green1,
                      ),
                    ),
                  )
                else
                  const Icon(Icons.chevron_right_rounded, size: 17, color: _inkMid),
              ],
            ),
          ),
        ),
        if (hasNested && isExpanded)
          Container(
            margin: const EdgeInsets.only(left: 14, top: 2, bottom: 4),
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: _green1.withValues(alpha: 0.22), width: 1.5),
              ),
            ),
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
    String msg = 'No chapters mapped under this syllabus yet';
    if (_searchQuery.isNotEmpty) {
      msg = 'No chapters matching "$_searchQuery"';
    } else if (_selectedFilter == 3) {
      msg = 'No starred chapters yet. Tap ★ on any lesson to bookmark it.';
    } else if (_selectedFilter == 2) {
      msg = 'Great job! Every chapter in this book is completed.';
    } else if (_selectedFilter == 1) {
      msg = 'No chapters with notes found in this filter.';
    }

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
            msg,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _inkDark,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (_selectedFilter != 0 || _searchQuery.isNotEmpty) ...[
            const SizedBox(height: 12),
            TextButton(
              onPressed: () {
                _searchCtrl.clear();
                setState(() {
                  _searchQuery = '';
                  _selectedFilter = 0;
                });
              },
              child: const Text(
                'Show All Chapters',
                style: TextStyle(color: _green1, fontWeight: FontWeight.w700),
              ),
            ),
          ],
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
/// plus continuous Prev/Next book navigation, completion mark, bookmarks, and reader comfort settings.
class SyllabusTopicStudyPage extends StatefulWidget {
  final int topicId;
  final int rootId;
  final String topicTitle;
  final String bookTitle;
  final List<Map<String, dynamic>> orderedTopics;

  const SyllabusTopicStudyPage({
    super.key,
    required this.topicId,
    required this.rootId,
    required this.topicTitle,
    required this.bookTitle,
    this.orderedTopics = const [],
  });

  @override
  State<SyllabusTopicStudyPage> createState() => _SyllabusTopicStudyPageState();
}

class _SyllabusTopicStudyPageState extends State<SyllabusTopicStudyPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  late int _currentTopicId;
  late String _keyword;
  bool _isLoading = true;
  String _errorMessage = '';
  String _description = '';
  String _summary = '';
  String _point = '';
  List<String> _summaryLines = [];
  List<dynamic> _pointByPoint = [];
  List<Map<String, dynamic>> _children = [];
  List<dynamic> _questions = [];

  Set<int> _completedIds = <int>{};
  Set<int> _bookmarkedIds = <int>{};
  String _readerTheme = 'paper'; // 'paper' | 'light' | 'dark'
  double _textScale = 1.0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _currentTopicId = widget.topicId;
    _keyword = widget.topicTitle;
    _initLoad();
  }

  Future<void> _initLoad() async {
    final (theme, scale) = await _SyllabusProgressStore.getReaderPrefs();
    final done = await _SyllabusProgressStore.getCompleted(widget.rootId);
    final bms = await _SyllabusProgressStore.getBookmarks(widget.rootId);
    if (mounted) {
      setState(() {
        _readerTheme = theme;
        _textScale = scale;
        _completedIds = done;
        _bookmarkedIds = bms;
      });
    }
    await _fetchMappedTopic();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  int get _currentOrderIndex => widget.orderedTopics.indexWhere(
        (t) => (int.tryParse((t['id'] ?? 0).toString()) ?? 0) == _currentTopicId,
      );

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
          'kid': _currentTopicId.toString(),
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
            await _SyllabusProgressStore.setLastOpened(
              widget.rootId,
              _currentTopicId,
              _keyword,
            );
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

  void _switchToTopicInBook(Map<String, dynamic> node) {
    final int nextId = int.tryParse((node['id'] ?? 0).toString()) ?? 0;
    if (nextId <= 0 || nextId == _currentTopicId) return;
    setState(() {
      _currentTopicId = nextId;
      _keyword = (node['keyword'] ?? 'Study').toString();
    });
    _tabController.animateTo(0);
    _fetchMappedTopic();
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
            orderedTopics: widget.orderedTopics,
          ),
          preventDuplicates: false,
          transition: Transition.cupertino,
        );
        return;
      }
    }
    StudyModeHelper.open(keyword: subKw, category: _keyword);
  }

  Future<void> _toggleDone() async {
    final updated = await _SyllabusProgressStore.toggleCompleted(widget.rootId, _currentTopicId);
    if (mounted) setState(() => _completedIds = updated);
  }

  Future<void> _toggleBookmark() async {
    final updated = await _SyllabusProgressStore.toggleBookmark(widget.rootId, _currentTopicId);
    if (mounted) setState(() => _bookmarkedIds = updated);
  }

  void _openReaderSettingsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.tune_rounded, color: AppTheme.primary),
                      const SizedBox(width: 8),
                      const Text(
                        'Reading Comfort',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textDark,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.grey),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Note Text Size',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textMid),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [0.9, 1.0, 1.15, 1.3].map((val) {
                      final bool active = (_textScale - val).abs() < 0.04;
                      final String label = val == 0.9
                          ? 'Small'
                          : (val == 1.0 ? 'Normal' : (val == 1.15 ? 'Large' : 'XL'));
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () {
                              setModalState(() {});
                              setState(() => _textScale = val);
                              _SyllabusProgressStore.saveReaderPrefs(_readerTheme, val);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: active ? AppTheme.primary : Colors.grey.shade100,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                label,
                                style: TextStyle(
                                  color: active ? Colors.white : AppTheme.textDark,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Reading Surface',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textMid),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      ('paper', 'Warm Paper', const Color(0xFFFBF8F1)),
                      ('light', 'Crisp Light', const Color(0xFFF4FBF4)),
                      ('dark', 'Night Slate', const Color(0xFF18221D)),
                    ].map((opt) {
                      final (key, label, swatch) = opt;
                      final bool active = _readerTheme == key;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              setModalState(() {});
                              setState(() => _readerTheme = key);
                              _SyllabusProgressStore.saveReaderPrefs(key, _textScale);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: swatch,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: active ? AppTheme.primary : Colors.grey.shade300,
                                  width: active ? 2 : 1,
                                ),
                              ),
                              child: Text(
                                label,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: key == 'dark' ? Colors.white : AppTheme.textDark,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Color get _surfaceBg {
    if (_readerTheme == 'paper') return const Color(0xFFFBF8F1);
    if (_readerTheme == 'dark') return const Color(0xFF131D18);
    return AppTheme.background;
  }

  bool get _isDarkSurface => _readerTheme == 'dark';

  @override
  Widget build(BuildContext context) {
    final String topic = _keyword.isNotEmpty ? _keyword : widget.topicTitle;
    final bool isStarred = _bookmarkedIds.contains(_currentTopicId);
    final int idx = _currentOrderIndex;
    final bool showBookFooter = widget.orderedTopics.length > 1 && idx >= 0;

    return Scaffold(
      backgroundColor: _surfaceBg,
      bottomNavigationBar: showBookFooter ? _buildBottomBookBar(idx) : _buildMarkDoneOnlyBar(),
      body: Stack(
        children: [
          if (!_isDarkSurface) AppTheme.buildImmersiveBackground(context),
          Column(
            children: [
              _buildTopicAppBar(topic, isStarred),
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
                                    style: TextStyle(
                                      color: _isDarkSurface ? Colors.white70 : AppTheme.textMid,
                                    ),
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
                        : Column(
                            children: [
                              Container(
                                margin: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: _isDarkSurface
                                      ? Colors.white.withValues(alpha: 0.08)
                                      : Colors.white.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: _isDarkSurface
                                        ? Colors.white.withValues(alpha: 0.14)
                                        : Colors.white.withValues(alpha: 0.4),
                                  ),
                                ),
                                child: TabBar(
                                  controller: _tabController,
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
                                  unselectedLabelColor: _isDarkSurface ? Colors.white70 : AppTheme.textMid,
                                  labelStyle: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                  tabs: [
                                    const Tab(text: 'Note'),
                                    Tab(text: _questions.isNotEmpty ? 'Questions (${_questions.length})' : 'Questions'),
                                    const Tab(text: 'Exam'),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: TabBarView(
                                  controller: _tabController,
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
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopicAppBar(String topic, bool isStarred) {
    return SafeArea(
      bottom: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 6, 8, 6),
        decoration: BoxDecoration(
          color: _isDarkSurface ? const Color(0xFF18251F) : Colors.white.withValues(alpha: 0.92),
          border: Border(
            bottom: BorderSide(
              color: _isDarkSurface
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.05),
            ),
          ),
        ),
        child: Row(
          children: [
            IconButton(
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                color: _isDarkSurface ? Colors.white : AppTheme.textDark,
                size: 20,
              ),
              onPressed: () => Get.back(),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.bookTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    topic,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _isDarkSurface ? Colors.white : AppTheme.textDark,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: isStarred ? 'Remove Star' : 'Star for Revision',
              icon: Icon(
                isStarred ? Icons.star_rounded : Icons.star_border_rounded,
                color: isStarred ? const Color(0xFFF59E0B) : (_isDarkSurface ? Colors.white60 : AppTheme.textMid),
                size: 22,
              ),
              onPressed: _toggleBookmark,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Reading Comfort (Size & Theme)',
              icon: Icon(
                Icons.text_fields_rounded,
                color: _isDarkSurface ? Colors.white70 : AppTheme.primary,
                size: 21,
              ),
              onPressed: _openReaderSettingsSheet,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Open Read Mode (Swipe Pages)',
              icon: Icon(
                Icons.chrome_reader_mode_rounded,
                color: _isDarkSurface ? Colors.white70 : AppTheme.primary,
                size: 21,
              ),
              onPressed: () => _launchReadMode(topic),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Open Study Mode',
              icon: Icon(
                Icons.auto_stories_rounded,
                color: _isDarkSurface ? Colors.white70 : AppTheme.primary,
                size: 21,
              ),
              onPressed: () => _launchStudyMode(topic),
            ),
          ],
        ),
      ),
    );
  }

  void _launchReadMode(String topic) {
    ReadModeHelper.open(
      keyword: topic,
      kid: _currentTopicId,
      title: topic,
      description: _description,
      summary: _summary,
      summaryLines: _summaryLines,
      pointByPoint: _pointByPoint,
      point: _point,
    );
  }

  void _launchStudyMode(String topic) {
    StudyModeHelper.open(
      keyword: topic,
      kid: _currentTopicId,
      description: _description,
      summary: _summary,
      summaryLines: _summaryLines,
      pointByPoint: _pointByPoint,
      point: _point,
      title: topic,
    );
  }

  Widget _buildBottomBookBar(int idx) {
    final bool hasPrev = idx > 0;
    final bool hasNext = idx < widget.orderedTopics.length - 1;
    final bool isDone = _completedIds.contains(_currentTopicId);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: _isDarkSurface ? const Color(0xFF18251F) : Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            _navPillButton(
              icon: Icons.arrow_back_rounded,
              label: 'Prev',
              enabled: hasPrev,
              onTap: hasPrev
                  ? () => _switchToTopicInBook(widget.orderedTopics[idx - 1])
                  : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: _toggleDone,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                  decoration: BoxDecoration(
                    color: isDone
                        ? AppTheme.primary
                        : AppTheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.primary.withValues(alpha: isDone ? 1.0 : 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        isDone ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
                        size: 16,
                        color: isDone ? Colors.white : AppTheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          isDone
                              ? 'Completed (${idx + 1}/${widget.orderedTopics.length})'
                              : 'Mark Done (${idx + 1}/${widget.orderedTopics.length})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isDone ? Colors.white : AppTheme.primary,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _navPillButton(
              icon: Icons.arrow_forward_rounded,
              label: 'Next',
              enabled: hasNext,
              iconTrailing: true,
              onTap: hasNext
                  ? () => _switchToTopicInBook(widget.orderedTopics[idx + 1])
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMarkDoneOnlyBar() {
    final bool isDone = _completedIds.contains(_currentTopicId);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      decoration: BoxDecoration(
        color: _isDarkSurface ? const Color(0xFF18251F) : Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _toggleDone,
            icon: Icon(
              isDone ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
              size: 18,
            ),
            label: Text(isDone ? 'Completed' : 'Mark Chapter Completed'),
            style: ElevatedButton.styleFrom(
              backgroundColor: isDone ? AppTheme.primary : AppTheme.primary.withValues(alpha: 0.12),
              foregroundColor: isDone ? Colors.white : AppTheme.primary,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _navPillButton({
    required IconData icon,
    required String label,
    required bool enabled,
    bool iconTrailing = false,
    VoidCallback? onTap,
  }) {
    final Color fg = enabled
        ? (_isDarkSurface ? Colors.white : AppTheme.textDark)
        : Colors.grey.shade400;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: _isDarkSurface
              ? Colors.white.withValues(alpha: enabled ? 0.1 : 0.03)
              : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!iconTrailing) ...[
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
            if (iconTrailing) ...[
              const SizedBox(width: 4),
              Icon(icon, size: 16, color: fg),
            ],
          ],
        ),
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

    if (!hasAnyNote && _children.isNotEmpty) {
      return ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1B8A4E), Color(0xFF27AE60)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(Icons.account_tree_rounded, color: Colors.white, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_children.length} Chapters in $topicName',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Select a chapter below to read its notes & practice',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (_questions.isNotEmpty)
                  TextButton(
                    onPressed: () => _tabController.animateTo(1),
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.2),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text('${_questions.length} Qs →'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ...List.generate(_children.length, (i) {
            final ch = _children[i];
            final String cname = (ch['keyword'] ?? '').toString();
            final bool chDone = _completedIds.contains(int.tryParse((ch['id'] ?? 0).toString()) ?? 0);
            final bool chHasNote = ch['has_note'] == true;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: ListTile(
                onTap: () => _openChildOrStudyMode(cname),
                leading: CircleAvatar(
                  radius: 17,
                  backgroundColor: chDone
                      ? AppTheme.primary
                      : AppTheme.primary.withValues(alpha: 0.12),
                  child: chDone
                      ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
                      : Text(
                          '${i + 1}',
                          style: const TextStyle(
                            color: AppTheme.primary,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                ),
                title: Text(
                  cname,
                  style: const TextStyle(
                    color: AppTheme.textDark,
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                  ),
                ),
                subtitle: chHasNote
                    ? const Text(
                        'Includes Notes & Revision Cards',
                        style: TextStyle(color: Color(0xFF0284C7), fontSize: 11.5),
                      )
                    : null,
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15, color: AppTheme.textMid),
              ),
            );
          }),
        ],
      );
    }

    if (!hasAnyNote) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.notes_rounded, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              Text(
                'No Note Available',
                style: TextStyle(
                  color: _isDarkSurface ? Colors.white70 : Colors.grey,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              if (_questions.isNotEmpty)
                ElevatedButton.icon(
                  onPressed: () => _tabController.animateTo(1),
                  icon: const Icon(Icons.quiz_outlined, size: 17),
                  label: Text('View ${_questions.length} Questions'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final media = MediaQuery.of(context);
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Quick immersive Swipe Read Mode banner right inside Note tab
          InkWell(
            onTap: () => _launchReadMode(topicName),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF0284C7).withValues(alpha: _isDarkSurface ? 0.22 : 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.28),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.chrome_reader_mode_rounded, color: Color(0xFF0284C7), size: 19),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Open Distraction-Free Swipe Read Mode',
                      style: TextStyle(
                        color: _isDarkSurface ? Colors.white : const Color(0xFF0C4A6E),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Icon(Icons.swipe_rounded, color: Color(0xFF0284C7), size: 18),
                ],
              ),
            ),
          ),
          MediaQuery(
            data: media.copyWith(textScaler: TextScaler.linear(_textScale)),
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
          ),
        ],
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
              Text(
                'No Questions Mapped',
                style: TextStyle(
                  color: _isDarkSurface ? Colors.white70 : Colors.grey,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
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
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
          child: Row(
            children: [
              Text(
                'Question Feed',
                style: TextStyle(
                  color: _isDarkSurface ? Colors.white : AppTheme.textDark,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _tabController.animateTo(2),
                icon: const Icon(Icons.rocket_launch_rounded, size: 14),
                label: Text('Practice ${_questions.length} Qs'),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  backgroundColor: AppTheme.primary.withValues(alpha: 0.1),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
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
                duration: Duration(milliseconds: 350 + (i * 40).clamp(0, 350)),
                curve: Curves.easeOutCubic,
                builder: (context, value, child) {
                  return Transform.translate(
                    offset: Offset(0, 24 * (1 - value)),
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
              Text(
                'No Questions Available for Practice Exam',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _isDarkSurface ? Colors.white70 : Colors.grey,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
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
              color: _isDarkSurface ? Colors.white.withValues(alpha: 0.08) : AppTheme.background,
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.primary.withValues(alpha: 0.15), width: 2),
            ),
            child: const Icon(Icons.rocket_launch_rounded, size: 64, color: AppTheme.primary),
          ),
          const SizedBox(height: 32),
          Text(
            'Ready for a Challenge?',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: _isDarkSurface ? Colors.white : const Color(0xFF0D3320),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Test your knowledge with a practice session based on these ${_questions.length} questions.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _isDarkSurface ? Colors.white70 : Colors.grey.shade600,
              fontSize: 15,
              height: 1.5,
            ),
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
              color: AppTheme.primary.withValues(alpha: 0.7),
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
