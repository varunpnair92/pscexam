import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'exam_model.dart';
import 'question_model.dart';
import 'skeleton_loader.dart';

class PyqPage extends StatefulWidget {
  const PyqPage({super.key});

  @override
  State<PyqPage> createState() => _PyqPageState();
}

class _PyqPageState extends State<PyqPage> {
  final TextEditingController _searchController = TextEditingController();
  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _allItems = [];

  final Set<String> _selectedExams = <String>{};
  final Set<String> _selectedYears = <String>{};
  final Set<String> _selectedPapers = <String>{};
  final Set<String> _selectedCategories = <String>{};
  final Set<int> _revealedIds = <int>{};
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _fetchPyqQuestions();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchPyqQuestions({bool forceRefresh = false}) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final uri = Uri.parse(AppConfig.pyqQuestions).replace(
        queryParameters: {
          'marked_only': '1',
          'limit': '1000',
        },
      );
      final res = await AppHttpClient.get(
        uri,
        ttl: forceRefresh ? Duration.zero : const Duration(minutes: 10),
        timeout: const Duration(seconds: 20),
      );
      if (res.statusCode == 200) {
        final data = await AppHttpClient.decodeJsonAsync(res.bodyBytes) as Map<String, dynamic>;
        final raw = (data['results'] as List<dynamic>? ?? <dynamic>[]);
        if (!mounted) return;
        setState(() {
          _allItems = raw.whereType<Map<String, dynamic>>().toList();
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
        _error = 'Failed to load PYQ questions: $e';
        _isLoading = false;
      });
    }
  }

  String _str(Map<String, dynamic> item, String key) =>
      (item[key] ?? '').toString().trim();

  bool _matchesQuery(Map<String, dynamic> item) {
    if (_searchQuery.isEmpty) return true;
    final q = _searchQuery.toLowerCase();
    return _str(item, 'question').toLowerCase().contains(q) ||
        _str(item, 'hierarchy').toLowerCase().contains(q) ||
        _str(item, 'exam').toLowerCase().contains(q) ||
        _str(item, 'year').toLowerCase().contains(q) ||
        _str(item, 'paper_code').toLowerCase().contains(q) ||
        _str(item, 'subject').toLowerCase().contains(q) ||
        _str(item, 'answer').toLowerCase().contains(q) ||
        _str(item, 'description').toLowerCase().contains(q);
  }

  List<Map<String, dynamic>> get _queryFiltered {
    if (_searchQuery.isEmpty) return _allItems;
    return _allItems.where(_matchesQuery).toList();
  }

  List<Map<String, dynamic>> get _afterExam {
    final base = _queryFiltered;
    if (_selectedExams.isEmpty) return base;
    return base.where((it) => _selectedExams.contains(_str(it, 'exam'))).toList();
  }

  List<Map<String, dynamic>> get _afterYear {
    final base = _afterExam;
    if (_selectedYears.isEmpty) return base;
    return base.where((it) => _selectedYears.contains(_str(it, 'year'))).toList();
  }

  List<Map<String, dynamic>> get _afterPaper {
    final base = _afterYear;
    if (_selectedPapers.isEmpty) return base;
    return base.where((it) => _selectedPapers.contains(_str(it, 'paper_code'))).toList();
  }

  List<Map<String, dynamic>> get _filteredItems {
    final base = _afterPaper;
    if (_selectedCategories.isEmpty) return base;
    return base.where((it) => _selectedCategories.contains(_str(it, 'subject'))).toList();
  }

  Map<String, int> _facetCounts(List<Map<String, dynamic>> items, String key) {
    final counts = <String, int>{};
    for (final it in items) {
      final v = _str(it, key);
      if (v.isEmpty) continue;
      counts[v] = (counts[v] ?? 0) + 1;
    }
    return counts;
  }

  List<String> _sortedKeys(Map<String, int> counts, {bool descending = false}) {
    final keys = counts.keys.toList();
    keys.sort((a, b) => descending ? b.compareTo(a) : a.compareTo(b));
    return keys;
  }

  void _pruneCascadingSelections() {
    final validYears = _facetCounts(_afterExam, 'year').keys.toSet();
    _selectedYears.removeWhere((y) => !validYears.contains(y));

    final validPapers = _facetCounts(_afterYear, 'paper_code').keys.toSet();
    _selectedPapers.removeWhere((p) => !validPapers.contains(p));

    final validCats = _facetCounts(_afterPaper, 'subject').keys.toSet();
    _selectedCategories.removeWhere((c) => !validCats.contains(c));
  }

  Future<void> _openMultiSelectDialog({
    required String title,
    required Map<String, int> counts,
    required Set<String> selected,
    bool descending = false,
  }) async {
    final options = _sortedKeys(counts, descending: descending);
    if (options.isEmpty) {
      Get.snackbar('No Options', 'No $title options match the current selection.');
      return;
    }
    final temp = Set<String>.from(selected);
    String localFilter = '';

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final visible = localFilter.isEmpty
                ? options
                : options
                    .where((o) => o.toLowerCase().contains(localFilter.toLowerCase()))
                    .toList();
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.65,
              minChildSize: 0.4,
              maxChildSize: 0.9,
              builder: (_, scrollController) {
                return Column(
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
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Select $title',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              setModalState(() {
                                if (temp.length == options.length) {
                                  temp.clear();
                                } else {
                                  temp.addAll(options);
                                }
                              });
                            },
                            child: Text(
                              temp.length == options.length ? 'Clear All' : 'Select All',
                            ),
                          ),
                          TextButton(
                            onPressed: () => setModalState(() => temp.clear()),
                            child: const Text('All (Any)'),
                          ),
                        ],
                      ),
                    ),
                    if (options.length > 8)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: TextField(
                          decoration: InputDecoration(
                            hintText: 'Filter $title...',
                            prefixIcon: const Icon(Icons.search, size: 18),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onChanged: (v) => setModalState(() => localFilter = v.trim()),
                        ),
                      ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView.builder(
                        controller: scrollController,
                        itemCount: visible.length,
                        itemBuilder: (_, index) {
                          final opt = visible[index];
                          final isChecked = temp.contains(opt);
                          final count = counts[opt] ?? 0;
                          return CheckboxListTile(
                            value: isChecked,
                            dense: true,
                            title: Text(
                              opt,
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                            ),
                            secondary: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.indigo.shade50,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '$count',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.indigo.shade700,
                                ),
                              ),
                            ),
                            onChanged: (val) {
                              setModalState(() {
                                if (val == true) {
                                  temp.add(opt);
                                } else {
                                  temp.remove(opt);
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.indigo,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(
                              temp.isEmpty
                                  ? 'Show All $title'
                                  : 'Apply (${temp.length} selected)',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );

    if (confirmed == true) {
      setState(() {
        selected
          ..clear()
          ..addAll(temp);
        _pruneCascadingSelections();
      });
    }
  }

  void _clearAllFilters() {
    setState(() {
      _searchController.clear();
      _searchQuery = '';
      _selectedExams.clear();
      _selectedYears.clear();
      _selectedPapers.clear();
      _selectedCategories.clear();
    });
  }

  void _openMockExamDialog() {
    final candidates = _filteredItems
        .where((it) =>
            _str(it, 'option1').isNotEmpty && _str(it, 'question').isNotEmpty)
        .toList();

    if (candidates.isEmpty) {
      Get.snackbar(
        'No Questions',
        'No MCQ questions match the selected filters.',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    final totalAvailable = candidates.length;
    final presets = <int>[10, 20, 30, 50, 100]
        .where((n) => n < totalAvailable)
        .toList();
    int selectedCount = totalAvailable <= 20 ? totalAvailable : 20;
    bool shuffle = true;
    final customController = TextEditingController(text: '$selectedCount');

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Attend PYQ Mock Exam'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$totalAvailable matching questions available',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade700,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Number of Questions:',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ...presets.map((n) {
                          final active = selectedCount == n;
                          return ChoiceChip(
                            label: Text('$n'),
                            selected: active,
                            onSelected: (_) {
                              setDialogState(() {
                                selectedCount = n;
                                customController.text = '$n';
                              });
                            },
                          );
                        }),
                        ChoiceChip(
                          label: Text('All ($totalAvailable)'),
                          selected: selectedCount == totalAvailable,
                          onSelected: (_) {
                            setDialogState(() {
                              selectedCount = totalAvailable;
                              customController.text = '$totalAvailable';
                            });
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: customController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Custom count',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (val) {
                        final parsed = int.tryParse(val.trim());
                        if (parsed != null && parsed > 0) {
                          setDialogState(() {
                            selectedCount = parsed.clamp(1, totalAvailable);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Shuffle Questions',
                        style: TextStyle(fontSize: 14),
                      ),
                      value: shuffle,
                      onChanged: (v) => setDialogState(() => shuffle = v),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: Text('Start ($selectedCount)'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.indigo,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    final parsed = int.tryParse(customController.text.trim());
                    final count = (parsed ?? selectedCount).clamp(1, totalAvailable);
                    Navigator.pop(ctx);
                    _launchMockExam(candidates, count, shuffle);
                  },
                ),
              ],
            );
          },
        );
      },
    ).then((_) => customController.dispose());
  }

  void _launchMockExam(
    List<Map<String, dynamic>> candidates,
    int count,
    bool shuffle,
  ) {
    final pool = List<Map<String, dynamic>>.from(candidates);
    if (shuffle) {
      pool.shuffle();
    }
    final chosen = pool.take(count).toList();
    final quizQuestions = chosen.map((it) {
      final subj = _str(it, 'subject');
      return Question.fromJson({
        ...it,
        'category': subj.isNotEmpty ? subj : 'PYQ',
      });
    }).toList();

    final labelParts = <String>[
      if (_selectedExams.isNotEmpty) _selectedExams.join(', '),
      if (_selectedYears.isNotEmpty) _selectedYears.join(', '),
      if (_selectedCategories.isNotEmpty) _selectedCategories.join(', '),
    ];
    final titleSuffix =
        labelParts.isEmpty ? 'All Papers' : labelParts.join(' • ');

    final exam = Exam(
      id: 0,
      category: _selectedExams.length == 1 ? _selectedExams.first : 'PYQ',
      specialization: 'PYQ Mock ($titleSuffix)',
      locked: false,
      totalQuestions: quizQuestions.length,
      accessType: 'free',
      type: 'pyq',
    );
    Get.toNamed('/examSplash', arguments: {
      'exam': exam,
      'questions': quizQuestions,
    });
  }

  String _chipLabel(String label, Set<String> selected) {
    if (selected.isEmpty) return '$label: All';
    if (selected.length == 1) return '$label: ${selected.first}';
    return '$label (${selected.length})';
  }

  @override
  Widget build(BuildContext context) {
    final args = Get.arguments as Map<String, dynamic>?;
    final pageTitle = (args?['title'] ?? 'PYQ Question Papers').toString();

    final examCounts = _facetCounts(_queryFiltered, 'exam');
    final yearCounts = _facetCounts(_afterExam, 'year');
    final paperCounts = _facetCounts(_afterYear, 'paper_code');
    final catCounts = _facetCounts(_afterPaper, 'subject');
    final filtered = _filteredItems;
    final hasActiveFilters = _searchQuery.isNotEmpty ||
        _selectedExams.isNotEmpty ||
        _selectedYears.isNotEmpty ||
        _selectedPapers.isNotEmpty ||
        _selectedCategories.isNotEmpty;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: Text(pageTitle),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0.5,
        actions: [
          if (filtered.isNotEmpty)
            TextButton.icon(
              onPressed: _openMockExamDialog,
              icon: const Icon(Icons.quiz_outlined, size: 18, color: Colors.indigo),
              label: const Text(
                'Mock Exam',
                style: TextStyle(
                  color: Colors.indigo,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => _fetchPyqQuestions(forceRefresh: true),
          ),
        ],
      ),
      floatingActionButton: filtered.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: _openMockExamDialog,
              backgroundColor: Colors.indigo,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text('Attend Mock (${filtered.length})'),
            )
          : null,
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search exam, year, paper code, category or question...',
                    prefixIcon: const Icon(Icons.search, size: 20),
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
                    fillColor: const Color(0xFFF4F6FA),
                    contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (v) {
                    setState(() {
                      _searchQuery = v.trim();
                      _pruneCascadingSelections();
                    });
                  },
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterPill(
                        label: _chipLabel('Exam', _selectedExams),
                        active: _selectedExams.isNotEmpty,
                        onTap: () => _openMultiSelectDialog(
                          title: 'Exam',
                          counts: examCounts,
                          selected: _selectedExams,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: _chipLabel('Year', _selectedYears),
                        active: _selectedYears.isNotEmpty,
                        onTap: () => _openMultiSelectDialog(
                          title: 'Year',
                          counts: yearCounts,
                          selected: _selectedYears,
                          descending: true,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: _chipLabel('Paper', _selectedPapers),
                        active: _selectedPapers.isNotEmpty,
                        onTap: () => _openMultiSelectDialog(
                          title: 'Paper Code',
                          counts: paperCounts,
                          selected: _selectedPapers,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: _chipLabel('Category', _selectedCategories),
                        active: _selectedCategories.isNotEmpty,
                        onTap: () => _openMultiSelectDialog(
                          title: 'Category',
                          counts: catCounts,
                          selected: _selectedCategories,
                        ),
                      ),
                      if (hasActiveFilters) ...[
                        const SizedBox(width: 8),
                        ActionChip(
                          label: const Text('Reset'),
                          avatar: const Icon(Icons.clear_all, size: 16),
                          onPressed: _clearAllFilters,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Showing ${filtered.length} of ${_allItems.length} PYQ questions',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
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
                                onPressed: () => _fetchPyqQuestions(forceRefresh: true),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : filtered.isEmpty
                        ? const Center(
                            child: Text('No PYQ questions found for this selection.'),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (_, index) {
                              final item = filtered[index];
                              final qId = (item['id'] is int)
                                  ? item['id'] as int
                                  : index;
                              final isRevealed = _revealedIds.contains(qId);
                              final exam = _str(item, 'exam');
                              final year = _str(item, 'year');
                              final paper = _str(item, 'paper_code');
                              final subject = _str(item, 'subject');
                              final hierarchy = _str(item, 'hierarchy');
                              final answer = _str(item, 'answer');
                              final description = _str(item, 'description');

                              final tagParts = <String>[
                                if (exam.isNotEmpty) exam,
                                if (year.isNotEmpty) year,
                                if (paper.isNotEmpty) paper,
                                if (subject.isNotEmpty) subject,
                              ];

                              return Card(
                                elevation: 0.5,
                                color: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(color: Colors.grey.shade200),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.indigo.shade50,
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              'Q${index + 1}',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.indigo.shade700,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              children: tagParts.isNotEmpty
                                                  ? tagParts
                                                      .map(
                                                        (t) => Container(
                                                          padding: const EdgeInsets.symmetric(
                                                            horizontal: 7,
                                                            vertical: 2,
                                                          ),
                                                          decoration: BoxDecoration(
                                                            color: Colors.teal.shade50,
                                                            borderRadius: BorderRadius.circular(5),
                                                          ),
                                                          child: Text(
                                                            t,
                                                            style: TextStyle(
                                                              fontSize: 11,
                                                              fontWeight: FontWeight.w600,
                                                              color: Colors.teal.shade800,
                                                            ),
                                                          ),
                                                        ),
                                                      )
                                                      .toList()
                                                  : [
                                                      if (hierarchy.isNotEmpty)
                                                        Text(
                                                          hierarchy,
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            color: Colors.grey.shade600,
                                                          ),
                                                        ),
                                                    ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        _str(item, 'question'),
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          height: 1.4,
                                          color: Colors.black87,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () {
                                          setState(() {
                                            if (isRevealed) {
                                              _revealedIds.remove(qId);
                                            } else {
                                              _revealedIds.add(qId);
                                            }
                                          });
                                        },
                                        child: Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isRevealed
                                                ? Colors.green.shade50
                                                : const Color(0xFFF4F6FA),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(
                                              color: isRevealed
                                                  ? Colors.green.shade200
                                                  : Colors.grey.shade300,
                                            ),
                                          ),
                                          child: isRevealed
                                              ? Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        Icon(
                                                          Icons.check_circle,
                                                          size: 16,
                                                          color: Colors.green.shade700,
                                                        ),
                                                        const SizedBox(width: 6),
                                                        Expanded(
                                                          child: Text(
                                                            answer.isNotEmpty
                                                                ? answer
                                                                : 'No answer set',
                                                            style: TextStyle(
                                                              fontSize: 14,
                                                              fontWeight: FontWeight.w700,
                                                              color: Colors.green.shade800,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    if (description.isNotEmpty) ...[
                                                      const SizedBox(height: 6),
                                                      Text(
                                                        description,
                                                        style: TextStyle(
                                                          fontSize: 12.5,
                                                          color: Colors.grey.shade800,
                                                          height: 1.35,
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                )
                                              : Row(
                                                  mainAxisAlignment: MainAxisAlignment.center,
                                                  children: [
                                                    Icon(
                                                      Icons.visibility_outlined,
                                                      size: 16,
                                                      color: Colors.grey.shade700,
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Text(
                                                      'Tap to Reveal Answer',
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight: FontWeight.w600,
                                                        color: Colors.grey.shade700,
                                                      ),
                                                    ),
                                                  ],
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
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? Colors.indigo : const Color(0xFFF0F2F7),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? Colors.indigo : Colors.grey.shade300,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: active ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: active ? Colors.white : Colors.black54,
            ),
          ],
        ),
      ),
    );
  }
}
