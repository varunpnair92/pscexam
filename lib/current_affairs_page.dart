import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'math_formula.dart';
import 'question_model.dart';
import 'skeleton_loader.dart';
import 'test_controller.dart';

enum CurrentAffairsPeriodMode { month, week }

enum CurrentAffairsContentTab { news, quiz }

class CaWeekWindow {
  final DateTime start;
  final DateTime end;

  const CaWeekWindow({required this.start, required this.end});

  String get key =>
      '${CurrentAffairsHelpers.formatIsoDate(start)}_${CurrentAffairsHelpers.formatIsoDate(end)}';

  String get label =>
      '${CurrentAffairsHelpers.formatShortDay(start)} – ${CurrentAffairsHelpers.formatShortDay(end)} ${end.year}';
}

class CurrentAffairsHelpers {
  static const List<String> _monthShort = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static const List<String> _monthFull = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  static DateTime? parseIsoDate(String? raw) {
    final s = (raw ?? '').trim();
    if (s.length < 10) return null;
    final parts = s.substring(0, 10).split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    return DateTime(y, m, d);
  }

  static String formatIsoDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String formatShortDay(DateTime dt) {
    return '${dt.day.toString().padLeft(2, '0')} ${_monthShort[dt.month - 1]}';
  }

  static String formatDayFromIso(String iso) {
    final dt = parseIsoDate(iso);
    if (dt == null) return iso;
    return formatShortDay(dt);
  }

  static String formatMonthLabel(String monthKey) {
    final parts = monthKey.split('-');
    if (parts.length != 2) return monthKey;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (y == null || m == null || m < 1 || m > 12) return monthKey;
    return '${_monthFull[m - 1]} $y';
  }

  static String monthKeyFromIso(String iso) {
    return iso.length >= 7 ? iso.substring(0, 7) : '';
  }

  /// Build distinct YYYY-MM month keys sorted newest-first.
  static List<String> buildMonthKeys(List<String> isoDates) {
    final set = <String>{};
    for (final d in isoDates) {
      final mk = monthKeyFromIso(d);
      if (mk.isNotEmpty) set.add(mk);
    }
    final list = set.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  /// Build distinct Monday–Sunday week windows containing available dates, newest-first.
  static List<CaWeekWindow> buildWeekWindows(List<String> isoDates) {
    final seen = <String>{};
    final weeks = <CaWeekWindow>[];
    for (final iso in isoDates) {
      final dt = parseIsoDate(iso);
      if (dt == null) continue;
      final start = dt.subtract(Duration(days: dt.weekday - 1));
      final end = start.add(const Duration(days: 6));
      final w = CaWeekWindow(start: start, end: end);
      if (seen.add(w.key)) {
        weeks.add(w);
      }
    }
    weeks.sort((a, b) => b.start.compareTo(a.start));
    return weeks;
  }

  static bool dateMatchesPeriod(
    String iso, {
    required CurrentAffairsPeriodMode mode,
    required String? monthKey,
    required CaWeekWindow? week,
  }) {
    if (mode == CurrentAffairsPeriodMode.month) {
      if (monthKey == null || monthKey.isEmpty) return true;
      return monthKeyFromIso(iso) == monthKey;
    }
    if (week == null) return true;
    final dt = parseIsoDate(iso);
    if (dt == null) return false;
    return !dt.isBefore(week.start) && !dt.isAfter(week.end);
  }
}

class CurrentAffairsPage extends StatefulWidget {
  final List<Map<String, dynamic>>? initialItems;
  final List<Map<String, dynamic>>? initialDates;

  const CurrentAffairsPage({
    super.key,
    this.initialItems,
    this.initialDates,
  });

  @override
  State<CurrentAffairsPage> createState() => _CurrentAffairsPageState();
}

class _CurrentAffairsPageState extends State<CurrentAffairsPage> {
  static const Color _accentGreen = Color(0xFF1B8A4E);
  static const Color _accentSoft = Color(0xFFEAF7EF);
  static const String _bookmarksPrefsKey = 'ca_bookmarked_qids_v1';

  final ScrollController _dayScrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();

  bool _isLoading = true;
  String? _error;

  List<Map<String, dynamic>> _allItems = [];
  List<String> _allIsoDates = [];
  Map<String, int> _dateCountMap = {};

