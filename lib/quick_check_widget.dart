import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_config.dart';
import 'auth_controller.dart';
import 'home_controller.dart';
import 'math_formula.dart';

class _QuickCheckQuestion {
  final int id;
  final String question;
  final String? questionImage;
  final List<String> options;
  final List<String?> optionImages;
  final String answer;
  final String description;
  final List<int> optionCounts;
  int? selectedOption; // 1..4 (1-based)

  _QuickCheckQuestion({
    required this.id,
    required this.question,
    this.questionImage,
    required this.options,
    required this.optionImages,
    required this.answer,
    required this.description,
    required this.optionCounts,
    this.selectedOption,
  });

  bool get isAnswered => selectedOption != null && selectedOption! >= 1 && selectedOption! <= 4;

  int get correctOptionNumber {
    final ansClean = answer.trim().toLowerCase();
    for (int i = 0; i < options.length; i++) {
      if (options[i].trim().toLowerCase() == ansClean) {
        return i + 1;
      }
    }
    if (ansClean == 'a' || ansClean == '1' || ansClean == 'option a') return 1;
    if (ansClean == 'b' || ansClean == '2' || ansClean == 'option b') return 2;
    if (ansClean == 'c' || ansClean == '3' || ansClean == 'option c') return 3;
    if (ansClean == 'd' || ansClean == '4' || ansClean == 'option d') return 4;
    return -1;
  }

  bool get isCorrect => isAnswered && selectedOption == correctOptionNumber;

  factory _QuickCheckQuestion.fromJson(Map<String, dynamic> json) {
    final List<String> opts = (json['options'] is List && (json['options'] as List).isNotEmpty)
        ? (json['options'] as List).map((e) => e.toString()).toList()
        : [
            (json['option1'] ?? 'Option A').toString(),
            (json['option2'] ?? 'Option B').toString(),
            (json['option3'] ?? 'Option C').toString(),
            (json['option4'] ?? 'Option D').toString(),
          ];
    while (opts.length < 4) {
      opts.add('Option ${String.fromCharCode(65 + opts.length)}');
    }

    final List<String?> optImgs = [
      json['option1_image']?.toString(),
      json['option2_image']?.toString(),
      json['option3_image']?.toString(),
      json['option4_image']?.toString(),
    ];

    final List<int> counts = [0, 0, 0, 0];
    if (json['option_counts'] is List) {
      final rawCounts = json['option_counts'] as List;
      for (int i = 0; i < 4 && i < rawCounts.length; i++) {
        counts[i] = int.tryParse(rawCounts[i].toString()) ?? 0;
      }
    }

    int? userOpt;
    if (json['user_selected_option'] != null) {
      final parsed = int.tryParse(json['user_selected_option'].toString());
      if (parsed != null && parsed >= 1 && parsed <= 4) {
        userOpt = parsed;
      }
    }

    return _QuickCheckQuestion(
      id: int.tryParse((json['id'] ?? json['questionid'] ?? 0).toString()) ?? 0,
      question: (json['question'] ?? '').toString(),
      questionImage: json['question_image']?.toString(),
      options: opts.take(4).toList(),
      optionImages: optImgs,
      answer: (json['answer'] ?? '').toString(),
      description: (json['description'] ?? '').toString().trim(),
      optionCounts: counts,
      selectedOption: userOpt,
    );
  }
}

/// Interactive poll-style Quick Check widget designed to fit seamlessly into Home Screen
/// (positioned via node `app_order` & `show_in_app`) and also reusable full-screen via `QuickCheckPage`.
class QuickCheckSectionWidget extends StatefulWidget {
  final Map<String, dynamic> node;
  final int? explicitExamId;
  final bool showBorderCard;

  const QuickCheckSectionWidget({
    super.key,
    required this.node,
    this.explicitExamId,
    this.showBorderCard = true,
  });

  @override
  State<QuickCheckSectionWidget> createState() => _QuickCheckSectionWidgetState();
}

