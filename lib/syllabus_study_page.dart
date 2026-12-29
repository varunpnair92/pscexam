import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_config.dart';
import 'app_theme.dart';
import 'auth_controller.dart';
import 'math_formula.dart';
import 'modern_study_card.dart';
import 'page_guide_helper.dart';
import 'read_mode_page.dart';
import 'spotlight_tour.dart';
import 'smart_note_parser.dart';
import 'study_hub_features.dart';
import 'study_mode_page.dart';
import 'syllabus_offline_store.dart';

/// Local persistence for per-course progress, bookmarks, last-opened topic, and reading prefs.
class _SyllabusProgressStore {
  static String _doneKey(int rootId) => 'syllabus_done_$rootId';
  static String _bmKey(int rootId) => 'syllabus_bm_$rootId';
  static String _lastKey(int rootId) => 'syllabus_last_$rootId';
  static const String _themeKey = 'syllabus_reader_surface';
  static const String _scaleKey = 'syllabus_reader_scale';

  static Future<Set<int>> getCompleted(int rootId) async {
    if (rootId <= 0) return <int>{};
    final prefs = await AppHttpClient.getPrefs();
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
      final prefs = await AppHttpClient.getPrefs();
      await prefs.setStringList(
        _doneKey(rootId),
        current.map((e) => e.toString()).toList(),
      );
    }
    return current;
  }

  static Future<Set<int>> getBookmarks(int rootId) async {
    if (rootId <= 0) return <int>{};
    final prefs = await AppHttpClient.getPrefs();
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
      final prefs = await AppHttpClient.getPrefs();
      await prefs.setStringList(
        _bmKey(rootId),
        current.map((e) => e.toString()).toList(),
      );
    }
    return current;
  }

  static Future<Map<String, dynamic>?> getLastOpened(int rootId) async {
    if (rootId <= 0) return null;
    final prefs = await AppHttpClient.getPrefs();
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

/// Session response cache for Syllabus books & topics so switching chapters,
/// stepping Prev/Next, or revisiting back inside a course loads in 0ms.
class _SyllabusResponseMemoryCache {
  static const Duration _ttl = Duration(minutes: 5);
  static const int _maxBooks = 15;
  static const int _maxTopics = 60;

  static final Map<String, (DateTime, Map<String, dynamic>)> _books = {};
  static final Map<String, (DateTime, Map<String, dynamic>)> _topics = {};

  static Map<String, dynamic>? getBook(String key) {
    final entry = _books[key];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.$1) > _ttl) {
      _books.remove(key);
      return null;
    }
    return entry.$2;
  }

  static void putBook(String key, Map<String, dynamic> data) {
    if (_books.length >= _maxBooks && !_books.containsKey(key)) {
      _books.remove(_books.keys.first);
    }
    _books[key] = (DateTime.now(), data);
  }

  static Map<String, dynamic>? getTopic(int rootId, int topicId) {
    final key = '$rootId:$topicId';
    final entry = _topics[key];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.$1) > _ttl) {
      _topics.remove(key);
      return null;
    }
    return entry.$2;
  }

  static void putTopic(int rootId, int topicId, Map<String, dynamic> data) {
    final key = '$rootId:$topicId';
    if (_topics.length >= _maxTopics && !_topics.containsKey(key)) {
      _topics.remove(_topics.keys.first);
    }
    _topics[key] = (DateTime.now(), data);
  }

  static void invalidateBookAndTopics(String bookKey, int rootId) {
    _books.remove(bookKey);
    if (rootId > 0) {
      _books.remove('kid:$rootId');
      final prefix = '$rootId:';
      _topics.removeWhere((k, _) => k.startsWith(prefix));
    }
  }
}

/// Course-wise Interactive Syllabus Book Page (navigation: `syllabusstudy`).
/// Shows strictly mapped course chapters in an immersive learning-path layout,
/// unwrapping redundant single-child container folders so lessons sit front and center.
class SyllabusStudyPage extends StatefulWidget {
  const SyllabusStudyPage({super.key});

  @override
  State<SyllabusStudyPage> createState() => _SyllabusStudyPageState();
}

class _SyllabusStudyPageState extends State<SyllabusStudyPage> {
  static const Color _paperBg = Color(0xFFF9F6EE);
  static const Color _sheetBg = Color(0xFFFFFFFF);
  static const Color _inkDark = Color(0xFF0F291E);
  static const Color _inkMid = Color(0xFF4F6B5C);
  static const Color _green1 = Color(0xFF15803D);
  static const Color _green2 = Color(0xFF22C55E);

  bool _isLoading = true;
  String _errorMessage = '';
  String _searchQuery = '';
  // 0 = All, 1 = With Notes, 2 = Unread, 3 = Starred
  int _selectedFilter = 0;

  final TextEditingController _searchCtrl = TextEditingController();
  final Set<int> _expandedChapterIds = <int>{};

  Map<String, dynamic> _root = {};
  List<Map<String, dynamic>> _rawChapters = [];
  List<Map<String, dynamic>> _navigationStack = [];
  int _minBackDepth = 0;
  List<Map<String, dynamic>> _orderedStudyTopics = [];
  int _totalMappedQuestions = 0;

  Set<int> _completedIds = <int>{};
  Set<int> _bookmarkedIds = <int>{};
  Map<String, dynamic>? _lastOpened;

  String _requestedTitle = 'Syllabus Book';
  String _requestedKeyword = '';
  int? _requestedKid;
  bool _offlineEnabled = false;
  bool _isOfflineSaved = false;
  bool _isDownloadingOffline = false;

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
    _offlineEnabled = SectionOfflineStore.isCurrentRouteOfflineEnabled(
      title: _requestedTitle,
    );

    _fetchSyllabusBook();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  int get _rootId => int.tryParse((_root['id'] ?? 0).toString()) ?? 0;

  Map<String, dynamic> get _currentScopeNode =>
      _navigationStack.isEmpty ? _root : _navigationStack.last;

  Map<String, dynamic>? get _currentScopeParent {
    if (_navigationStack.isEmpty) return null;
    if (_navigationStack.length == 1) return _root;
    return _navigationStack[_navigationStack.length - 2];
  }

  List<Map<String, dynamic>> get _displayChapters =>
      _navigationStack.isEmpty ? _rawChapters : _childrenOf(_currentScopeNode);

  bool get _canStepBack => _navigationStack.length > _minBackDepth;