  CurrentAffairsPeriodMode _periodMode = CurrentAffairsPeriodMode.month;
  CurrentAffairsContentTab _contentTab = CurrentAffairsContentTab.news;

  List<String> _monthKeys = [];
  int _monthIndex = 0;

  List<CaWeekWindow> _weekWindows = [];
  int _weekIndex = 0;

  /// Null means "All" within the active Month or Week.
  String? _selectedDayIso;

  final Set<String> _selectedTopics = <String>{};
  final Set<int> _bookmarkedIds = <int>{};
  final Set<int> _hiddenAnswerIds = <int>{};
  bool _bookmarkedOnly = false;
  bool _showSearch = false;
  bool _shuffleQuiz = false;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadBookmarks();
    if (widget.initialItems != null) {
      _hydrateFromPayload(
        widget.initialItems!,
        widget.initialDates ?? const <Map<String, dynamic>>[],
      );
      _isLoading = false;
    } else {
      _fetchCurrentAffairs();
    }
  }

  @override
  void dispose() {
    _dayScrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadBookmarks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_bookmarksPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List<dynamic>;
        if (mounted) {
          setState(() {
            _bookmarkedIds
              ..clear()
              ..addAll(list.map((e) => int.tryParse(e.toString()) ?? -1).where((id) => id >= 0));
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _toggleBookmark(int qid) async {
    setState(() {
      if (_bookmarkedIds.contains(qid)) {
        _bookmarkedIds.remove(qid);
      } else {
        _bookmarkedIds.add(qid);
      }
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_bookmarksPrefsKey, jsonEncode(_bookmarkedIds.toList()));
    } catch (_) {}
  }

  void _hydrateFromPayload(
    List<Map<String, dynamic>> items,
    List<Map<String, dynamic>> dateSummary,
  ) {
    final counts = <String, int>{};
    for (final d in dateSummary) {
      final iso = (d['date'] ?? '').toString().trim();
      final cnt = int.tryParse((d['count'] ?? 0).toString()) ?? 0;
      if (iso.isNotEmpty && cnt > 0) {
        counts[iso] = cnt;
      }
    }
    if (counts.isEmpty) {
      for (final it in items) {
        for (final iso in _itemDates(it)) {
          counts[iso] = (counts[iso] ?? 0) + 1;
        }
      }
    }

    final isoList = counts.keys.toList()..sort((a, b) => b.compareTo(a));
    final months = CurrentAffairsHelpers.buildMonthKeys(isoList);
    final weeks = CurrentAffairsHelpers.buildWeekWindows(isoList);

    _allItems = items;
    _dateCountMap = counts;
    _allIsoDates = isoList;
    _monthKeys = months;
    _monthIndex = 0;
    _weekWindows = weeks;
    _weekIndex = 0;

    final periodDays = _daysInActivePeriod();
    _selectedDayIso = periodDays.isNotEmpty ? periodDays.first : null;
  }

  Future<void> _fetchCurrentAffairs({bool forceRefresh = false}) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final uri = Uri.parse(AppConfig.currentAffairs);
      final res = await AppHttpClient.get(
        uri,
        ttl: forceRefresh ? Duration.zero : const Duration(minutes: 10),
        forceRefresh: forceRefresh,
        timeout: const Duration(seconds: 20),
      );
      if (res.statusCode == 200) {
        final data = await AppHttpClient.decodeJsonAsync(res.bodyBytes) as Map<String, dynamic>;
        final rawItems = (data['results'] as List<dynamic>? ?? <dynamic>[])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        final rawDates = (data['dates'] as List<dynamic>? ?? <dynamic>[])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (!mounted) return;
        setState(() {
          _hydrateFromPayload(rawItems, rawDates);
          _isLoading = false;
        });
      } else {
        if (!mounted) return;
        setState(() {
          _error = 'Server returned ${res.statusCode}';
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to load Current Affairs: $e';
        _isLoading = false;
      });
    }
  }

  List<String> _itemDates(Map<String, dynamic> item) {
    final raw = item['dates'];
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
    }
    final primary = (item['primary_date'] ?? '').toString().trim();
    return primary.isNotEmpty ? [primary] : const <String>[];
  }

  List<String> _itemTopics(Map<String, dynamic> item) {
    final raw = item['topics'];
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
    }
    final mk = (item['master_keyword'] ?? '').toString().trim();
    return mk.isNotEmpty ? [mk] : const <String>[];
  }

  String _str(Map<String, dynamic> item, String key) =>
      (item[key] ?? '').toString().trim();

  String? get _activeMonthKey =>
      (_monthKeys.isNotEmpty && _monthIndex >= 0 && _monthIndex < _monthKeys.length)
          ? _monthKeys[_monthIndex]
          : null;

  CaWeekWindow? get _activeWeekWindow =>
      (_weekWindows.isNotEmpty && _weekIndex >= 0 && _weekIndex < _weekWindows.length)
          ? _weekWindows[_weekIndex]
          : null;

  List<String> _daysInActivePeriod() {
    if (_allIsoDates.isEmpty) return const [];
    return _allIsoDates
        .where(
          (iso) => CurrentAffairsHelpers.dateMatchesPeriod(
            iso,
            mode: _periodMode,
            monthKey: _activeMonthKey,
            week: _activeWeekWindow,
          ),
        )
        .toList();
  }

  bool _matchesTopicAndSearch(Map<String, dynamic> item) {
    if (_bookmarkedOnly) {
      final qid = int.tryParse((item['id'] ?? '').toString()) ?? -1;
      if (!_bookmarkedIds.contains(qid)) return false;
    }
    if (_selectedTopics.isNotEmpty) {
      final topics = _itemTopics(item);
      if (!topics.any(_selectedTopics.contains)) return false;
    }
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      final hit = _str(item, 'question').toLowerCase().contains(q) ||
          _str(item, 'answer').toLowerCase().contains(q) ||
          _str(item, 'description').toLowerCase().contains(q) ||
          _itemTopics(item).any((t) => t.toLowerCase().contains(q));
      if (!hit) return false;
    }
    return true;
  }