class _QuickCheckSectionWidgetState extends State<QuickCheckSectionWidget> {
  bool _isLoading = true;
  bool _hasError = false;
  int _examId = 0;
  int _currentIndex = 0;
  bool _showExplanation = false;
  String _accessType = 'free';
  List<_QuickCheckQuestion> _questions = [];

  @override
  void initState() {
    super.initState();
    _loadQuickCheckExam();
  }

  @override
  void didUpdateWidget(covariant QuickCheckSectionWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final int newId = widget.explicitExamId ?? HomeController.resolveNodeExamId(widget.node);
    final int oldId = oldWidget.explicitExamId ?? HomeController.resolveNodeExamId(oldWidget.node);
    if (newId != oldId ||
        (widget.node['name'] ?? '') != (oldWidget.node['name'] ?? '') ||
        ((_hasError || _questions.isEmpty) && !_isLoading)) {
      _loadQuickCheckExam();
    }
  }

  String _headerTitle() {
    final String rawName = (widget.node['name'] ?? '').toString().trim();
    if (rawName.isEmpty || rawName.toLowerCase() == 'quickcheck' || rawName.toLowerCase() == 'quick check') {
      return 'Quick Check on Your Knowledge!';
    }
    return rawName;
  }

  String _fullImageUrl(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw.toLowerCase() == 'null') return '';
    if (raw.startsWith('http')) return raw;
    final String root = AppConfig.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
    if (raw.startsWith('/')) return '$root$raw';
    return '$root/$raw';
  }

  Future<void> _loadQuickCheckExam() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    final int resolvedId = widget.explicitExamId != null && widget.explicitExamId! > 0
        ? widget.explicitExamId!
        : HomeController.resolveNodeExamId(widget.node);
    final String nameHint = (widget.node['name'] ?? 'quickcheck').toString().trim();
    final int userId = AuthController.instance.userId.value;

    try {
      final Map<String, String> qp = {
        if (resolvedId > 0) 'exam_id': resolvedId.toString(),
        if (nameHint.isNotEmpty) 'name': nameHint,
        if (userId > 0) 'userid': userId.toString(),
      };
      final uri = Uri.parse(AppConfig.quickCheckExam).replace(queryParameters: qp);
      final res = await AppHttpClient.get(uri, timeout: const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic> && decoded['questions'] is List) {
          final int fetchedExamId = int.tryParse((decoded['exam_id'] ?? resolvedId).toString()) ?? resolvedId;
          final parsed = (decoded['questions'] as List)
              .whereType<Map>()
              .map((q) => _QuickCheckQuestion.fromJson(Map<String, dynamic>.from(q)))
              .toList();

          await _mergeLocalAnswers(fetchedExamId, parsed);

          if (mounted) {
            setState(() {
              _examId = fetchedExamId;
              _accessType = (decoded['access_type'] ?? widget.node['access_type'] ?? 'free').toString();
              _questions = parsed;
              _currentIndex = 0;
              _showExplanation = false;
              _isLoading = false;
            });
          }
          return;
        }
      }

      // Fallback directly to /api/testexam/<examId>/ (exact examSplash endpoint) if examId is positive
      if (resolvedId > 0) {
        final fallbackRes = await AppHttpClient.get(
          Uri.parse('${AppConfig.testExam}$resolvedId/'),
          ttl: const Duration(minutes: 5),
          timeout: const Duration(seconds: 10),
        );
        if (fallbackRes.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(fallbackRes.bodyBytes));
          if (decoded is Map<String, dynamic> && decoded['questions'] is List) {
            final parsed = (decoded['questions'] as List)
                .whereType<Map>()
                .map((q) => _QuickCheckQuestion.fromJson(Map<String, dynamic>.from(q)))
                .toList();

            await _mergeLocalAnswers(resolvedId, parsed);

            if (mounted) {
              setState(() {
                _examId = resolvedId;
                _accessType = (decoded['access_type'] ?? widget.node['access_type'] ?? 'free').toString();
                _questions = parsed;
                _currentIndex = 0;
                _showExplanation = false;
                _isLoading = false;
              });
            }
            return;
          }
        }
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
      }
    }
  }

  Future<void> _mergeLocalAnswers(int examId, List<_QuickCheckQuestion> list) async {
    if (examId <= 0 || list.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString('quickcheck_ans_$examId');
      if (raw == null || raw.isEmpty) return;
      final Map<String, dynamic> saved = jsonDecode(raw);
      for (final q in list) {
        if (!q.isAnswered) {
          final val = saved[q.id.toString()];
          final parsed = val != null ? int.tryParse(val.toString()) : null;
          if (parsed != null && parsed >= 1 && parsed <= 4) {
            q.selectedOption = parsed;
            if (q.optionCounts[parsed - 1] == 0) {
              q.optionCounts[parsed - 1] = 1;
            }
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _saveLocalAnswer(int examId, int questionId, int selectedOpt) async {
    if (examId <= 0) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final String key = 'quickcheck_ans_$examId';
      final String? raw = prefs.getString(key);
      final Map<String, dynamic> saved = raw != null && raw.isNotEmpty ? jsonDecode(raw) : {};
      saved[questionId.toString()] = selectedOpt;
      await prefs.setString(key, jsonEncode(saved));
    } catch (_) {}
  }

  Future<void> _onOptionTap(_QuickCheckQuestion q, int optionIndex) async {
    final auth = AuthController.instance;
    if (!auth.canAccess({...widget.node, 'access_type': _accessType})) {
      auth.showPremiumAlert();
      return;
    }

    if (q.isAnswered) return; // Lock once answered just like Quick Check poll

    final int selectedOpt = optionIndex + 1;
    setState(() {
      q.selectedOption = selectedOpt;
      q.optionCounts[optionIndex] = q.optionCounts[optionIndex] + 1;
    });

    _saveLocalAnswer(_examId, q.id, selectedOpt);

    try {
      final res = await AppHttpClient.postJson(
        Uri.parse(AppConfig.quickCheckVote),
        body: {
          'userid': auth.userId.value,
          'exam_id': _examId,
          'question_id': q.id,
          'selected_option': selectedOpt,
        },
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(utf8.decode(res.bodyBytes));
        if (data is Map && data['option_counts'] is List && mounted) {
          final serverCounts = data['option_counts'] as List;
          setState(() {
            for (int i = 0; i < 4 && i < serverCounts.length; i++) {
              q.optionCounts[i] = int.tryParse(serverCounts[i].toString()) ?? q.optionCounts[i];
            }
          });
        }
      }
    } catch (_) {
      // Keep optimistic update even on transient network errors
    }
  }

  int get _correctCount => _questions.where((q) => q.isCorrect).length;

  void _goToQuestion(int targetIndex) {
    if (targetIndex < 0 || targetIndex >= _questions.length || targetIndex == _currentIndex) return;
    setState(() {
      _currentIndex = targetIndex;
      _showExplanation = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_isLoading && (_hasError || _questions.isEmpty)) {
      // Do not break Home screen if no exam was configured yet
      return const SizedBox.shrink();
    }

    final Widget content = _isLoading
        ? const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: CircularProgressIndicator(color: Color(0xFF1B8A4E), strokeWidth: 2.5),
            ),
          )
        : _buildQuickCheckBody();

    if (!widget.showBorderCard) {
      return content;
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade200, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1B8A4E).withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: content,
    );
  }

  Widget _buildQuickCheckBody() {
    final _QuickCheckQuestion q = _questions[_currentIndex];
    final int total = _questions.length;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (details) {
        final double v = details.primaryVelocity ?? 0;
        if (v < -180 && _currentIndex < total - 1) {
          _goToQuestion(_currentIndex + 1);
        } else if (v > 180 && _currentIndex > 0) {
          _goToQuestion(_currentIndex - 1);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ─── TOP HEADER: Brain Title + Trophy Score ───
          Row(
            children: [
              const Text('🧠', style: TextStyle(fontSize: 18)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _headerTitle(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF1E3A5F),
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('🏆', style: TextStyle(fontSize: 14)),
                    const SizedBox(width: 4),
                    Text(
                      '$_correctCount / $total',
                      style: const TextStyle(
                        color: Color(0xFF1F2937),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // ─── ANIMATED QUESTION + OPTIONS SLIDE ───
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: child),
            child: Column(
              key: ValueKey('qc_q_${q.id}_$_currentIndex'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Question Text
                MathText(
                  text: q.question,
                  style: const TextStyle(
                    color: Color(0xFF111827),
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    height: 1.48,
                  ),
                ),

                if (_fullImageUrl(q.questionImage).isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      _fullImageUrl(q.questionImage),
                      height: 140,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                // 4 Option Poll Cards
                ...List.generate(q.options.length, (i) {
                  return Padding(
                    padding: EdgeInsets.only(bottom: i < q.options.length - 1 ? 10 : 0),
                    child: _buildOptionCard(q, i),
                  );
                }),

                // Optional Explanation Pill when answered and description is non-empty
                if (q.isAnswered &&
                    q.description.isNotEmpty &&
                    q.description.toLowerCase() != 'null') ...[
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: () => setState(() => _showExplanation = !_showExplanation),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFBBF7D0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.lightbulb_outline_rounded,
                                  size: 16, color: Color(0xFF15803D)),
                              const SizedBox(width: 6),
                              const Text(
                                'Explanation',
                                style: TextStyle(
                                  color: Color(0xFF15803D),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const Spacer(),
                              Icon(
                                _showExplanation
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                size: 18,
                                color: const Color(0xFF15803D),
                              ),
                            ],
                          ),
                          if (_showExplanation) ...[
                            const SizedBox(height: 6),
                            MathText(
                              text: q.description,
                              style: const TextStyle(
                                color: Color(0xFF14532D),
                                fontSize: 13.5,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 16),

          // ─── DOTS INDICATOR + `5 / 10` COUNTER PILL ───
          _buildDotPagination(total),

          const SizedBox(height: 10),

          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: _currentIndex > 0 ? () => _goToQuestion(_currentIndex - 1) : null,
                icon: const Icon(Icons.chevron_left_rounded, size: 22),
                color: const Color(0xFF374151),
                disabledColor: Colors.grey.shade300,
                visualDensity: VisualDensity.compact,
                tooltip: 'Previous Question',
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF374151),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  '${_currentIndex + 1} / $total',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: _currentIndex < total - 1 ? () => _goToQuestion(_currentIndex + 1) : null,
                icon: const Icon(Icons.chevron_right_rounded, size: 22),
                color: const Color(0xFF374151),
                disabledColor: Colors.grey.shade300,
                visualDensity: VisualDensity.compact,
                tooltip: 'Next Question',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOptionCard(_QuickCheckQuestion q, int index) {
    final int optionNumber = index + 1;
    final String letter = String.fromCharCode(65 + index); // A, B, C, D
    final bool answered = q.isAnswered;
    final bool isCorrectOpt = optionNumber == q.correctOptionNumber;
    final bool isSelectedWrong = answered && q.selectedOption == optionNumber && !isCorrectOpt;

    final int totalVotes = q.optionCounts.fold<int>(0, (sum, c) => sum + c);
    final int thisCount = q.optionCounts[index];
    final double ratio = totalVotes > 0 ? (thisCount / totalVotes).clamp(0.0, 1.0) : 0.0;

    final Color borderColor = answered
        ? (isCorrectOpt
            ? const Color(0xFF22C55E).withValues(alpha: 0.55)
            : (isSelectedWrong
                ? const Color(0xFFEF4444).withValues(alpha: 0.55)
                : Colors.grey.shade300))
        : Colors.grey.shade300;

    final Color bgColor = answered
        ? (isCorrectOpt
            ? const Color(0xFFF0FDF4)
            : (isSelectedWrong ? const Color(0xFFFEF2F2) : Colors.white))
        : Colors.white;

    final Color barFillColor = isCorrectOpt
        ? const Color(0xFF16A34A)
        : (isSelectedWrong ? const Color(0xFFDC2626) : const Color(0xFF94A3B8));

    final String imgUrl = _fullImageUrl(q.optionImages[index]);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: answered ? null : () => _onOptionTap(q, index),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 11),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor, width: 1.15),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.025),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (answered)
                    Icon(
                      isCorrectOpt ? Icons.check_circle_rounded : Icons.cancel_rounded,
                      size: 20,
                      color: isCorrectOpt ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                    )
                  else
                    Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B8A4E).withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFF1B8A4E).withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        letter,
                        style: const TextStyle(
                          color: Color(0xFF1B8A4E),
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: MathText(
                      text: '$letter. ${q.options[index]}',
                      style: const TextStyle(
                        color: Color(0xFF111827),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),

              if (imgUrl.isNotEmpty) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    imgUrl,
                    height: 85,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ],

              // Poll progress bar + response count (matches screenshot)
              if (answered) ...[
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: ratio > 0 ? ratio.clamp(0.03, 1.0) : 0.0,
                          minHeight: 4,
                          backgroundColor: const Color(0xFFE5E7EB),
                          valueColor: AlwaysStoppedAnimation<Color>(barFillColor),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '$thisCount',
                      style: const TextStyle(
                        color: Color(0xFF374151),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDotPagination(int total) {
    // Window dots if > 14 questions so row stays compact and never overflows
    const int maxVisible = 14;
    int start = 0;
    int end = total;
    if (total > maxVisible) {
      start = (_currentIndex - (maxVisible ~/ 2)).clamp(0, total - maxVisible);
      end = start + maxVisible;
    }

    return Center(
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (int i = start; i < end; i++)
            GestureDetector(
              onTap: () => _goToQuestion(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: i == _currentIndex ? 9 : 7,
                height: i == _currentIndex ? 9 : 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == _currentIndex
                      ? const Color(0xFF0284C7)
                      : (_questions[i].isAnswered
                          ? (_questions[i].isCorrect
                              ? const Color(0xFF86EFAC)
                              : const Color(0xFFFCA5A5))
                          : const Color(0xFFD1D5DB)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Standalone page when a `quickcheck` node is opened via navigation (`/quickcheck`).
class QuickCheckPage extends StatelessWidget {
  const QuickCheckPage({super.key});

  @override
  Widget build(BuildContext context) {
    final Map<String, dynamic> args = (Get.arguments is Map)
        ? Map<String, dynamic>.from(Get.arguments)
        : <String, dynamic>{};

    final Map<String, dynamic> node = (args['node'] is Map)
        ? Map<String, dynamic>.from(args['node'])
        : <String, dynamic>{
            'name': args['title'] ?? 'quickcheck',
            if (args['keywords'] != null) 'keywords': args['keywords'],
            if (args['keyword'] != null) 'keyword': args['keyword'],
            if (args['endpoint'] != null) 'url': args['endpoint'],
            if (args['exam_id'] != null) 'exam_id': args['exam_id'],
          };

    final int? explicitExamId = args['exam_id'] != null
        ? int.tryParse(args['exam_id'].toString())
        : null;
    final String appBarTitle = (args['title'] ?? node['name'] ?? 'Quick Check').toString();

    return Scaffold(
      backgroundColor: const Color(0xFFF4FBF4),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Color(0xFF0D3320), size: 20),
          onPressed: () => Get.back(),
        ),
        title: Text(
          appBarTitle.toLowerCase() == 'quickcheck' ? 'Quick Check' : appBarTitle,
          style: const TextStyle(
            color: Color(0xFF0D3320),
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        child: QuickCheckSectionWidget(
          node: node,
          explicitExamId: explicitExamId,
          showBorderCard: true,
        ),
      ),
    );
  }
}