  List<Map<String, dynamic>> _childrenOf(Map<String, dynamic> node) {
    final raw = node['children'];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  /// True when a node acts as a sub-unit / folder containing its own branch of cards
  /// (2+ child topics, or a nested chain with grandchildren). Single-child leaf
  /// chapters expand cleanly inline without forcing an extra tap.
  bool _isDrillableSection(Map<String, dynamic> node) {
    final sub = _childrenOf(node);
    if (sub.isEmpty) return false;
    if (sub.length >= 2) return true;
    return _childrenOf(sub.first).isNotEmpty;
  }

  /// Renders single-child unit containers with the same folder card style whenever
  /// sibling items at this level are drillable unit folders, preventing visual disorder.
  bool _shouldRenderAsFolderCard(
    Map<String, dynamic> node,
    List<Map<String, dynamic>> siblings,
  ) {
    if (_isDrillableSection(node)) return true;
    return _childrenOf(node).isNotEmpty && siblings.any(_isDrillableSection);
  }

  List<Map<String, dynamic>> _leafNodesOf(Map<String, dynamic> node) {
    final sub = _childrenOf(node);
    if (sub.isEmpty) return [node];
    final List<Map<String, dynamic>> leaves = [];
    void walk(List<Map<String, dynamic>> list) {
      for (final item in list) {
        final nested = _childrenOf(item);
        if (nested.isEmpty) {
          leaves.add(item);
        } else {
          walk(nested);
        }
      }
    }
    walk(sub);
    return leaves;
  }

  int _subtreeQuestionCount(Map<String, dynamic> node) {
    final int nid = int.tryParse((node['id'] ?? 0).toString()) ?? 0;
    if (nid > 0 && nid == _rootId && _totalMappedQuestions > 0) {
      return _totalMappedQuestions;
    }
    final int? subQ = int.tryParse((node['subtree_question_count'] ?? '').toString());
    if (subQ != null) return subQ;
    final int q = int.tryParse((node['question_count'] ?? 0).toString()) ?? 0;
    if (q > 0) return q;
    int sum = 0;
    for (final c in _childrenOf(node)) {
      sum += _subtreeQuestionCount(c);
    }
    return sum;
  }

  /// Unwraps initial single-child container folders (e.g. `LDC -> പൊതുവിജ്ഞാനം -> ചരിത്രം`)
  /// so the first multi-child branch opens immediately while retaining full breadcrumbs.
  void _prepareInitialNavigation(List<Map<String, dynamic>> rawChapters) {
    final List<Map<String, dynamic>> stack = [];
    List<Map<String, dynamic>> current = rawChapters;

    while (current.length == 1) {
      final onlyNode = current.first;
      final sub = _childrenOf(onlyNode);
      if (sub.isEmpty) break;
      stack.add(onlyNode);
      current = sub;
    }

    _navigationStack = stack;
    _minBackDepth = stack.length;
  }

  void _enterSection(Map<String, dynamic> section) {
    if (_childrenOf(section).isEmpty) {
      _openTopicStudy(section);
      return;
    }
    setState(() {
      _navigationStack = [..._navigationStack, section];
      _expandedChapterIds.clear();
      _searchCtrl.clear();
      _searchQuery = '';
      _buildOrderedStudyList(_displayChapters);
    });
  }

  void _jumpToBreadcrumb(int crumbIndex) {
    // crumbIndex 0 == _root (_navigationStack empty); i > 0 == _navigationStack.sublist(0, i)
    final int targetLen = crumbIndex.clamp(0, _navigationStack.length);
    setState(() {
      _navigationStack = _navigationStack.sublist(0, targetLen);
      if (targetLen < _minBackDepth) {
        _minBackDepth = targetLen;
      }
      _expandedChapterIds.clear();
      _searchCtrl.clear();
      _searchQuery = '';
      _buildOrderedStudyList(_displayChapters);
    });
  }

  void _switchToSibling(Map<String, dynamic> sibling) {
    if (_navigationStack.isEmpty) return;
    final int sibId = int.tryParse((sibling['id'] ?? 0).toString()) ?? 0;
    final int curId = int.tryParse((_navigationStack.last['id'] ?? 0).toString()) ?? 0;
    if (sibId == curId) return;
    setState(() {
      _navigationStack = [
        ..._navigationStack.sublist(0, _navigationStack.length - 1),
        sibling,
      ];
      _expandedChapterIds.clear();
      _searchCtrl.clear();
      _searchQuery = '';
      _buildOrderedStudyList(_displayChapters);
    });
  }

  void _handleBackNavigation() {
    if (_canStepBack) {
      setState(() {
        _navigationStack = _navigationStack.sublist(0, _navigationStack.length - 1);
        _expandedChapterIds.clear();
        _searchCtrl.clear();
        _searchQuery = '';
        _buildOrderedStudyList(_displayChapters);
      });
    } else {
      Get.back();
    }
  }

  void _buildOrderedStudyList(List<Map<String, dynamic>> nodes) {
    final List<Map<String, dynamic>> leaves = [];
    void walk(List<Map<String, dynamic>> list) {
      for (final node in list) {
        final sub = _childrenOf(node);
        if (sub.isEmpty) {
          leaves.add(node);
        } else {
          walk(sub);
        }
      }
    }
    walk(nodes);
    _orderedStudyTopics = leaves;
  }

  Future<void> _loadLocalProgress() async {
    final rid = _rootId;
    if (rid <= 0) return;
    final done = await _SyllabusProgressStore.getCompleted(rid);
    final bms = await _SyllabusProgressStore.getBookmarks(rid);
    final last = await _SyllabusProgressStore.getLastOpened(rid);
    final savedOffline = await SyllabusOfflineStore.hasPack(rid);
    if (mounted) {
      setState(() {
        _completedIds = done;
        _bookmarkedIds = bms;
        _lastOpened = last;
        _isOfflineSaved = savedOffline;
      });
    }
  }

  static final RegExp _examPaperWrapperRe = RegExp(
    r'^\d{4}\s+.*\(\d+/\d{4}',
    caseSensitive: false,
  );
  static const Set<String> _explicitExamBranchNames = {
    'മോഡൽ പരീക്ഷ',
    'model exam',
    'mock test',
    'live exam',
    'booster exam',
    'exam',
    'exams',
  };

  bool _isExplicitExamNode(String name, String rootName) {
    final lower = name.trim().toLowerCase();
    final rootLower = rootName.trim().toLowerCase();
    if (lower.isEmpty || lower == rootLower) return false;
    final compact = lower.replaceAll(RegExp(r'\s+'), '');
    final rootCompact = rootLower.replaceAll(RegExp(r'\s+'), '');
    if (_explicitExamBranchNames.contains(lower)) return true;
    if (rootCompact.isNotEmpty &&
        RegExp('^${RegExp.escape(rootCompact)}[-_]?20\\d{2}\$').hasMatch(compact)) {
      return true;
    }
    return false;
  }

  List<Map<String, dynamic>> _sanitizeSyllabusChapters(
    List<Map<String, dynamic>> nodes,
    String rootName,
  ) {
    final List<Map<String, dynamic>> out = [];
    for (final raw in nodes) {
      final node = Map<String, dynamic>.from(raw);
      final name = (node['keyword'] ?? '').toString().trim();
      if (_isExplicitExamNode(name, rootName)) continue;

      final rawChildren = (node['children'] is List)
          ? (node['children'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];
      final cleanChildren = _sanitizeSyllabusChapters(rawChildren, rootName);

      if (_examPaperWrapperRe.hasMatch(name)) {
        // Unwrap exam-paper container (e.g. '2014 Ernakulam (01/2014-M)'),
        // promoting only real syllabus subtrees (with notes or nested topics).
        for (final ch in cleanChildren) {
          final chKids = _childrenOf(ch);
          final chHasNote = ch['has_note'] == true ||
              (ch['point'] ?? '').toString().trim().isNotEmpty;
          if (chKids.isNotEmpty || chHasNote) {
            out.add(ch);
          }
        }
        continue;
      }

      node['children'] = cleanChildren;
      out.add(node);
    }
    return out;
  }

  Future<void> _downloadOfflinePack() async {
    if (_isDownloadingOffline || _rootId <= 0) return;
    setState(() => _isDownloadingOffline = true);
    try {
      final uri = Uri.parse(AppConfig.syllabusOfflinePack).replace(
        queryParameters: {
          'kid': _rootId.toString(),
          if (_requestedKeyword.isNotEmpty) 'keyword': _requestedKeyword,
        },
      );
      final res = await AppHttpClient.get(
        uri,
        timeout: const Duration(seconds: 45),
        forceRefresh: true,
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic> && decoded['status'] == 'success') {
          await SyllabusOfflineStore.savePack(_rootId, decoded);
          if (mounted) {
            setState(() {
              _isOfflineSaved = true;
              _isDownloadingOffline = false;
            });
            Get.snackbar(
              'Saved Offline ✓',
              '${decoded['topics_count'] ?? 0} lessons downloaded for offline study!',
              snackPosition: SnackPosition.BOTTOM,
            );
          }
          return;
        }
      }
      if (mounted) setState(() => _isDownloadingOffline = false);
      Get.snackbar('Download Failed', 'Could not prepare offline pack (${res.statusCode}).');
    } catch (_) {
      if (mounted) setState(() => _isDownloadingOffline = false);
      Get.snackbar('Download Error', 'Check your connection and try again.');
    }
  }

  void _openMiniTestBuilderSheet() {
    final candidates = _orderedStudyTopics.isNotEmpty ? _orderedStudyTopics : _displayChapters;
    if (candidates.isEmpty) {
      Get.snackbar('Mini Test', 'No topics available to build a test.');
      return;
    }

    final Set<int> selectedIds = candidates
        .take(3)
        .map((c) => int.tryParse((c['id'] ?? 0).toString()) ?? 0)
        .where((id) => id > 0)
        .toSet();
    int questionLimit = 20;
    bool starting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.72,
              minChildSize: 0.45,
              maxChildSize: 0.92,
              builder: (ctx, scrollCtrl) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Icon(Icons.quiz_rounded, color: _green1, size: 22),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Custom Chapter Mini Test',
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: _inkDark,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              setModalState(() {
                                if (selectedIds.length == candidates.length) {
                                  selectedIds.clear();
                                } else {
                                  for (final c in candidates) {
                                    final id = int.tryParse((c['id'] ?? 0).toString()) ?? 0;
                                    if (id > 0) selectedIds.add(id);
                                  }
                                }
                              });
                            },
                            child: Text(
                              selectedIds.length == candidates.length ? 'Clear All' : 'Select All',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Text('Questions:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                          const SizedBox(width: 8),
                          for (final cnt in [10, 20, 30, 50])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text('$cnt'),
                                selected: questionLimit == cnt,
                                onSelected: (_) => setModalState(() => questionLimit = cnt),
                                selectedColor: _green1.withValues(alpha: 0.16),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView.builder(
                          controller: scrollCtrl,
                          itemCount: candidates.length,
                          itemBuilder: (_, i) {
                            final item = candidates[i];
                            final int tid = int.tryParse((item['id'] ?? 0).toString()) ?? 0;
                            final String title = (item['keyword'] ?? '').toString();
                            final int qCnt = _subtreeQuestionCount(item);
                            final bool checked = selectedIds.contains(tid);
                            return CheckboxListTile(
                              value: checked,
                              activeColor: _green1,
                              dense: true,
                              title: Text(
                                title,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                              ),
                              subtitle: qCnt > 0 ? Text('$qCnt scoped questions') : null,
                              onChanged: (v) {
                                setModalState(() {
                                  if (v == true && tid > 0) {
                                    selectedIds.add(tid);
                                  } else {
                                    selectedIds.remove(tid);
                                  }
                                });
                              },
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _green1,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: starting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.rocket_launch_rounded, size: 18),
                          label: Text(
                            starting
                                ? 'Preparing Test...'
                                : 'Start Mini Test (${selectedIds.length} Topics)',
                          ),
                          onPressed: (starting || selectedIds.isEmpty)
                              ? null
                              : () async {
                                  setModalState(() => starting = true);
                                  try {
                                    final res = await AppHttpClient.postJson(
                                      Uri.parse(AppConfig.syllabusMiniTest),
                                      body: {
                                        'root_kid': _rootId,
                                        'root_keyword': (_root['keyword'] ?? _requestedKeyword).toString(),
                                        'topic_kids': selectedIds.toList(),
                                        'limit': questionLimit,
                                      },
                                    );
                                    if (res.statusCode == 200) {
                                      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
                                      final qs = (decoded['questions'] as List?) ?? [];
                                      if (qs.isEmpty) {
                                        if (ctx.mounted) setModalState(() => starting = false);
                                        Get.snackbar('No Questions', 'Selected topics have no mapped MCQs.');
                                        return;
                                      }
                                      if (ctx.mounted) Navigator.pop(ctx);
                                      StudyStreakHelper.recordActivity(
                                        'mini_test',
                                        points: 15,
                                        course: (_root['keyword'] ?? _requestedKeyword).toString(),
                                      );
                                      Get.toNamed('/studyExam', arguments: qs);
                                      return;
                                    }
                                  } catch (_) {}
                                  if (ctx.mounted) setModalState(() => starting = false);
                                  Get.snackbar('Error', 'Unable to start mini test right now.');
                                },
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _applyBookPayload(Map<String, dynamic> decoded) {
    final rootMap = (decoded['root'] is Map)
        ? Map<String, dynamic>.from(decoded['root'])
        : <String, dynamic>{};
    final rootName = (rootMap['keyword'] ?? _requestedKeyword).toString();
    final rawList = (decoded['chapters'] is List) ? (decoded['chapters'] as List) : const [];
    final parsedChapters = _sanitizeSyllabusChapters(
      rawList.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(),
      rootName,
    );

    setState(() {
      _root = rootMap;
      _rawChapters = parsedChapters;
      _prepareInitialNavigation(parsedChapters);
      _buildOrderedStudyList(_displayChapters);
      _totalMappedQuestions =
          int.tryParse((decoded['total_mapped_questions'] ?? 0).toString()) ?? 0;
      _isLoading = false;
    });
  }

  Future<void> _fetchSyllabusBook({bool forceRefresh = false}) async {
    final Map<String, String> qp = {};
    if (_requestedKid != null && _requestedKid! > 0) {
      qp['kid'] = _requestedKid.toString();
    } else if (_requestedKeyword.isNotEmpty) {
      qp['keyword'] = _requestedKeyword;
    }
    qp['strict_root'] = '1';

    if (qp.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'No syllabus keyword configured on this node.';
      });
      return;
    }

    final String cacheKey = (_requestedKid != null && _requestedKid! > 0)
        ? 'kid:$_requestedKid'
        : 'kw:${_requestedKeyword.toLowerCase()}';

    if (forceRefresh) {
      _SyllabusResponseMemoryCache.invalidateBookAndTopics(cacheKey, _rootId);
    } else {
      final cachedBook = _SyllabusResponseMemoryCache.getBook(cacheKey);
      if (cachedBook != null) {
        if (mounted) {
          _errorMessage = '';
          _applyBookPayload(cachedBook);
          await _loadLocalProgress();
        }
        return;
      }
    }

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final uri = Uri.parse(AppConfig.syllabusStudy).replace(queryParameters: qp);
      final res = await AppHttpClient.get(
        uri,
        ttl: const Duration(minutes: 15),
        timeout: const Duration(seconds: 12),
        forceRefresh: forceRefresh,
      );

      if (res.statusCode == 200) {
        final decoded = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
        if (decoded is Map<String, dynamic>) {
          _SyllabusResponseMemoryCache.putBook(cacheKey, decoded);
          if (mounted) {
            _applyBookPayload(decoded);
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
      final offlineBook = (_requestedKid != null && _requestedKid! > 0)
          ? await SyllabusOfflineStore.getBook(_requestedKid!)
          : await SyllabusOfflineStore.getBookByKeyword(_requestedKeyword);
      if (offlineBook != null) {
        _SyllabusResponseMemoryCache.putBook(cacheKey, offlineBook);
        if (mounted) {
          _errorMessage = '';
          _applyBookPayload(offlineBook);
          await _loadLocalProgress();
        }
        return;
      }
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

    final sub = _childrenOf(node);
    bool anyChildMatch = false;
    for (final c in sub) {
      if (_nodeMatchesQueryAndFilter(c, query)) {
        anyChildMatch = true;
        break;
      }
    }

    if (sub.isNotEmpty) {
      return anyChildMatch || (textMatch && filterMatch && _selectedFilter == 0);
    }
    return textMatch && filterMatch;
  }

  bool get _hasAnyExpandable {
    for (final ch in _displayChapters) {
      if (!_isDrillableSection(ch) && _childrenOf(ch).isNotEmpty) return true;
    }
    return false;
  }

  bool get _allExpanded {
    final ids = <int>[];
    for (final ch in _displayChapters) {
      if (!_isDrillableSection(ch) && _childrenOf(ch).isNotEmpty) {
        final id = int.tryParse((ch['id'] ?? 0).toString()) ?? 0;
        if (id > 0) ids.add(id);
      }
    }
    return ids.isNotEmpty && ids.every(_expandedChapterIds.contains);
  }

  void _toggleExpandAll() {
    final ids = <int>[];
    for (final ch in _displayChapters) {
      if (!_isDrillableSection(ch) && _childrenOf(ch).isNotEmpty) {
        final id = int.tryParse((ch['id'] ?? 0).toString()) ?? 0;
        if (id > 0) ids.add(id);
      }
    }
    setState(() {
      if (_allExpanded) {
        _expandedChapterIds.clear();
      } else {
        _expandedChapterIds.addAll(ids);
      }
    });
  }

  Future<void> _toggleBookmark(int topicId) async {
    if (topicId <= 0) return;
    final updated = await _SyllabusProgressStore.toggleBookmark(_rootId, topicId);
    if (mounted) setState(() => _bookmarkedIds = updated);
  }

  Future<void> _openTopicStudy(Map<String, dynamic> topicNode, {int initialTab = 0}) async {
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
        initialTab: initialTab,
      ),
      transition: Transition.cupertino,
    );

    await _loadLocalProgress();
  }

  int? get _nextUnreadTopicId {
    for (final t in _orderedStudyTopics) {
      final tid = int.tryParse((t['id'] ?? 0).toString()) ?? 0;
      if (tid > 0 && !_completedIds.contains(tid)) return tid;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> scopeNode = _currentScopeNode;
    final String bookTitle = (_root['keyword'] ?? _requestedTitle).toString();
    final String scopeTitle = (scopeNode['keyword'] ?? bookTitle).toString();
    final int scopeQCount = _subtreeQuestionCount(scopeNode);
    final bool scopeHasNote = scopeNode['has_note'] == true;
    final List<Map<String, dynamic>> visibleChapters = _displayChapters
        .where((c) => _nodeMatchesQueryAndFilter(c, _searchQuery.trim()))
        .toList();

    return SpotlightTourHost(
      tourKey: 'syllabus_study',
      keyNames: [
        'bookSearch',
        'filterPills',
        if (_offlineEnabled) 'offlineBtn',
        'mockBtn',
      ],
      stepsBuilder: (_) => [
        const SpotlightStep(
          keyName: 'bookSearch',
          title: '1. Search Chapters & Lessons',
          description:
              'Type any topic inside this course book to jump directly to its chapter, notes & questions.',
          tapHint: 'Search Book!',
          borderRadius: 16,
        ),
        const SpotlightStep(
          keyName: 'filterPills',
          title: '2. Filter & Build Mini Test',
          description:
              'Filter by All / Unread / Notes / Saved, or tap Mini Test to combine 1–5 topics into a custom quiz.',
          tapHint: 'Filter / Mini Test',
          borderRadius: 14,
        ),
        if (_offlineEnabled)
          const SpotlightStep(
            keyName: 'offlineBtn',
            title: '3. Download Whole Book Offline',
            description:
                'Tap this download icon to save lessons & MCQs on your phone for offline reading without internet.',
            tapHint: 'Save Offline!',
            borderRadius: 20,
          ),
        const SpotlightStep(
          keyName: 'mockBtn',
          title: '4. Launch Instant Course Mock Test',
          description:
              'Tap Mock anytime to practice a full exam scoped strictly to this syllabus hierarchy.',
          tapHint: 'Start Mock!',
          borderRadius: 12,
        ),
      ],
      builder: (context, tourKeys, _) => PopScope(
      canPop: !_canStepBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _canStepBack) {
          _handleBackNavigation();
        }
      },
      child: Scaffold(
        backgroundColor: _paperBg,
        body: SafeArea(
          child: Column(
            children: [
              _buildTopBar(scopeTitle, bookTitle, scopeNode, scopeQCount, tourKeys),
              Expanded(
                child: _isLoading
                    ? const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircularProgressIndicator(color: _green1),
                            SizedBox(height: 14),
                            Text(
                              'Preparing your course book...',
                              style: TextStyle(color: _inkMid, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      )
                    : _errorMessage.isNotEmpty
                        ? _buildErrorState()
                        : RefreshIndicator(
                            color: _green1,
                            onRefresh: () => _fetchSyllabusBook(forceRefresh: true),
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                              children: [
                                _buildHeroBookCard(
                                  scopeTitle,
                                  bookTitle,
                                  scopeNode,
                                  scopeQCount,
                                  scopeHasNote,
                                ),
                                if (_lastOpened != null || _nextUnreadTopicId != null) ...[
                                  const SizedBox(height: 12),
                                  _buildSmartResumeStrip(),
                                ],
                                if (_navigationStack.isNotEmpty || _rawChapters.isNotEmpty) ...[
                                  const SizedBox(height: 14),
                                  _buildUnitPathBanner(),
                                ],
                                const SizedBox(height: 12),
                                KeyedSubtree(
                                  key: tourKeys['bookSearch'],
                                  child: _buildBookSearchBar(),
                                ),
                                const SizedBox(height: 10),
                                KeyedSubtree(
                                  key: tourKeys['filterPills'],
                                  child: _buildFilterPills(),
                                ),
                                const SizedBox(height: 12),
                                const PageGuideBanner(
                                  guide: PageGuides.syllabusStudy,
                                  margin: EdgeInsets.only(bottom: 12),
                                ),
                                _buildChaptersHeader(visibleChapters),
                                const SizedBox(height: 10),
                                if (visibleChapters.isEmpty)
                                  _buildEmptyChaptersState()
                                else
                                  ...List.generate(visibleChapters.length, (i) {
                                    final item = visibleChapters[i];
                                    if (_shouldRenderAsFolderCard(item, visibleChapters)) {
                                      return _buildSectionFolderCard(item, i + 1);
                                    }
                                    final bool isLast = i == visibleChapters.length - 1 ||
                                        _shouldRenderAsFolderCard(
                                          visibleChapters[i + 1],
                                          visibleChapters,
                                        );
                                    return _buildLearningPathCard(
                                      item,
                                      i + 1,
                                      isLast: isLast,
                                    );
                                  }),
                              ],
                            ),
                          ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildTopBar(
    String scopeTitle,
    String bookTitle,
    Map<String, dynamic> scopeNode,
    int scopeQCount,
    Map<String, GlobalKey> tourKeys,
  ) {
    final int doneLeaves = _orderedStudyTopics
        .where((t) => _completedIds.contains(int.tryParse((t['id'] ?? 0).toString()) ?? 0))
        .length;
    final int totalLeaves = _orderedStudyTopics.length;
    final String subtitlePrefix =
        _navigationStack.isNotEmpty && scopeTitle != bookTitle ? '$bookTitle • ' : '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _sheetBg,
        border: Border(bottom: BorderSide(color: Colors.black.withValues(alpha: 0.06))),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: _handleBackNavigation,
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: _inkDark, size: 20),
          ),
          Container(
            padding: const EdgeInsets.all(8),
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
                  scopeTitle,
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
                      ? '$subtitlePrefix$doneLeaves of $totalLeaves lessons completed'
                      : 'Course Syllabus Book',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _inkMid,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (_offlineEnabled && _rawChapters.isNotEmpty && _rootId > 0) ...[
            IconButton(
              key: tourKeys['offlineBtn'],
              tooltip: _isOfflineSaved ? 'Saved Offline (Tap to Update)' : 'Download Offline Pack',
              onPressed: _isDownloadingOffline ? null : _downloadOfflinePack,
              icon: _isDownloadingOffline
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: _green1),
                    )
                  : Icon(
                      _isOfflineSaved
                          ? Icons.offline_pin_rounded
                          : Icons.download_for_offline_outlined,
                      color: _isOfflineSaved ? _green1 : _inkMid,
                      size: 21,
                    ),
            ),
          ],
          PageGuideHelper.helpButton(
            context,
            PageGuides.syllabusStudy,
            color: _green1,
          ),
          if (_rawChapters.isNotEmpty && scopeQCount > 0)
            TextButton.icon(
              key: tourKeys['mockBtn'],
              onPressed: () => _openTopicStudy(scopeNode, initialTab: 2),
              icon: const Icon(Icons.bolt_rounded, size: 16),
              label: const Text('Mock'),
              style: TextButton.styleFrom(
                foregroundColor: _green1,
                backgroundColor: _green1.withValues(alpha: 0.1),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeroBookCard(
    String scopeTitle,
    String bookTitle,
    Map<String, dynamic> scopeNode,
    int scopeQCount,
    bool scopeHasNote,
  ) {
    final int totalLeaves = _orderedStudyTopics.length;
    final int doneLeaves = _orderedStudyTopics
        .where((t) => _completedIds.contains(int.tryParse((t['id'] ?? 0).toString()) ?? 0))
        .length;
    final double progress = totalLeaves > 0 ? (doneLeaves / totalLeaves).clamp(0.0, 1.0) : 0.0;
    final int pct = (progress * 100).round();

    final int directCount = _displayChapters.length;
    final int drillableCount = _displayChapters
        .where((c) => _shouldRenderAsFolderCard(c, _displayChapters))
        .length;
    final String firstStatLabel = drillableCount > 0 && totalLeaves > directCount
        ? '$directCount Units • $totalLeaves Lessons'
        : '$directCount Lessons';
    final String headerTag = _navigationStack.isEmpty
        ? 'STRUCTURED STUDY BOOK'
        : '${bookTitle.toUpperCase()} • SYLLABUS UNIT';
    final String combinedCtaLabel = _navigationStack.isEmpty
        ? 'Full Course Overview & Combined Exam ($scopeQCount Qs)'
        : 'Combined $scopeTitle Notes & Exam ($scopeQCount Qs)';

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F3D24), Color(0xFF15803D), Color(0xFF16A34A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: _green1.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -18,
            bottom: -18,
            child: Icon(
              Icons.auto_stories_rounded,
              size: 130,
              color: Colors.white.withValues(alpha: 0.07),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              headerTag,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            scopeTitle,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 23,
                              fontWeight: FontWeight.w900,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 7,
                            runSpacing: 7,
                            children: [
                              _coverStatChip(
                                Icons.auto_awesome_mosaic_rounded,
                                firstStatLabel,
                              ),
                              _coverStatChip(
                                Icons.quiz_rounded,
                                '$scopeQCount Qs',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (totalLeaves > 0) ...[
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 68,
                        height: 68,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox(
                              width: 64,
                              height: 64,
                              child: CircularProgressIndicator(
                                value: progress,
                                strokeWidth: 6.5,
                                strokeCap: StrokeCap.round,
                                backgroundColor: Colors.white.withValues(alpha: 0.2),
                                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '$pct%',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                Text(
                                  '$doneLeaves/$totalLeaves',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                if (scopeQCount > 0 || scopeHasNote) ...[
                  const SizedBox(height: 14),
                  InkWell(
                    onTap: () => _openTopicStudy(scopeNode, initialTab: scopeHasNote ? 0 : 1),
                    borderRadius: BorderRadius.circular(13),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.rocket_launch_rounded, color: Colors.white, size: 17),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              combinedCtaLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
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

  Widget _buildSmartResumeStrip() {
    final Set<int> scopeTopicIds = _orderedStudyTopics
        .map((t) => int.tryParse((t['id'] ?? 0).toString()) ?? 0)
        .where((id) => id > 0)
        .toSet();
    final int lastOpenedId = _lastOpened != null
        ? (int.tryParse((_lastOpened!['id'] ?? 0).toString()) ?? 0)
        : 0;
    final bool lastInScope = lastOpenedId > 0 && scopeTopicIds.contains(lastOpenedId);

    final Map<String, dynamic>? targetNode = lastInScope
        ? _lastOpened
        : _orderedStudyTopics.firstWhereOrNull(
            (t) => (int.tryParse((t['id'] ?? 0).toString()) ?? 0) == _nextUnreadTopicId,
          );
    if (targetNode == null) return const SizedBox.shrink();

    final String kw = (targetNode['keyword'] ?? '').toString().trim();
    if (kw.isEmpty) return const SizedBox.shrink();
    final bool isResume = lastInScope;

    return InkWell(
      onTap: () => _openTopicStudy(targetNode),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: _sheetBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _green1.withValues(alpha: 0.3), width: 1.3),
          boxShadow: [
            BoxShadow(
              color: _green1.withValues(alpha: 0.08),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [_green1, _green2],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                isResume ? Icons.play_arrow_rounded : Icons.auto_stories_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isResume ? 'PICK UP WHERE YOU LEFT OFF' : 'START FIRST LESSON',
                    style: const TextStyle(
                      color: _green1,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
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
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: _green1.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isResume ? 'Resume' : 'Start',
                    style: const TextStyle(
                      color: _green1,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(Icons.arrow_forward_rounded, color: _green1, size: 14),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnitPathBanner() {
    final List<Map<String, dynamic>> crumbs = [
      if (_root.isNotEmpty) _root,
      ..._navigationStack,
    ];
    final Map<String, dynamic>? parentNode = _currentScopeParent;
    final List<Map<String, dynamic>> siblings =
        parentNode != null ? _childrenOf(parentNode) : const [];
    final int currentId = int.tryParse((_currentScopeNode['id'] ?? 0).toString()) ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (crumbs.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                for (int i = 0; i < crumbs.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.chevron_right_rounded, size: 16, color: _inkMid),
                    ),
                  InkWell(
                    onTap: i == crumbs.length - 1 ? null : () => _jumpToBreadcrumb(i),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                      decoration: BoxDecoration(
                        color: i == crumbs.length - 1
                            ? _green1.withValues(alpha: 0.12)
                            : _sheetBg,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: i == crumbs.length - 1
                              ? _green1.withValues(alpha: 0.4)
                              : Colors.brown.withValues(alpha: 0.16),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            i == 0
                                ? Icons.menu_book_rounded
                                : (i == crumbs.length - 1
                                    ? Icons.folder_open_rounded
                                    : Icons.category_rounded),
                            size: 13,
                            color: _green1,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            (crumbs[i]['keyword'] ?? '').toString(),
                            style: TextStyle(
                              color: i == crumbs.length - 1 ? _green1 : _inkDark,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (siblings.length >= 2) ...[
          if (crumbs.length > 1) const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                for (int idx = 0; idx < siblings.length; idx++) ...[
                  Builder(
                    builder: (_) {
                      final sib = siblings[idx];
                      final int sibId = int.tryParse((sib['id'] ?? 0).toString()) ?? 0;
                      final bool active = sibId == currentId;
                      final int sibChildrenCount = _childrenOf(sib).length;
                      final int sibQ = _subtreeQuestionCount(sib);
                      final String meta = sibChildrenCount > 0
                          ? '$sibChildrenCount'
                          : (sibQ > 0 ? '${sibQ}Q' : '');

                      return Padding(
                        padding: EdgeInsets.only(right: idx < siblings.length - 1 ? 8 : 0),
                        child: InkWell(
                          onTap: active ? null : () => _switchToSibling(sib),
                          borderRadius: BorderRadius.circular(14),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: active ? _green1 : _sheetBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: active
                                    ? _green1
                                    : Colors.black.withValues(alpha: 0.1),
                              ),
                              boxShadow: active
                                  ? [
                                      BoxShadow(
                                        color: _green1.withValues(alpha: 0.2),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  sibChildrenCount > 0
                                      ? Icons.folder_copy_rounded
                                      : Icons.article_outlined,
                                  size: 13.5,
                                  color: active ? Colors.white : _green1,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  (sib['keyword'] ?? '').toString(),
                                  style: TextStyle(
                                    color: active ? Colors.white : _inkDark,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (meta.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? Colors.white.withValues(alpha: 0.22)
                                          : _green1.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      meta,
                                      style: TextStyle(
                                        color: active ? Colors.white : _green1,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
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
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookSearchBar() {
    final String scopeName = (_currentScopeNode['keyword'] ?? '').toString().trim();
    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      decoration: BoxDecoration(
        color: _sheetBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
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
          hintText: scopeName.isNotEmpty
              ? 'Search in $scopeName...'
              : 'Search chapters or lessons...',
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
    final Set<int> scopeLeafIds = _orderedStudyTopics
        .map((t) => int.tryParse((t['id'] ?? 0).toString()) ?? 0)
        .where((id) => id > 0)
        .toSet();
    final int bmCount = scopeLeafIds.isNotEmpty
        ? _bookmarkedIds.where(scopeLeafIds.contains).length
        : _bookmarkedIds.length;
    final int unreadCount = _orderedStudyTopics
        .where((t) => !_completedIds.contains(int.tryParse((t['id'] ?? 0).toString()) ?? 0))
        .length;

    final List<(int, String, IconData)> pills = [
      (0, 'All', Icons.library_books_rounded),
      (1, 'Notes Ready', Icons.menu_book_rounded),
      (2, 'Unread ($unreadCount)', Icons.bolt_rounded),
      (3, bmCount > 0 ? 'Starred ($bmCount)' : 'Starred', Icons.star_rounded),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: List.generate(pills.length, (idx) {
          final (id, label, icon) = pills[idx];
          final bool active = _selectedFilter == id;
          return Padding(
            padding: EdgeInsets.only(right: idx < pills.length - 1 ? 8 : 0),
            child: GestureDetector(
              onTap: () => setState(() => _selectedFilter = id),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: active ? _green1 : _sheetBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: active ? _green1 : Colors.black.withValues(alpha: 0.1),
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
            ),
          );
        }),
      ),
    );
  }

  Widget _buildChaptersHeader(List<Map<String, dynamic>> visibleChapters) {
    final int count = visibleChapters.length;
    final int drillableCount = visibleChapters
        .where((c) => _shouldRenderAsFolderCard(c, visibleChapters))
        .length;
    final String heading = drillableCount == count && count > 0
        ? 'SECTIONS & UNITS'
        : (drillableCount > 0 ? 'UNITS & LESSONS' : 'CHAPTERS & LESSONS');
    final String countLabel = drillableCount == count && count > 0
        ? '$count ${count == 1 ? 'section' : 'sections'}'
        : '$count ${count == 1 ? 'chapter' : 'chapters'}';

    return Row(
      children: [
        Icon(
          drillableCount > 0 ? Icons.account_tree_rounded : Icons.route_rounded,
          color: _green1,
          size: 19,
        ),
        const SizedBox(width: 8),
        Text(
          heading,
          style: const TextStyle(
            color: _inkDark,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(height: 1, color: Colors.black.withValues(alpha: 0.08)),
        ),
        const SizedBox(width: 8),
        if (_hasAnyExpandable) ...[
          InkWell(
            onTap: _openMiniTestBuilderSheet,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF2FF),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                '📝 Mini Test',
                style: TextStyle(
                  color: Color(0xFF4F46E5),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            onTap: _toggleExpandAll,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text(
                _allExpanded ? 'Collapse' : 'Expand All',
                style: const TextStyle(
                  color: _green1,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ] else ...[
          InkWell(
            onTap: _openMiniTestBuilderSheet,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF2FF),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                '📝 Mini Test',
                style: TextStyle(
                  color: Color(0xFF4F46E5),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            countLabel,
            style: const TextStyle(
              color: _inkMid,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSectionFolderCard(Map<String, dynamic> section, int indexNumber) {
    final String title = (section['keyword'] ?? '').toString();
    final List<Map<String, dynamic>> rawDirectChildren = _childrenOf(section);
    final List<Map<String, dynamic>> matchingChildren = rawDirectChildren
        .where((c) => _nodeMatchesQueryAndFilter(c, _searchQuery.trim()))
        .toList();
    final List<Map<String, dynamic>> previewChildren =
        matchingChildren.isNotEmpty ? matchingChildren : rawDirectChildren;

    final List<Map<String, dynamic>> allLeaves = _leafNodesOf(section);
    final int totalLeaves = allLeaves.length;
    final int doneLeaves = allLeaves
        .where((t) => _completedIds.contains(int.tryParse((t['id'] ?? 0).toString()) ?? 0))
        .length;
    final double progress = totalLeaves > 0 ? (doneLeaves / totalLeaves).clamp(0.0, 1.0) : 0.0;
    final bool isDone = totalLeaves > 0 && doneLeaves == totalLeaves;

    final int subtreeQ = _subtreeQuestionCount(section);
    final bool childrenAreFolders = rawDirectChildren.any(_isDrillableSection);
    final String childUnitLabel = childrenAreFolders
        ? '${rawDirectChildren.length} ${rawDirectChildren.length == 1 ? 'Section' : 'Sections'}'
        : '${rawDirectChildren.length} ${rawDirectChildren.length == 1 ? 'Lesson' : 'Lessons'}';
    final String secNoStr = indexNumber.toString().padLeft(2, '0');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _sheetBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDone
              ? _green1.withValues(alpha: 0.45)
              : _green1.withValues(alpha: 0.18),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.045),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _enterSection(section),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isDone
                            ? const [_green1, _green2]
                            : [
                                _green1.withValues(alpha: 0.14),
                                _green2.withValues(alpha: 0.18),
                              ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _green1.withValues(alpha: isDone ? 0.0 : 0.25),
                      ),
                    ),
                    child: isDone
                        ? const Icon(Icons.check_rounded, color: Colors.white, size: 20)
                        : Text(
                            secNoStr,
                            style: const TextStyle(
                              color: _green1,
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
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
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          totalLeaves > 0
                              ? '$doneLeaves/$totalLeaves lessons completed'
                              : childUnitLabel,
                          style: const TextStyle(
                            color: _inkMid,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: _green1.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.arrow_forward_rounded,
                      color: _green1,
                      size: 18,
                    ),
                  ),
                ],
              ),
              if (previewChildren.isNotEmpty) ...[
                const SizedBox(height: 11),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final child in previewChildren.take(3))
                      Container(
                        constraints: const BoxConstraints(maxWidth: 220),
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: _paperBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.brown.withValues(alpha: 0.12)),
                        ),
                        child: Text(
                          (child['keyword'] ?? '').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _inkDark,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (previewChildren.length > 3)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: _green1.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '+${previewChildren.length - 3} more',
                          style: const TextStyle(
                            color: _green1,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (totalLeaves > 0) ...[
                const SizedBox(height: 11),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 5,
                    backgroundColor: Colors.grey.shade200,
                    valueColor: const AlwaysStoppedAnimation<Color>(_green1),
                  ),
                ),
              ],
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _miniBadge(
                          childrenAreFolders
                              ? Icons.account_tree_outlined
                              : Icons.layers_outlined,
                          childUnitLabel,
                          const Color(0xFF7C3AED),
                        ),
                        if (subtreeQ > 0)
                          _miniBadge(
                            Icons.quiz_outlined,
                            '$subtreeQ Qs',
                            _green1,
                          ),
                      ],
                    ),
                  ),
                  if (subtreeQ > 0)
                    InkWell(
                      onTap: () => _openTopicStudy(section, initialTab: 2),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _green1.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.bolt_rounded, size: 13, color: _green1),
                            SizedBox(width: 3),
                            Text(
                              'Quiz',
                              style: TextStyle(
                                color: _green1,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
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
        ),
      ),
    );
  }

  Widget _buildLearningPathCard(
    Map<String, dynamic> chapter,
    int chapterNumber, {
    required bool isLast,
  }) {
    final int chapterId = int.tryParse((chapter['id'] ?? 0).toString()) ?? 0;
    final String title = (chapter['keyword'] ?? '').toString();
    final String preview = (chapter['preview'] ?? '').toString().trim();
    final int directQ = int.tryParse((chapter['question_count'] ?? 0).toString()) ?? 0;
    final int subtreeQ = int.tryParse((chapter['subtree_question_count'] ?? directQ).toString()) ?? directQ;
    final bool hasNote = chapter['has_note'] == true;
    final bool isDone = _completedIds.contains(chapterId);
    final bool isUpNext = !isDone && _nextUnreadTopicId == chapterId;
    final bool isStarred = _bookmarkedIds.contains(chapterId);

    final List<Map<String, dynamic>> rawChildren = _childrenOf(chapter)
        .where((c) => _nodeMatchesQueryAndFilter(c, _searchQuery.trim()))
        .toList();
    final bool hasChildren = rawChildren.isNotEmpty;
    final bool isExpanded = hasChildren &&
        (_searchQuery.trim().isNotEmpty ||
            _selectedFilter != 0 ||
            _expandedChapterIds.contains(chapterId));

    final String chapNoStr = chapterNumber.toString().padLeft(2, '0');

    return Stack(
      children: [
        if (!isLast)
          Positioned(
            left: 16,
            top: 48,
            bottom: 4,
            child: Container(
              width: 2,
              color: isDone
                  ? _green1.withValues(alpha: 0.35)
                  : Colors.grey.shade300,
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Learning-path circle badge (avoids IntrinsicHeight overflow on wrapped text)
            SizedBox(
              width: 34,
              child: Center(
                child: Container(
                  width: 30,
                  height: 30,
                  margin: const EdgeInsets.only(top: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isDone
                        ? _green1
                        : (isUpNext ? _green1.withValues(alpha: 0.14) : _sheetBg),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isDone || isUpNext ? _green1 : Colors.grey.shade300,
                      width: isUpNext ? 2 : 1.4,
                    ),
                  ),
                  child: isDone
                      ? const Icon(Icons.check_rounded, color: Colors.white, size: 16)
                      : Text(
                          chapNoStr,
                          style: TextStyle(
                            color: isUpNext ? _green1 : _inkMid,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            // Lesson / Chapter Card
          Expanded(
            child: Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: _sheetBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isUpNext
                      ? _green1.withValues(alpha: 0.5)
                      : (isDone
                          ? _green1.withValues(alpha: 0.25)
                          : Colors.black.withValues(alpha: 0.07)),
                  width: isUpNext ? 1.4 : 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _openTopicStudy(chapter),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 10, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (isUpNext)
                                      Container(
                                        margin: const EdgeInsets.only(bottom: 5),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _green1.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'UP NEXT',
                                          style: TextStyle(
                                            color: _green1,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.6,
                                          ),
                                        ),
                                      ),
                                    Text(
                                      title,
                                      style: const TextStyle(
                                        color: _inkDark,
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                        height: 1.3,
                                      ),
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
                                    color: isStarred
                                        ? const Color(0xFFF59E0B)
                                        : Colors.grey.shade400,
                                    size: 21,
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
                                ),
                            ],
                          ),
                          if (preview.isNotEmpty) ...[
                            const SizedBox(height: 5),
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
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    if (hasChildren)
                                      _miniBadge(
                                        Icons.layers_outlined,
                                        '${rawChildren.length} Sub-lessons',
                                        const Color(0xFF7C3AED),
                                      ),
                                    if (hasNote)
                                      _miniBadge(
                                        Icons.menu_book_rounded,
                                        'Notes',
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
                              ),
                              if (!hasChildren && subtreeQ > 0)
                                InkWell(
                                  onTap: () => _openTopicStudy(chapter, initialTab: 2),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _green1.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.bolt_rounded, size: 13, color: _green1),
                                        SizedBox(width: 3),
                                        Text(
                                          'Quiz',
                                          style: TextStyle(
                                            color: _green1,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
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
                    ),
                  ),
                  if (hasChildren && isExpanded) ...[
                    Divider(
                      height: 1,
                      indent: 14,
                      endIndent: 14,
                      color: Colors.grey.shade200,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 10, 12),
                      child: Column(
                        children: List.generate(rawChildren.length, (subIdx) {
                          return _buildSubLessonTile(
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
          ),
        ],
      ),
      ],
    );
  }

  Widget _buildSubLessonTile(Map<String, dynamic> node, String sectionNum) {
    final int nodeId = int.tryParse((node['id'] ?? 0).toString()) ?? 0;
    final String title = (node['keyword'] ?? '').toString();
    final int qCount =
        int.tryParse((node['subtree_question_count'] ?? node['question_count'] ?? 0).toString()) ?? 0;
    final bool hasNote = node['has_note'] == true;
    final bool isDone = _completedIds.contains(nodeId);
    final bool isStarred = _bookmarkedIds.contains(nodeId);

    final List<Map<String, dynamic>> nested = _childrenOf(node)
        .where((c) => _nodeMatchesQueryAndFilter(c, _searchQuery.trim()))
        .toList();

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
              color: isDone ? _green1.withValues(alpha: 0.05) : const Color(0xFFF8FAF8),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                if (isDone)
                  const Icon(Icons.check_circle_rounded, color: _green1, size: 17)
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
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: _inkDark,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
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
                const Icon(Icons.chevron_right_rounded, size: 17, color: _inkMid),
              ],
            ),
          ),
        ),
        if (nested.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Column(
              children: List.generate(nested.length, (i) {
                return _buildSubLessonTile(nested[i], '$sectionNum.${i + 1}');
              }),
            ),
          ),
      ],
    );
  }

  Widget _miniBadge(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.2)),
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
      msg = 'No starred lessons yet. Tap ★ on any lesson to save it here.';
    } else if (_selectedFilter == 2) {
      msg = 'Awesome! Every lesson in this book is completed.';
    } else if (_selectedFilter == 1) {
      msg = 'No chapters with notes found in this filter.';
    }

    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: _sheetBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          Icon(Icons.menu_book_outlined, size: 48, color: Colors.grey.shade400),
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
            Icon(Icons.library_books_outlined, size: 54, color: Colors.grey.shade400),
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

/// Interactive Quick Recall Flashcards for `point_by_point` items inside Note tab.
class _RecallFlashcardsStrip extends StatefulWidget {
  final List<dynamic> items;
  final Color accent;

  const _RecallFlashcardsStrip({required this.items, required this.accent});

  @override
  State<_RecallFlashcardsStrip> createState() => _RecallFlashcardsStripState();
}

class _RecallFlashcardsStripState extends State<_RecallFlashcardsStrip> {
  final Set<int> _revealed = <int>{};
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final valid = widget.items
        .whereType<Map>()
        .where((m) =>
            (m['keyword'] ?? '').toString().trim().isNotEmpty &&
            (m['point'] ?? '').toString().trim().isNotEmpty)
        .toList();
    if (valid.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _collapsed = !_collapsed),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.style_rounded, color: Color(0xFFB45309), size: 16),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Quick Recall Flashcards (${valid.length})',
                    style: const TextStyle(
                      color: Color(0xFF451A03),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Text(
                  'Tap to flip',
                  style: TextStyle(
                    color: Color(0xFFB45309),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  _collapsed ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_up_rounded,
                  color: const Color(0xFFB45309),
                ),
              ],
            ),
          ),
          if (!_collapsed) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 124,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: valid.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, idx) {
                  final item = valid[idx];
                  final String front = (item['keyword'] ?? '').toString().trim();
                  final String back = (item['point'] ?? '').toString().trim();
                  final bool isFlipped = _revealed.contains(idx);

                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        if (isFlipped) {
                          _revealed.remove(idx);
                        } else {
                          _revealed.add(idx);
                        }
                      });
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      width: 225,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isFlipped
                              ? [const Color(0xFFECFDF5), const Color(0xFFD1FAE5)]
                              : [const Color(0xFFFFFBEB), const Color(0xFFFEF3C7)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isFlipped
                              ? widget.accent.withValues(alpha: 0.45)
                              : const Color(0xFFF59E0B).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                isFlipped ? 'ANSWER' : 'CARD ${idx + 1}/${valid.length}',
                                style: TextStyle(
                                  color: isFlipped ? widget.accent : const Color(0xFFB45309),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                ),
                              ),
                              const Spacer(),
                              Icon(
                                isFlipped ? Icons.check_circle_rounded : Icons.touch_app_rounded,
                                size: 14,
                                color: isFlipped ? widget.accent : const Color(0xFFB45309),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Expanded(
                            child: Center(
                              child: SingleChildScrollView(
                                physics: const BouncingScrollPhysics(),
                                child: Text(
                                  isFlipped ? back : front,
                                  textAlign: TextAlign.left,
                                  style: TextStyle(
                                    color: isFlipped
                                        ? const Color(0xFF064E3B)
                                        : const Color(0xFF451A03),
                                    fontSize: isFlipped ? 12.5 : 13,
                                    fontWeight: FontWeight.w700,
                                    height: 1.35,
                                  ),
                                ),
                              ),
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
        ],
      ),
    );
  }
}

/// Topic Study Page inside Syllabus Book.
/// Features a spacious AppBar, 3-pill Study Actions strip (Read Mode, Study Mode, Quick Exam),
/// interactive Recall Flashcards, Eye-Care Paper surfaces, Chapter Jump Drawer, and Prev/Next Book Bar.
class SyllabusTopicStudyPage extends StatefulWidget {
  final int topicId;
  final int rootId;
  final String topicTitle;
  final String bookTitle;
  final List<Map<String, dynamic>> orderedTopics;
  final int initialTab;

  const SyllabusTopicStudyPage({
    super.key,
    required this.topicId,
    required this.rootId,
    required this.topicTitle,
    required this.bookTitle,
    this.orderedTopics = const [],
    this.initialTab = 0,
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
  List<Map<String, dynamic>> _descendants = [];
  List<dynamic> _questions = [];

  Set<int> _completedIds = <int>{};
  Set<int> _bookmarkedIds = <int>{};
  String _readerSurface = 'paper'; // 'paper' | 'mint' | 'sepia'
  double _textScale = 1.0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    _currentTopicId = widget.topicId;
    _keyword = widget.topicTitle;
    _initLoad();
  }

  Future<void> _initLoad() async {
    final (surface, scale) = await _SyllabusProgressStore.getReaderPrefs();
    final done = await _SyllabusProgressStore.getCompleted(widget.rootId);
    final bms = await _SyllabusProgressStore.getBookmarks(widget.rootId);
    if (mounted) {
      setState(() {
        _readerSurface = (surface == 'mint' || surface == 'sepia') ? surface : 'paper';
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

  void _applyTopicPayload(Map<String, dynamic> decoded) {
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
      _descendants = (decoded['descendants'] is List)
          ? (decoded['descendants'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : [];
      final rawQuestions = (decoded['questions'] is List)
          ? List<dynamic>.from(decoded['questions'])
          : <dynamic>[];
      final parsedForScope = SmartNoteParser.parseSyllabusStudyData(
        topicTitle: _keyword,
        description: _description,
        summary: _summary,
        summaryLines: _summaryLines,
        point: _point,
        apiPointByPoint: _pointByPoint,
      );
      _questions = SmartNoteParser.filterLeakedLeafQuestions(
        topicTitle: _keyword,
        parsedNote: parsedForScope,
        questions: rawQuestions,
        isLeaf: _children.isEmpty && _descendants.isEmpty,
      );
      _isLoading = false;
    });
  }

  Future<void> _prefetchAdjacentTopic() async {
    final int idx = _currentOrderIndex;
    if (idx < 0 || idx + 1 >= widget.orderedTopics.length) return;
    final int nextId = int.tryParse((widget.orderedTopics[idx + 1]['id'] ?? 0).toString()) ?? 0;
    if (nextId <= 0 || _SyllabusResponseMemoryCache.getTopic(widget.rootId, nextId) != null) {
      return;
    }
    try {
      final uri = Uri.parse(AppConfig.syllabusStudyTopic).replace(
        queryParameters: {
          'kid': nextId.toString(),
          if (widget.rootId > 0) 'root_kid': widget.rootId.toString(),
          if (widget.bookTitle.trim().isNotEmpty) 'root_keyword': widget.bookTitle.trim(),
        },
      );
      final res = await AppHttpClient.get(
        uri,
        ttl: const Duration(minutes: 15),
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode == 200) {
        final decoded = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
        if (decoded is Map<String, dynamic>) {
          _SyllabusResponseMemoryCache.putTopic(widget.rootId, nextId, decoded);
        }
      }
    } catch (_) {}
  }

  Future<void> _fetchMappedTopic({bool forceRefresh = false}) async {
    if (!forceRefresh) {
      final cached = _SyllabusResponseMemoryCache.getTopic(widget.rootId, _currentTopicId);
      if (cached != null) {
        if (mounted) {
          _errorMessage = '';
          _applyTopicPayload(cached);
          await _SyllabusProgressStore.setLastOpened(
            widget.rootId,
            _currentTopicId,
            _keyword,
          );
          _prefetchAdjacentTopic();
        }
        return;
      }
    }

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final uri = Uri.parse(AppConfig.syllabusStudyTopic).replace(
        queryParameters: {
          'kid': _currentTopicId.toString(),
          if (widget.rootId > 0) 'root_kid': widget.rootId.toString(),
          if (widget.bookTitle.trim().isNotEmpty) 'root_keyword': widget.bookTitle.trim(),
        },
      );
      final res = await AppHttpClient.get(
        uri,
        ttl: const Duration(minutes: 15),
        timeout: const Duration(seconds: 12),
        forceRefresh: forceRefresh,
      );

      if (res.statusCode == 200) {
        final decoded = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
        if (decoded is Map<String, dynamic>) {
          _SyllabusResponseMemoryCache.putTopic(widget.rootId, _currentTopicId, decoded);
          if (mounted) {
            _applyTopicPayload(decoded);
            await _SyllabusProgressStore.setLastOpened(
              widget.rootId,
              _currentTopicId,
              _keyword,
            );
            _prefetchAdjacentTopic();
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
      final offlineTopic = await SyllabusOfflineStore.getTopic(widget.rootId, _currentTopicId);
      if (offlineTopic != null) {
        _SyllabusResponseMemoryCache.putTopic(widget.rootId, _currentTopicId, offlineTopic);
        if (mounted) {
          _errorMessage = '';
          _applyTopicPayload(offlineTopic);
          await _SyllabusProgressStore.setLastOpened(
            widget.rootId,
            _currentTopicId,
            _keyword,
          );
        }
        return;
      }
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
    final List<Map<String, dynamic>> candidates = [
      ..._children,
      ..._descendants,
      ...widget.orderedTopics,
    ];
    final matchedChild = candidates.firstWhereOrNull(
      (c) => (c['keyword'] ?? '').toString().trim().toLowerCase() == cleanSub,
    );
    if (matchedChild != null) {
      final int cid = int.tryParse((matchedChild['id'] ?? 0).toString()) ?? 0;
      if (cid > 0 && cid != _currentTopicId) {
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
      }
    }
  }

  Future<void> _toggleDone() async {
    final updated = await _SyllabusProgressStore.toggleCompleted(widget.rootId, _currentTopicId);
    if (mounted) setState(() => _completedIds = updated);
    if (updated.contains(_currentTopicId)) {
      StudyStreakHelper.recordActivity('topic_done', points: 10, course: widget.bookTitle);
    }
  }

  Future<void> _toggleBookmark() async {
    final updated = await _SyllabusProgressStore.toggleBookmark(widget.rootId, _currentTopicId);
    if (mounted) setState(() => _bookmarkedIds = updated);
  }

  void _openQuickChapterDrawer() {
    if (widget.orderedTopics.isEmpty) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.62,
          minChildSize: 0.4,
          maxChildSize: 0.88,
          builder: (ctx, scrollCtrl) {
            return Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
                  child: Row(
                    children: [
                      const Icon(Icons.menu_book_rounded, color: AppTheme.primary, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${widget.bookTitle} (${widget.orderedTopics.length} Chapters)',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textDark,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.grey),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                    itemCount: widget.orderedTopics.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final item = widget.orderedTopics[i];
                      final int tid = int.tryParse((item['id'] ?? 0).toString()) ?? 0;
                      final bool isCurrent = tid == _currentTopicId;
                      final bool isDone = _completedIds.contains(tid);
                      final int qCnt = int.tryParse((item['question_count'] ?? 0).toString()) ?? 0;

                      return InkWell(
                        onTap: () {
                          Navigator.pop(ctx);
                          _switchToTopicInBook(item);
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: isCurrent
                                ? AppTheme.primary.withValues(alpha: 0.1)
                                : const Color(0xFFF8FAF8),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isCurrent
                                  ? AppTheme.primary.withValues(alpha: 0.4)
                                  : Colors.grey.shade200,
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 14,
                                backgroundColor: isDone
                                    ? AppTheme.primary
                                    : (isCurrent
                                        ? AppTheme.primary.withValues(alpha: 0.2)
                                        : Colors.grey.shade200),
                                child: isDone
                                    ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
                                    : Text(
                                        '${i + 1}',
                                        style: TextStyle(
                                          color: isCurrent ? AppTheme.primary : AppTheme.textDark,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  (item['keyword'] ?? '').toString(),
                                  style: TextStyle(
                                    color: AppTheme.textDark,
                                    fontSize: 13.5,
                                    fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (qCnt > 0)
                                Text(
                                  '$qCnt Qs',
                                  style: const TextStyle(
                                    color: AppTheme.primary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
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
                              _SyllabusProgressStore.saveReaderPrefs(_readerSurface, val);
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
                    'Book Paper Tone',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textMid),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      ('paper', 'Warm Paper', const Color(0xFFF9F6EE)),
                      ('mint', 'Fresh Mint', const Color(0xFFF4FBF4)),
                      ('sepia', 'Eye-Care Sepia', const Color(0xFFF3EBDC)),
                    ].map((opt) {
                      final (key, label, swatch) = opt;
                      final bool active = _readerSurface == key;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              setModalState(() {});
                              setState(() => _readerSurface = key);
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
                                style: const TextStyle(
                                  color: AppTheme.textDark,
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
    if (_readerSurface == 'sepia') return const Color(0xFFF3EBDC);
    if (_readerSurface == 'mint') return const Color(0xFFF4FBF4);
    return const Color(0xFFF9F6EE);
  }

  @override
  Widget build(BuildContext context) {
    final String topic = _keyword.isNotEmpty ? _keyword : widget.topicTitle;
    final bool isStarred = _bookmarkedIds.contains(_currentTopicId);
    final int idx = _currentOrderIndex;
    final bool showBookFooter = widget.orderedTopics.length > 1 && idx >= 0;

    return Scaffold(
      backgroundColor: _surfaceBg,
      bottomNavigationBar: showBookFooter ? _buildBottomBookBar(idx) : _buildMarkDoneOnlyBar(),
      body: Column(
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
                    : Column(
                        children: [
                          Container(
                            margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
                            ),
                            child: TabBar(
                              controller: _tabController,
                              dividerColor: Colors.transparent,
                              indicatorSize: TabBarIndicatorSize.tab,
                              indicator: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                color: AppTheme.primary,
                                boxShadow: [
                                  BoxShadow(
                                    color: AppTheme.primary.withValues(alpha: 0.2),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              labelColor: Colors.white,
                              unselectedLabelColor: AppTheme.textMid,
                              labelStyle: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                              tabs: [
                                const Tab(text: 'Note'),
                                Tab(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      _questions.isNotEmpty
                                          ? 'Questions (${_questions.length})'
                                          : 'Questions',
                                      maxLines: 1,
                                    ),
                                  ),
                                ),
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
    );
  }

  Widget _buildTopicAppBar(String topic, bool isStarred) {
    final bool isDone = _completedIds.contains(_currentTopicId);
    return SafeArea(
      bottom: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 8, 8, 8),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(
            bottom: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
          ),
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppTheme.textDark, size: 20),
              onPressed: () => Get.back(),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          widget.bookTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.primary,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (isDone) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: AppTheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Done ✓',
                            style: TextStyle(
                              color: AppTheme.primary,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    topic,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.textDark,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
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
                color: isStarred ? const Color(0xFFF59E0B) : AppTheme.textMid,
                size: 22,
              ),
              onPressed: _toggleBookmark,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Reading Comfort',
              icon: const Icon(Icons.text_fields_rounded, color: AppTheme.primary, size: 21),
              onPressed: _openReaderSettingsSheet,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Report Correction',
              icon: const Icon(Icons.flag_outlined, color: AppTheme.textMid, size: 20),
              onPressed: () => ContentReportSheet.show(
                context,
                targetType: 'note',
                targetId: _currentTopicId,
                topicName: topic,
                rootKeyword: widget.bookTitle,
              ),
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
      strictPreloaded: true,
    );
  }

  Widget _buildBottomBookBar(int idx) {
    final bool hasPrev = idx > 0;
    final bool hasNext = idx < widget.orderedTopics.length - 1;
    final bool isDone = _completedIds.contains(_currentTopicId);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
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
            InkWell(
              onTap: _openQuickChapterDrawer,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.list_alt_rounded, size: 15, color: AppTheme.textDark),
                    const SizedBox(width: 4),
                    Text(
                      '${idx + 1}/${widget.orderedTopics.length}',
                      style: const TextStyle(
                        color: AppTheme.textDark,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: InkWell(
                onTap: _toggleDone,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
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
                        size: 15,
                        color: isDone ? Colors.white : AppTheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          isDone ? 'Done' : 'Mark Done',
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
        color: Colors.white,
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
            label: Text(isDone ? 'Chapter Completed ✓' : 'Mark Chapter Completed'),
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
    final Color fg = enabled ? AppTheme.textDark : Colors.grey.shade400;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!iconTrailing) ...[
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
            if (iconTrailing) ...[
              const SizedBox(width: 4),
              Icon(icon, size: 15, color: fg),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSubTopicsStrip() {
    return Container(
      width: double.infinity,
      color: Colors.white.withValues(alpha: 0.7),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: List.generate(_children.length, (index) {
            final ch = _children[index];
            final String cName = (ch['keyword'] ?? '').toString();
            return Padding(
              padding: EdgeInsets.only(right: index < _children.length - 1 ? 8 : 0),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _openChildOrStudyMode(cName),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppTheme.primary.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.menu_book_rounded, size: 14, color: AppTheme.primary),
                      const SizedBox(width: 6),
                      Text(
                        cName,
                        style: const TextStyle(
                          color: AppTheme.textDark,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildQuickActionRow(String topicName, List<Map<String, String>> recallCards) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Expanded(
            child: _quickActionPill(
              icon: Icons.chrome_reader_mode_rounded,
              label: 'Swipe Read',
              color: const Color(0xFF0284C7),
              onTap: () => _launchReadMode(topicName),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _quickActionPill(
              icon: Icons.auto_stories_rounded,
              label: 'Study Mode',
              color: AppTheme.primary,
              onTap: () => _launchStudyMode(topicName),
            ),
          ),
          if (recallCards.isNotEmpty) ...[
            const SizedBox(width: 6),
            Expanded(
              child: _quickActionPill(
                icon: Icons.style_rounded,
                label: 'Cards (${recallCards.length})',
                color: const Color(0xFFD97706),
                onTap: () => SyllabusFlashcardDeckSheet.open(
                  context,
                  topicTitle: topicName,
                  cards: recallCards,
                ),
              ),
            ),
          ],
          if (_questions.isNotEmpty) ...[
            const SizedBox(width: 6),
            Expanded(
              child: _quickActionPill(
                icon: Icons.bolt_rounded,
                label: 'Quiz (${_questions.length})',
                color: const Color(0xFF7C3AED),
                onTap: () {
                  StudyStreakHelper.recordActivity('topic_quiz', points: 10, course: widget.bookTitle);
                  Get.toNamed('/studyExam', arguments: _questions.toList());
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _quickActionPill({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.28)),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.06),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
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
                colors: [Color(0xFF15803D), Color(0xFF22C55E)],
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
                        'Tap any chapter to read its full notes & quiz',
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
                  backgroundColor:
                      chDone ? AppTheme.primary : AppTheme.primary.withValues(alpha: 0.12),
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
                        'Notes & Revision Cards Ready',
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
              const Text(
                'No Note Available',
                style: TextStyle(color: Colors.grey, fontSize: 15, fontWeight: FontWeight.w600),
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
    final SmartParsedStudyNote parsed = SmartNoteParser.parseSyllabusStudyData(
      topicTitle: topicName,
      description: _description,
      summary: _summary,
      summaryLines: _summaryLines,
      point: _point,
      apiPointByPoint: _pointByPoint,
    );

    final List<String> linkableTopics = <String>{
      for (final c in _children)
        if ((c['keyword'] ?? '').toString().trim().isNotEmpty)
          (c['keyword'] ?? '').toString().trim(),
      for (final d in _descendants)
        if ((d['keyword'] ?? '').toString().trim().isNotEmpty)
          (d['keyword'] ?? '').toString().trim(),
      for (final t in widget.orderedTopics)
        if ((t['keyword'] ?? '').toString().trim().isNotEmpty)
          (t['keyword'] ?? '').toString().trim(),
    }.where((kw) => kw.toLowerCase() != topicName.trim().toLowerCase()).toList();

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildQuickActionRow(topicName, parsed.recallCards),
          MediaQuery(
            data: media.copyWith(textScaler: TextScaler.linear(_textScale)),
            child: _SyllabusStructuredNoteView(
              topicTitle: topicName,
              parsed: parsed,
              accent: AppTheme.primary,
              linkableTopics: linkableTopics,
              onKeywordTap: _openChildOrStudyMode,
            ),
          ),
          if (parsed.recallCards.isNotEmpty) ...[
            const SizedBox(height: 16),
            _RecallFlashcardsStrip(items: parsed.recallCards, accent: AppTheme.primary),
          ],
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
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
          child: Row(
            children: [
              const Text(
                'Question Feed',
                style: TextStyle(
                  color: AppTheme.textDark,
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

    return Center(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.primary.withValues(alpha: 0.15), width: 2),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.primary.withValues(alpha: 0.1),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(Icons.rocket_launch_rounded, size: 64, color: AppTheme.primary),
            ),
            const SizedBox(height: 28),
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
            const SizedBox(height: 36),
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
      ),
    );
  }
}

/// Clean, smart point-by-point study note renderer for [SyllabusTopicStudyPage].
/// Groups dense semicolon/colon/pipe text into numbered cards with year badges,
/// indented sub-points, collapsible sections, and zero duplicate bloat.
class _SyllabusStructuredNoteView extends StatefulWidget {
  final String topicTitle;
  final SmartParsedStudyNote parsed;
  final Color accent;
  final List<String> linkableTopics;
  final ValueChanged<String>? onKeywordTap;

  const _SyllabusStructuredNoteView({
    required this.topicTitle,
    required this.parsed,
    required this.accent,
    this.linkableTopics = const [],
    this.onKeywordTap,
  });

  @override
  State<_SyllabusStructuredNoteView> createState() =>
      _SyllabusStructuredNoteViewState();
}

class _SyllabusStructuredNoteViewState
    extends State<_SyllabusStructuredNoteView> {
  String? _selectedSectionTitle;
  final Set<String> _collapsedGroups = <String>{};

  static const Color _inkDark = Color(0xFF0F2419);
  static const Color _inkMid = Color(0xFF3E5F4D);

  static const List<Color> _palette = [
    Color(0xFF15803D),
    Color(0xFF0284C7),
    Color(0xFF6D28D9),
    Color(0xFFB45309),
    Color(0xFF0D9488),
    Color(0xFFBE123C),
  ];

  @override
  void didUpdateWidget(covariant _SyllabusStructuredNoteView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.topicTitle != widget.topicTitle) {
      _selectedSectionTitle = null;
      _collapsedGroups.clear();
    }
  }

  void _copyFormattedNotes() {
    final buf = StringBuffer();
    buf.writeln('📖 ${widget.topicTitle}');
    buf.writeln('═══════════════════════════');

    if (widget.parsed.overviewPoints.isNotEmpty) {
      buf.writeln('\n📝 Overview:');
      for (final p in widget.parsed.overviewPoints) {
        buf.writeln('• $p');
      }
    }

    if (widget.parsed.keyHighlights.isNotEmpty) {
      buf.writeln('\n📌 Key Points:');
      for (int i = 0; i < widget.parsed.keyHighlights.length; i++) {
        buf.writeln('${i + 1}. ${widget.parsed.keyHighlights[i].rawText}');
      }
    }

    for (final sec in widget.parsed.sections) {
      buf.writeln('\n# ${sec.title}');
      for (int i = 0; i < sec.groups.length; i++) {
        final g = sec.groups[i];
        if (g.isGroup) {
          final b = g.badge.isNotEmpty ? ' (${g.badge})' : '';
          buf.writeln('${i + 1}. ${g.title}$b:');
          for (final it in g.items) {
            if (it.hasStructuredParts) {
              buf.writeln('   • ${it.label} — ${it.detail}');
            } else {
              buf.writeln('   • ${it.rawText}');
            }
          }
        } else if (g.singleItem != null) {
          final it = g.singleItem!;
          buf.writeln('${i + 1}. ${it.rawText}');
        }
      }
    }

    Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    Get.snackbar(
      'Copied',
      'Point-by-point study notes copied!',
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 2),
      backgroundColor: _inkDark,
      colorText: Colors.white,
    );
  }

  @override
  Widget build(BuildContext context) {
    final sections = widget.parsed.sections;
    final filteredSections = (_selectedSectionTitle == null ||
            !sections.any((s) => s.title == _selectedSectionTitle))
        ? sections
        : sections.where((s) => s.title == _selectedSectionTitle).toList();

    final int totalPoints = sections.fold<int>(0, (sum, s) => sum + s.totalPointsCount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Overview (from Description, deduplicated)
        if (widget.parsed.overviewPoints.isNotEmpty) ...[
          _buildOverviewCard(widget.parsed.overviewPoints),
          const SizedBox(height: 12),
        ],

        // 2. Key Highlights (only if unique and not already repeated in summary)
        if (widget.parsed.keyHighlights.isNotEmpty) ...[
          _buildKeyHighlightsCard(widget.parsed.keyHighlights),
          const SizedBox(height: 12),
        ],

        _buildCrossLinksStrip(),

        if (sections.isNotEmpty) ...[
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: widget.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.format_list_numbered_rounded, size: 16, color: widget.accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Point-by-Point Study Notes',
                      style: TextStyle(
                        color: _inkDark,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '$totalPoints structured ${totalPoints == 1 ? 'point' : 'points'} for easy revision',
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: _copyFormattedNotes,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.copy_rounded, size: 13.5, color: widget.accent),
                      const SizedBox(width: 4),
                      Text(
                        'Copy',
                        style: TextStyle(
                          color: widget.accent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (sections.length > 1) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  _buildSectionChip(null, 'All (${sections.length})'),
                  for (final sec in sections)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: _buildSectionChip(sec.title, sec.title),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          for (int sIdx = 0; sIdx < filteredSections.length; sIdx++) ...[
            if (sIdx > 0) const SizedBox(height: 14),
            _buildSectionBlock(
              filteredSections[sIdx],
              showSectionBanner: filteredSections.length > 1 ||
                  SmartNoteParser.normalizeForDedup(filteredSections[sIdx].title) !=
                      SmartNoteParser.normalizeForDedup(widget.topicTitle),
              colorOffset: sIdx,
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildSectionChip(String? value, String label) {
    final bool selected = _selectedSectionTitle == value;
    return ChoiceChip(
      selected: selected,
      onSelected: (_) => setState(() => _selectedSectionTitle = value),
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : _inkMid,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      selectedColor: widget.accent,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? widget.accent : Colors.grey.shade300),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }

  Widget _buildOverviewCard(List<String> points) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0284C7).withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.auto_stories_rounded, size: 15, color: Color(0xFF0284C7)),
              SizedBox(width: 6),
              Text(
                'QUICK OVERVIEW • സംഗ്രഹം',
                style: TextStyle(
                  color: Color(0xFF0284C7),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < points.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.only(top: 7, right: 8),
                  decoration: const BoxDecoration(
                    color: Color(0xFF0284C7),
                    shape: BoxShape.circle,
                  ),
                ),
                Expanded(
                  child: MathText(
                    text: points[i],
                    style: const TextStyle(
                      color: _inkDark,
                      fontSize: 13.8,
                      fontWeight: FontWeight.w500,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildKeyHighlightsCard(List<SmartPointItem> items) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFFBEB), Color(0xFFFEF3C7)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.push_pin_rounded, size: 15, color: Color(0xFFB45309)),
              const SizedBox(width: 6),
              Text(
                items.length > 1
                    ? 'KEY HIGHLIGHTS • പ്രധാന പോയിന്റുകൾ'
                    : 'KEY POINT • പ്രധാന പോയിന്റ്',
                style: const TextStyle(
                  color: Color(0xFFB45309),
                  fontSize: 10.8,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 20,
                  height: 20,
                  margin: const EdgeInsets.only(top: 1, right: 8),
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
                  child: _buildItemBodyText(items[i], const Color(0xFFB45309)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionBlock(
    SmartNoteSection section, {
    required bool showSectionBanner,
    required int colorOffset,
  }) {
    final Color secColor = _palette[colorOffset % _palette.length];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showSectionBanner) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: secColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: secColor.withValues(alpha: 0.22)),
            ),
            child: Row(
              children: [
                Icon(Icons.label_important_rounded, size: 16, color: secColor),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    section.title,
                    style: TextStyle(
                      color: secColor,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${section.totalPointsCount}',
                    style: TextStyle(
                      color: secColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        for (int i = 0; i < section.groups.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          if (section.groups[i].isGroup)
            _buildGroupCard(
              section.groups[i],
              number: i + 1,
              accent: _palette[(colorOffset + i) % _palette.length],
              groupKey: '${section.title}#$i',
            )
          else if (section.groups[i].singleItem != null)
            _buildSinglePointCard(
              section.groups[i].singleItem!,
              number: i + 1,
              accent: _palette[(colorOffset + i) % _palette.length],
            ),
        ],
      ],
    );
  }

  Widget _buildGroupCard(
    SmartPointGroup group, {
    required int number,
    required Color accent,
    required String groupKey,
  }) {
    final bool isCollapsed = _collapsedGroups.contains(groupKey);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.24), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () {
              setState(() {
                if (isCollapsed) {
                  _collapsedGroups.remove(groupKey);
                } else {
                  _collapsedGroups.add(groupKey);
                }
              });
            },
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(15),
              bottom: Radius.circular(isCollapsed ? 15 : 0),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    accent.withValues(alpha: 0.12),
                    accent.withValues(alpha: 0.03),
                  ],
                ),
                borderRadius: BorderRadius.vertical(
                  top: const Radius.circular(15),
                  bottom: Radius.circular(isCollapsed ? 15 : 0),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '$number',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 7,
                      runSpacing: 4,
                      children: [
                        Text(
                          group.title,
                          style: const TextStyle(
                            color: _inkDark,
                            fontSize: 14.2,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (group.badge.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              group.badge,
                              style: TextStyle(
                                color: accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${group.items.length}',
                    style: TextStyle(
                      color: accent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    isCollapsed
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_up_rounded,
                    size: 19,
                    color: accent,
                  ),
                ],
              ),
            ),
          ),
          if (!isCollapsed)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                children: [
                  for (int idx = 0; idx < group.items.length; idx++) ...[
                    if (idx > 0) const SizedBox(height: 7),
                    _buildSubPointRow(group.items[idx], accent),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSubPointRow(SmartPointItem item, Color accent) {
    final bool canTap = widget.onKeywordTap != null &&
        item.label.trim().isNotEmpty &&
        item.label.trim().length <= 40;

    return InkWell(
      onTap: canTap ? () => widget.onKeywordTap!(item.label.trim()) : null,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: const Color(0xFFF7FAF8),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: accent.withValues(alpha: 0.12)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(top: 6, right: 9),
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
              ),
            ),
            Expanded(child: _buildItemBodyText(item, accent)),
          ],
        ),
      ),
    );
  }

  Widget _buildSinglePointCard(
    SmartPointItem item, {
    required int number,
    required Color accent,
  }) {
    final bool canTap = widget.onKeywordTap != null &&
        item.label.trim().isNotEmpty &&
        item.label.trim().length <= 40;

    return InkWell(
      onTap: canTap ? () => widget.onKeywordTap!(item.label.trim()) : null,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.2)),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 24,
              height: 24,
              margin: const EdgeInsets.only(top: 1, right: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                '$number',
                style: TextStyle(
                  color: accent,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Expanded(child: _buildItemBodyText(item, accent)),
          ],
        ),
      ),
    );
  }

  Widget _buildItemBodyText(SmartPointItem item, Color accent) {
    if (item.hasStructuredParts) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              if (item.badge.isNotEmpty) _badgePill(item.badge, accent),
              Text(
                item.label,
                style: TextStyle(
                  color: accent,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          MathText(
            text: item.detail,
            style: const TextStyle(
              color: _inkDark,
              fontSize: 13.6,
              fontWeight: FontWeight.w500,
              height: 1.48,
            ),
          ),
        ],
      );
    }

    if (item.badge.isNotEmpty && (item.detail.isNotEmpty || item.label.isNotEmpty)) {
      final body = item.label.isNotEmpty ? item.label : item.detail;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1, right: 8),
            child: _badgePill(item.badge, accent),
          ),
          Expanded(
            child: MathText(
              text: body,
              style: const TextStyle(
                color: _inkDark,
                fontSize: 13.6,
                fontWeight: FontWeight.w600,
                height: 1.45,
              ),
            ),
          ),
        ],
      );
    }

    return MathText(
      text: item.rawText,
      style: const TextStyle(
        color: _inkDark,
        fontSize: 13.6,
        fontWeight: FontWeight.w500,
        height: 1.48,
      ),
    );
  }

  Widget _badgePill(String text, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: accent,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildCrossLinksStrip() {
    final StringBuffer allBuf = StringBuffer();
    for (final p in widget.parsed.overviewPoints) {
      allBuf.write(' ');
      allBuf.write(p);
    }
    for (final h in widget.parsed.keyHighlights) {
      allBuf.write(' ');
      allBuf.write(h.rawText);
    }
    for (final s in widget.parsed.sections) {
      for (final g in s.groups) {
        if (g.singleItem != null) {
          allBuf.write(' ');
          allBuf.write(g.singleItem!.rawText);
        }
        for (final it in g.items) {
          allBuf.write(' ');
          allBuf.write(it.rawText);
        }
      }
    }
    final String combined = allBuf.toString();
    final String lower = combined.toLowerCase();

    final List<String> matchedTopics = [];
    for (final kw in widget.linkableTopics) {
      final clean = kw.trim();
      if (clean.length >= 3 && lower.contains(clean.toLowerCase())) {
        matchedTopics.add(clean);
        if (matchedTopics.length >= 8) break;
      }
    }

    final List<String> matchedYears = RegExp(r'\b(1[7-9]\d{2}|20[0-2]\d)\b')
        .allMatches(combined)
        .map((m) => m.group(1)!)
        .toSet()
        .take(6)
        .toList()
      ..sort();

    if (matchedTopics.isEmpty && matchedYears.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.teal.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.link_rounded, size: 15, color: Color(0xFF0D9488)),
              SizedBox(width: 6),
              Text(
                'RELATED TOPICS & TIMELINE YEARS',
                style: TextStyle(
                  color: Color(0xFF0D9488),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final kw in matchedTopics)
                ActionChip(
                  avatar: const Icon(Icons.menu_book_rounded, size: 14, color: Color(0xFF0D9488)),
                  label: Text(
                    kw,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: _inkDark,
                    ),
                  ),
                  backgroundColor: const Color(0xFFF0FDFA),
                  side: BorderSide(color: Colors.teal.withValues(alpha: 0.3)),
                  onPressed: widget.onKeywordTap != null ? () => widget.onKeywordTap!(kw) : null,
                ),
              for (final yr in matchedYears)
                ActionChip(
                  avatar: const Icon(Icons.timeline_rounded, size: 14, color: Color(0xFF6D28D9)),
                  label: Text(
                    yr,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF4C1D95),
                    ),
                  ),
                  backgroundColor: const Color(0xFFF5F3FF),
                  side: const BorderSide(color: Color(0xFFDDD6FE)),
                  onPressed: () => Get.toNamed('/timeline', arguments: {'keyword': widget.topicTitle}),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