  /// Questions in the active Month/Week (filtered by topic/search/bookmark) before selecting a specific day.
  List<Map<String, dynamic>> get _periodFilteredItems {
    final days = _daysInActivePeriod().toSet();
    final hasPeriods = _allIsoDates.isNotEmpty;
    return _allItems.where((it) {
      if (!_matchesTopicAndSearch(it)) return false;
      if (!hasPeriods) return true;
      final itemDays = _itemDates(it);
      if (itemDays.isEmpty) {
        // Show undated CA questions under "All" of the latest period so nothing is hidden
        return (_periodMode == CurrentAffairsPeriodMode.month && _monthIndex == 0) ||
            (_periodMode == CurrentAffairsPeriodMode.week && _weekIndex == 0);
      }
      return itemDays.any(days.contains);
    }).toList();
  }

  /// Questions matching the active day pill (or entire period if `_selectedDayIso == null`).
  List<Map<String, dynamic>> get _visibleItems {
    final base = _periodFilteredItems;
    final day = _selectedDayIso;
    if (day == null || day.isEmpty) return base;
    return base.where((it) => _itemDates(it).contains(day)).toList();
  }

  int _countForDayInActiveScope(String dayIso) {
    if (_selectedTopics.isEmpty && !_bookmarkedOnly && _searchQuery.isEmpty) {
      return _dateCountMap[dayIso] ?? 0;
    }
    return _periodFilteredItems.where((it) => _itemDates(it).contains(dayIso)).length;
  }

  Map<String, int> get _availableTopicCounts {
    final counts = <String, int>{};
    for (final it in _allItems) {
      for (final t in _itemTopics(it)) {
        counts[t] = (counts[t] ?? 0) + 1;
      }
    }
    return counts;
  }

  void _selectPeriodIndex(int newIdx) {
    setState(() {
      if (_periodMode == CurrentAffairsPeriodMode.month) {
        _monthIndex = newIdx.clamp(0, _monthKeys.length - 1);
      } else {
        _weekIndex = newIdx.clamp(0, _weekWindows.length - 1);
      }
      final days = _daysInActivePeriod();
      _selectedDayIso = days.isNotEmpty ? days.first : null;
    });
    _scrollDaysToStart();
  }

  void _switchPeriodMode(CurrentAffairsPeriodMode mode) {
    if (_periodMode == mode) return;
    setState(() {
      _periodMode = mode;
      final days = _daysInActivePeriod();
      if (_selectedDayIso == null || !days.contains(_selectedDayIso)) {
        _selectedDayIso = days.isNotEmpty ? days.first : null;
      }
    });
    _scrollDaysToStart();
  }

