import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'exam_model.dart';
import 'question_model.dart';
import 'skeleton_loader.dart';

class RepeatedQuestionsPage extends StatefulWidget {
  const RepeatedQuestionsPage({super.key});

  @override
  State<RepeatedQuestionsPage> createState() => _RepeatedQuestionsPageState();
}

class _RepeatedQuestionsPageState extends State<RepeatedQuestionsPage> {
  final TextEditingController _filterController = TextEditingController();
  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _fetchRepeated();
  }

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  Future<void> _fetchRepeated() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final kw = _filterController.text.trim();
      final uri = Uri.parse(AppConfig.repeatedQuestions).replace(
        queryParameters: {
          'marked_only': '1',
          'limit': '100',
          if (kw.isNotEmpty) 'hierarchy': kw,
        },
      );
      final res = await AppHttpClient.get(
        uri,
        ttl: const Duration(minutes: 10),
        timeout: const Duration(seconds: 15),
      );
      if (res.statusCode == 200) {
        final data = await AppHttpClient.decodeJsonAsync(res.bodyBytes) as Map<String, dynamic>;
        final raw = (data['results'] as List<dynamic>? ?? []);
        setState(() {
          _items = raw.cast<Map<String, dynamic>>();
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
        _error = 'Failed to load repeated questions: $e';
        _isLoading = false;
      });
    }
  }

  void _startQuickQuiz() {
    final quizQuestions = _items
        .where((it) => (it['option1'] ?? '').toString().isNotEmpty)
        .take(20)
        .map((it) => Question.fromJson(it))
        .toList();
    if (quizQuestions.isEmpty) {
      Get.snackbar('Notice', 'No MCQ options available for quick quiz.');
      return;
    }
    final exam = Exam(
      id: 0,
      category: 'Repeated Questions',
      specialization: 'Top ${quizQuestions.length} Repeated',
      locked: false,
      totalQuestions: quizQuestions.length,
      type: 'mock',
      accessType: 'free',
      instructions: 'Practice the most repeated PSC questions.',
      description: 'Quick quiz generated from marked repeated questions.',
      plans: const [],
    );
    Get.toNamed('/examSplash', arguments: {
      'exam': exam,
      'questions': quizQuestions,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Most Repeated Questions'),
        actions: [
          if (!_isLoading && _items.isNotEmpty)
            TextButton.icon(
              onPressed: _startQuickQuiz,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Quick Quiz'),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _filterController,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _fetchRepeated(),
                    decoration: InputDecoration(
                      hintText: 'Filter by keyword or hierarchy (e.g. LDC, കേരളം)...',
                      prefixIcon: const Icon(Icons.repeat),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(onPressed: _fetchRepeated, child: const Text('Filter')),
              ],
            ),
          ),
          if (_isLoading)
            const Expanded(child: SkeletonCardList())
          else if (_error != null)
            Expanded(child: Center(child: Text(_error!, style: const TextStyle(color: Colors.red))))
          else if (_items.isEmpty)
            const Expanded(child: Center(child: Text('No repeated questions found.')))
          else
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: _items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = _items[index];
                  final q = (item['question'] ?? '').toString();
                  final a = (item['answer'] ?? '').toString();
                  final count = item['repeat_count'] ?? 0;
                  final exams = (item['exams'] as List<dynamic>? ?? []).join(' • ');
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Chip(
                            label: Text('$count x Repeated'),
                            visualDensity: VisualDensity.compact,
                          ),
                          const SizedBox(height: 4),
                          Text(q, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                          if (a.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text('Ans: $a', style: TextStyle(color: Colors.green.shade700, fontWeight: FontWeight.w500)),
                          ],
                          if (exams.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(exams, style: Theme.of(context).textTheme.bodySmall),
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
