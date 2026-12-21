import 'package:flutter/material.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'skeleton_loader.dart';

class ConfusingFactsPage extends StatefulWidget {
  const ConfusingFactsPage({super.key});

  @override
  State<ConfusingFactsPage> createState() => _ConfusingFactsPageState();
}

class _ConfusingFactsPageState extends State<ConfusingFactsPage> {
  bool _isLoading = true;
  bool _quizMode = false;
  String? _error;
  List<Map<String, dynamic>> _pairs = [];
  final Set<int> _revealedIds = {};

  @override
  void initState() {
    super.initState();
    _fetchPairs();
  }

  Future<void> _fetchPairs() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final uri = Uri.parse(AppConfig.confusingFacts).replace(
        queryParameters: {'marked_only': '1', 'limit': '60'},
      );
      final res = await AppHttpClient.get(
        uri,
        ttl: const Duration(minutes: 10),
        timeout: const Duration(seconds: 15),
      );
      if (res.statusCode == 200) {
        final data = await AppHttpClient.decodeJsonAsync(res.bodyBytes) as Map<String, dynamic>;
        final raw = (data['pairs'] as List<dynamic>? ?? []);
        setState(() {
          _pairs = raw.cast<Map<String, dynamic>>();
          _isLoading = false;
        });
      } else {
        setState(() {
          _error = 'Server returned ${res.statusCode}';
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Failed to load confusing pairs: $e';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Confusing Pairs (Compare & Score)'),
        actions: [
          Row(
            children: [
              const Text('Quiz', style: TextStyle(fontSize: 13)),
              Switch(
                value: _quizMode,
                onChanged: (v) => setState(() {
                  _quizMode = v;
                  _revealedIds.clear();
                }),
              ),
            ],
          ),
        ],
      ),
      body: _isLoading
          ? const SkeletonCardList()
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red)))
              : _pairs.isEmpty
                  ? const Center(child: Text('No confusing pairs found.'))
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: _pairs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final pair = _pairs[index];
                        final concept = (pair['concept'] ?? '').toString();
                        final items = (pair['items'] as List<dynamic>? ?? []);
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
                                    Text(
                                      concept,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: Theme.of(context).colorScheme.primary,
                                      ),
                                    ),
                                    Chip(
                                      label: Text('${items.length} pairs'),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ],
                                ),
                                const Divider(),
                                ...items.map((raw) {
                                  final it = raw as Map<String, dynamic>;
                                  final id = (it['id'] as num?)?.toInt() ?? 0;
                                  final q = (it['question'] ?? '').toString();
                                  final a = (it['answer'] ?? '').toString();
                                  final isRevealed = !_quizMode || _revealedIds.contains(id);
                                  return InkWell(
                                    onTap: _quizMode
                                        ? () => setState(() => _revealedIds.add(id))
                                        : null,
                                    child: Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: Colors.grey.shade50,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: Colors.grey.shade200),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(q, style: const TextStyle(fontWeight: FontWeight.w600)),
                                          const SizedBox(height: 4),
                                          if (isRevealed)
                                            Text(
                                              'Ans: $a',
                                              style: TextStyle(
                                                color: Colors.green.shade700,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            )
                                          else
                                            Text(
                                              'Tap to reveal answer',
                                              style: TextStyle(
                                                color: Theme.of(context).colorScheme.primary,
                                                fontSize: 12,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}