  void _scrollDaysToStart() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_dayScrollController.hasClients) {
        _dayScrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _scrollDaysBy(double delta) {
    if (!_dayScrollController.hasClients) return;
    final target = (_dayScrollController.offset + delta).clamp(
      0.0,
      _dayScrollController.position.maxScrollExtent,
    );
    _dayScrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _openPeriodPicker() async {
    final isMonth = _periodMode == CurrentAffairsPeriodMode.month;
    final count = isMonth ? _monthKeys.length : _weekWindows.length;
    if (count == 0) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    isMonth ? 'Select Month' : 'Select Week',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: count,
                  itemBuilder: (_, idx) {
                    final selected = idx == (isMonth ? _monthIndex : _weekIndex);
                    final label = isMonth
                        ? CurrentAffairsHelpers.formatMonthLabel(_monthKeys[idx])
                        : _weekWindows[idx].label;
                    return ListTile(
                      leading: Icon(
                        Icons.calendar_month_rounded,
                        color: selected ? _accentGreen : Colors.grey.shade600,
                      ),
                      title: Text(
                        label,
                        style: TextStyle(
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? _accentGreen : Colors.black87,
                        ),
                      ),
                      trailing: selected
                          ? const Icon(Icons.check_circle, color: _accentGreen)
                          : null,
                      onTap: () {
                        Navigator.pop(ctx);
                        _selectPeriodIndex(idx);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openFilterSheet() async {
    final topicCounts = _availableTopicCounts;
    final topics = topicCounts.keys.toList()
      ..sort((a, b) => (topicCounts[b] ?? 0).compareTo(topicCounts[a] ?? 0));
    final tempTopics = Set<String>.from(_selectedTopics);
    bool tempBookmarks = _bookmarkedOnly;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Filter Current Affairs',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                        TextButton(
                          onPressed: () {
                            setModalState(() {
                              tempTopics.clear();
                              tempBookmarks = false;
                            });
                          },
                          child: const Text('Clear All'),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: _accentGreen,
                      title: Text('Bookmarked Only (${_bookmarkedIds.length})'),
                      value: tempBookmarks,
                      onChanged: (v) => setModalState(() => tempBookmarks = v),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Topics / Categories',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.black54),
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: topics.map((t) {
                            final active = tempTopics.contains(t);
                            return FilterChip(
                              label: Text('$t (${topicCounts[t] ?? 0})'),
                              selected: active,
                              selectedColor: _accentSoft,
                              checkmarkColor: _accentGreen,
                              side: BorderSide(
                                color: active ? _accentGreen : Colors.grey.shade300,
                              ),
                              onSelected: (val) {
                                setModalState(() {
                                  if (val) {
                                    tempTopics.add(t);
                                  } else {
                                    tempTopics.remove(t);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _accentGreen,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          setState(() {
                            _selectedTopics
                              ..clear()
                              ..addAll(tempTopics);
                            _bookmarkedOnly = tempBookmarks;
                          });
                          Navigator.pop(ctx);
                        },
                        child: const Text('Apply Filters', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _startQuiz(List<Map<String, dynamic>> items) {
    if (items.isEmpty) return;
    final list = List<Map<String, dynamic>>.from(items);
    if (_shuffleQuiz) list.shuffle();

    final quizQuestions = list.map((it) {
      final topics = _itemTopics(it);
      final cat = topics.isNotEmpty ? topics.first : 'Current Affairs';
      return Question.fromJson({
        ...it,
        'category': cat,
      });
    }).toList();

    final scopeLabel = _selectedDayIso != null
        ? CurrentAffairsHelpers.formatDayFromIso(_selectedDayIso!)
        : (_periodMode == CurrentAffairsPeriodMode.month
            ? (_activeMonthKey != null
                ? CurrentAffairsHelpers.formatMonthLabel(_activeMonthKey!)
                : 'All')
            : (_activeWeekWindow?.label ?? 'Week'));

    final TestController testCtrl = Get.find<TestController>();
    testCtrl.setPreloadedQuestions(
      0,
      'Current Affairs ($scopeLabel)',
      quizQuestions,
    );
    testCtrl.isLocalExam = true;
    Get.toNamed('/exam');
  }

  @override
  Widget build(BuildContext context) {
    final args = Get.arguments is Map ? Map<String, dynamic>.from(Get.arguments) : const {};
    final pageTitle = (args['title'] ?? 'ആനുകാലികം').toString().trim();
    final visible = _visibleItems;
    final periodItems = _periodFilteredItems;
    final periodDays = _daysInActivePeriod();
    final activeFilterCount = _selectedTopics.length + (_bookmarkedOnly ? 1 : 0);

    final isMonth = _periodMode == CurrentAffairsPeriodMode.month;
    final periodCount = isMonth ? _monthKeys.length : _weekWindows.length;
    final currentPeriodIdx = isMonth ? _monthIndex : _weekIndex;
    // Period list is sorted newest-first: index+1 is older (<), index-1 is newer (>)
    final bool canGoOlder = currentPeriodIdx + 1 < periodCount;
    final bool canGoNewer = currentPeriodIdx > 0;
    final String periodLabel = periodCount == 0
        ? 'All Dates'
        : (isMonth
            ? CurrentAffairsHelpers.formatMonthLabel(_monthKeys[currentPeriodIdx])
            : _weekWindows[currentPeriodIdx].label);

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0.5,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              pageTitle.isNotEmpty ? pageTitle : 'ആനുകാലികം',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const Text(
              'Current Affairs',
              style: TextStyle(fontSize: 11.5, color: Colors.black54, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Search',
            icon: Icon(_showSearch ? Icons.search_off_rounded : Icons.search_rounded),
            onPressed: () {
              setState(() {
                _showSearch = !_showSearch;
                if (!_showSearch) {
                  _searchController.clear();
                  _searchQuery = '';
                }
              });
            },
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _fetchCurrentAffairs(forceRefresh: true),
          ),
        ],
      ),
      body: Column(
        children: [
          // ── TOP CONTROLS BAR ──
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_showSearch) ...[
                  TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'Search current affairs question, answer or topic...',
                      prefixIcon: const Icon(Icons.search, size: 19),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xFFF1F5F9),
                      contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  ),
                  const SizedBox(height: 10),
                ],

                // Row 1: [Month | Week]  [< Calendar Period v >]  [Filter]
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildPeriodModeSwitch(),
                      const SizedBox(width: 8),
                      _buildPeriodNavigator(
                        label: periodLabel,
                        canGoOlder: canGoOlder,
                        canGoNewer: canGoNewer,
                        onOlder: () => _selectPeriodIndex(currentPeriodIdx + 1),
                        onNewer: () => _selectPeriodIndex(currentPeriodIdx - 1),
                        onPick: _openPeriodPicker,
                      ),
                      const SizedBox(width: 8),
                      _buildFilterButton(activeFilterCount),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // Row 2: <  [All count] [15 Dec 8] [13 Dec 9] ...  >
                SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => _scrollDaysBy(-180),
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(Icons.chevron_left_rounded, size: 22, color: Colors.black54),
                        ),
                      ),
                      Expanded(
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context).copyWith(
                            dragDevices: const {
                              PointerDeviceKind.touch,
                              PointerDeviceKind.mouse,
                              PointerDeviceKind.trackpad,
                            },
                          ),
                          child: ListView(
                            controller: _dayScrollController,
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            children: [
                              _buildDayPill(
                                label: 'All',
                                count: periodItems.length,
                                selected: _selectedDayIso == null,
                                onTap: () => setState(() => _selectedDayIso = null),
                              ),
                              ...periodDays.map((iso) {
                                final cnt = _countForDayInActiveScope(iso);
                                return _buildDayPill(
                                  label: CurrentAffairsHelpers.formatDayFromIso(iso),
                                  count: cnt,
                                  selected: _selectedDayIso == iso,
                                  onTap: () => setState(() => _selectedDayIso = iso),
                                );
                              }),
                            ],
                          ),
                        ),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => _scrollDaysBy(180),
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(Icons.chevron_right_rounded, size: 22, color: _accentGreen),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 8),

                // Row 3: [News | Quiz]  +  question count
                Row(
                  children: [
                    _buildSubTab(
                      icon: Icons.article_outlined,
                      label: 'News',
                      active: _contentTab == CurrentAffairsContentTab.news,
                      onTap: () => setState(() => _contentTab = CurrentAffairsContentTab.news),
                    ),
                    const SizedBox(width: 14),
                    _buildSubTab(
                      icon: Icons.quiz_outlined,
                      label: 'Quiz',
                      active: _contentTab == CurrentAffairsContentTab.quiz,
                      onTap: () => setState(() => _contentTab = CurrentAffairsContentTab.quiz),
                    ),
                    const Spacer(),
                    Text(
                      '${visible.length} questions',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (activeFilterCount > 0)
            Container(
              width: double.infinity,
              color: _accentSoft,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (_bookmarkedOnly)
                    Chip(
                      label: const Text('Bookmarked', style: TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      onDeleted: () => setState(() => _bookmarkedOnly = false),
                    ),
                  ..._selectedTopics.map(
                    (t) => Chip(
                      label: Text(t, style: const TextStyle(fontSize: 11.5)),
                      visualDensity: VisualDensity.compact,
                      onDeleted: () => setState(() => _selectedTopics.remove(t)),
                    ),
                  ),
                ],
              ),
            ),

          // ── MAIN CONTENT ──
          Expanded(
            child: _isLoading
                ? const SkeletonCardList()
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, textAlign: TextAlign.center),
                              const SizedBox(height: 12),
                              ElevatedButton(
                                onPressed: () => _fetchCurrentAffairs(forceRefresh: true),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : visible.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.event_note_rounded, size: 48, color: Colors.grey.shade400),
                                  const SizedBox(height: 10),
                                  const Text(
                                    'No current affairs found for this selection.',
                                    style: TextStyle(color: Colors.black54, fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : _contentTab == CurrentAffairsContentTab.news
                            ? _buildNewsList(visible)
                            : _buildQuizView(visible),
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodModeSwitch() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
      ),
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _modeChip('Month', CurrentAffairsPeriodMode.month),
          _modeChip('Week', CurrentAffairsPeriodMode.week),
        ],
      ),
    );
  }

  Widget _modeChip(String label, CurrentAffairsPeriodMode mode) {
    final active = _periodMode == mode;
    return GestureDetector(
      onTap: () => _switchPeriodMode(mode),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          boxShadow: active
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 4)]
              : const [],
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? const Color(0xFF0F172A) : Colors.black54,
          ),
        ),
      ),
    );
  }

  Widget _buildPeriodNavigator({
    required String label,
    required bool canGoOlder,
    required bool canGoNewer,
    required VoidCallback onOlder,
    required VoidCallback onNewer,
    required VoidCallback onPick,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            constraints: const BoxConstraints(minWidth: 32, minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            icon: Icon(
              Icons.chevron_left_rounded,
              size: 19,
              color: canGoOlder ? Colors.black87 : Colors.grey.shade400,
            ),
            onPressed: canGoOlder ? onOlder : null,
            tooltip: 'Previous period',
          ),
          InkWell(
            onTap: onPick,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.calendar_today_outlined, size: 14, color: Colors.black54),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 2),
                  const Icon(Icons.keyboard_arrow_down_rounded, size: 17, color: Colors.black54),
                ],
              ),
            ),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 32, minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            icon: Icon(
              Icons.chevron_right_rounded,
              size: 19,
              color: canGoNewer ? Colors.black87 : Colors.grey.shade400,
            ),
            onPressed: canGoNewer ? onNewer : null,
            tooltip: 'Next period',
          ),
        ],
      ),
    );
  }

  Widget _buildFilterButton(int activeCount) {
    final hasFilter = activeCount > 0;
    return OutlinedButton.icon(
      onPressed: _openFilterSheet,
      style: OutlinedButton.styleFrom(
        foregroundColor: hasFilter ? _accentGreen : Colors.black87,
        backgroundColor: hasFilter ? _accentSoft : Colors.white,
        side: BorderSide(color: hasFilter ? _accentGreen : Colors.grey.shade300),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: const Icon(Icons.tune_rounded, size: 16),
      label: Text(
        hasFilter ? 'Filter ($activeCount)' : 'Filter',
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildDayPill({
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? _accentSoft : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? _accentGreen : Colors.grey.shade300,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? _accentGreen : Colors.black87,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: selected ? _accentGreen : Colors.grey.shade200,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : Colors.black87,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubTab({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: active ? _accentGreen : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: active ? _accentGreen : Colors.black54),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: active ? _accentGreen : Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNewsList(List<Map<String, dynamic>> items) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, index) {
        final item = items[index];
        final qid = int.tryParse((item['id'] ?? index).toString()) ?? index;
        final isBookmarked = _bookmarkedIds.contains(qid);
        final hideAns = _hiddenAnswerIds.contains(qid);
        final topics = _itemTopics(item);
        final primaryDate = _str(item, 'primary_date');
        final question = _str(item, 'question');
        final answer = _str(item, 'answer');
        final description = _str(item, 'description');

        return Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.grey.shade200),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Topic tags + Bookmark
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (topics.isNotEmpty)
                          Text(
                            topics.first,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade700,
                            ),
                          ),
                        ...topics.skip(1).take(2).map(
                              (t) => Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: _accentSoft,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  t,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: _accentGreen,
                                  ),
                                ),
                              ),
                            ),
                        if (primaryDate.isNotEmpty)
                          Text(
                            '• ${CurrentAffairsHelpers.formatDayFromIso(primaryDate)}',
                            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    constraints: const BoxConstraints(),
                    padding: EdgeInsets.zero,
                    tooltip: isBookmarked ? 'Remove bookmark' : 'Bookmark',
                    icon: Icon(
                      isBookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                      color: isBookmarked ? _accentGreen : Colors.grey.shade500,
                      size: 21,
                    ),
                    onPressed: () => _toggleBookmark(qid),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Question text
              MathText(
                text: question,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  height: 1.45,
                  color: Color(0xFF0F172A),
                ),
              ),

              const SizedBox(height: 12),

              // Answer + Note/Reveal button row
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.check_circle_outline_rounded, size: 15, color: _accentGreen),
                            const SizedBox(width: 5),
                            Text(
                              'Answer',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        if (!hideAns)
                          Text(
                            answer.isNotEmpty ? answer : '—',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0D3320),
                            ),
                          )
                        else
                          Text(
                            'Answer hidden — tap card button to reveal',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontStyle: FontStyle.italic,
                              color: Colors.grey.shade500,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      setState(() {
                        if (hideAns) {
                          _hiddenAnswerIds.remove(qid);
                        } else {
                          _hiddenAnswerIds.add(qid);
                        }
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: hideAns ? Colors.grey.shade100 : _accentSoft,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: hideAns ? Colors.grey.shade300 : _accentGreen.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Icon(
                        hideAns ? Icons.visibility_outlined : Icons.menu_book_rounded,
                        size: 18,
                        color: hideAns ? Colors.grey.shade700 : _accentGreen,
                      ),
                    ),
                  ),
                ],
              ),

              if (!hideAns && description.isNotEmpty) ...[
                const SizedBox(height: 10),
                Divider(height: 1, color: Colors.grey.shade200),
                const SizedBox(height: 10),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: Colors.grey.shade700,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildQuizView(List<Map<String, dynamic>> items) {
    final topicCounts = <String, int>{};
    for (final it in items) {
      for (final t in _itemTopics(it)) {
        topicCounts[t] = (topicCounts[t] ?? 0) + 1;
      }
    }
    final topTopics = topicCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final scopeTitle = _selectedDayIso != null
        ? CurrentAffairsHelpers.formatDayFromIso(_selectedDayIso!)
        : (_periodMode == CurrentAffairsPeriodMode.month
            ? (_activeMonthKey != null
                ? CurrentAffairsHelpers.formatMonthLabel(_activeMonthKey!)
                : 'All Months')
            : (_activeWeekWindow?.label ?? 'Selected Week'));

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _accentSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.quiz_rounded, color: _accentGreen, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Current Affairs Quiz • $scopeTitle',
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${items.length} questions ready • Grouped by topic',
                        style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (topTopics.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: topTopics.take(8).map((e) {
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Text(
                      '${e.key}: ${e.value}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 14),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: _accentGreen,
              title: const Text('Shuffle Questions', style: TextStyle(fontWeight: FontWeight.w600)),
              value: _shuffleQuiz,
              onChanged: (v) => setState(() => _shuffleQuiz = v),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accentGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => _startQuiz(items),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(
                  'Start Quiz (${items.length} Questions)',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
