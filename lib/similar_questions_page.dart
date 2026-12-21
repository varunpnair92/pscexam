import 'package:flutter/material.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'skeleton_loader.dart';

class SimilarQuestionsPage extends StatefulWidget {
  final String? initialQuery;
  final int? excludeQid;

  const SimilarQuestionsPage({
    super.key,
    this.initialQuery,
    this.excludeQid,
  });

  @override
  State<SimilarQuestionsPage> createState() => _SimilarQuestionsPageState();
}

class _SimilarQuestionsPageState extends State<SimilarQuestionsPage> {
  late final TextEditingController _searchController;
  bool _isLoading = false;
  String? _errorMessage;
  bool _isAutoMode = true;
  String? _selectedConcept;
  List<Map<String, dynamic>> _groups = [];
  List<Map<String, dynamic>> _results = [];

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.initialQuery ?? '');
    if (widget.initialQuery != null && widget.initialQuery!.trim().isNotEmpty) {
      _searchSimilar(widget.initialQuery!.trim());
    } else {
      _loadAutoGroups();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAutoGroups() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _isAutoMode = true;
      _selectedConcept = null;
    });

    try {
      final uri = Uri.parse(AppConfig.findSimilarQuestions).replace(
        queryParameters: {'auto': '1', 'marked_only': '1', 'limit': '60'},
      );
      final response = await AppHttpClient.get(
        uri,
        ttl: const Duration(minutes: 10),
        timeout: const Duration(seconds: 20),
      );
      if (response.statusCode == 200) {
        final data = await AppHttpClient.decodeJsonAsync(response.bodyBytes) as Map<String, dynamic>;
        final rawGroups = (data['groups'] as List<dynamic>? ?? []);
        setState(() {
          _groups = rawGroups.cast<Map<String, dynamic>>();
          _isLoading = false;
        });
      } else {
        setState(() {
          _errorMessage = 'Server returned ${response.statusCode}';
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Failed to load similar question categories: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _searchSimilar(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      _loadAutoGroups();
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _isAutoMode = false;
    });

    try {
      final uri = Uri.parse(AppConfig.findSimilarQuestions).replace(
        queryParameters: {
          'q': trimmed,
          if (widget.excludeQid != null) 'qid': widget.excludeQid.toString(),
          'limit': '30',
        },
      );
      final response = await AppHttpClient.get(
        uri,
        ttl: const Duration(minutes: 10),
        timeout: const Duration(seconds: 15),
      );
      if (response.statusCode == 200) {
        final data = await AppHttpClient.decodeJsonAsync(response.bodyBytes) as Map<String, dynamic>;
        final rawList = (data['results'] as List<dynamic>? ?? []);
        setState(() {
          _results = rawList.cast<Map<String, dynamic>>();
          _isLoading = false;
        });
      } else {
        setState(() {
          _errorMessage = 'Server returned ${response.statusCode}';
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Failed to load similar questions: $e';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibleGroups = _selectedConcept == null
        ? _groups
        : _groups.where((g) => g['concept'] == _selectedConcept).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Similar & Parallel Questions'),
        actions: [
          IconButton(
            icon: const Icon(Icons.auto_awesome),
            tooltip: 'Auto-Detect Categories',
            onPressed: () {
              _searchController.clear();
              _loadAutoGroups();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _searchSimilar,
                    decoration: InputDecoration(
                      hintText: 'Search e.g. ഗാന്ധി, പിതാവ്, മോപ്പസാങ്...',
                      prefixIcon: const Icon(Icons.compare_arrows),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                _loadAutoGroups();
                              },
                            )
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _isLoading
                      ? null
                      : () => _searchSimilar(_searchController.text),
                  child: const Text('Find'),
                ),
              ],
            ),
          ),
          if (_isAutoMode && _groups.isNotEmpty)
            SizedBox(
              height: 46,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                scrollDirection: Axis.horizontal,
                itemCount: _groups.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return ChoiceChip(
                      label: Text('All (${_groups.length})'),
                      selected: _selectedConcept == null,
                      onSelected: (_) => setState(() => _selectedConcept = null),
                    );
                  }
                  final g = _groups[index - 1];
                  final concept = (g['concept'] ?? '').toString();
                  final count = g['count'] ?? 0;
                  return ChoiceChip(
                    label: Text('$concept ($count)'),
                    selected: _selectedConcept == concept,
                    onSelected: (_) => setState(() {
                      _selectedConcept = _selectedConcept == concept ? null : concept;
                    }),
                  );
                },
              ),
            ),
          const SizedBox(height: 4),
          if (_isLoading)
            const Expanded(child: SkeletonCardList())
          else if (_errorMessage != null)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Text(
                    _errorMessage!,
                    style: const TextStyle(color: Colors.red),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            )
          else if (_isAutoMode)
            Expanded(
              child: visibleGroups.isEmpty
                  ? const Center(child: Text('No parallel question categories found.'))
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: visibleGroups.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final group = visibleGroups[index];
                        final concept = (group['concept'] ?? '').toString();
                        final items = (group['items'] as List<dynamic>? ?? []);
                        return Card(
                          elevation: 2,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        concept,
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: Theme.of(context).colorScheme.primary,
                                        ),
                                      ),
                                    ),
                                    Chip(
                                      label: Text('${items.length} parallel'),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ],
                                ),
                                const Divider(),
                                ...items.map((raw) {
                                  final item = raw as Map<String, dynamic>;
                                  final q = (item['question'] ?? '').toString();
                                  final a = (item['answer'] ?? '').toString();
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          q,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if (a.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 2),
                                            child: Text(
                                              'Ans: $a',
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: Colors.green.shade700,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            )
          else if (_results.isEmpty)
            const Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24.0),
                  child: Text(
                    'No similar questions found. Try a keyword like ഗാന്ധി or പിതാവ്.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                itemCount: _results.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = _results[index];
                  final question = (item['question'] ?? '').toString();
                  final answer = (item['answer'] ?? '').toString();
                  final score = item['similarity_score'] ?? 0;

                  return Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Chip(
                                label: Text('Match: $score%'),
                                visualDensity: VisualDensity.compact,
                              ),
                              if (item['id'] != null)
                                Text(
                                  '#${item['id']}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            question,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (answer.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Answer: $answer',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.green.shade700,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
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
