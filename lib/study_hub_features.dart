import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'app_theme.dart';
import 'auth_controller.dart';
import 'page_guide_helper.dart';
import 'syllabus_offline_store.dart';

/// Interactive Active-Recall Flashcard Deck modal built from topic point-by-point items.
class SyllabusFlashcardDeckSheet {
  SyllabusFlashcardDeckSheet._();

  static void open(
    BuildContext context, {
    required String topicTitle,
    required List<Map<String, String>> cards,
    Color accent = AppTheme.primary,
  }) {
    if (cards.isEmpty) {
      Get.snackbar('Flashcards', 'No point-by-point recall cards available for this lesson yet.');
      return;
    }

    final List<Map<String, String>> deck = List<Map<String, String>>.from(cards);
    int index = 0;
    bool revealed = false;
    final Set<int> mastered = <int>{};
    final Set<int> reviewLater = <int>{};

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final current = deck[index];
            final String front = (current['key'] ?? current['keyword'] ?? topicTitle).toString();
            final String back = (current['value'] ?? current['point'] ?? '').toString();
            final double pct = deck.isEmpty ? 0 : (mastered.length / deck.length).clamp(0.0, 1.0);

            void goNext({required bool know}) {
              if (know) {
                mastered.add(index);
                reviewLater.remove(index);
              } else {
                reviewLater.add(index);
                mastered.remove(index);
              }
              if (index + 1 < deck.length) {
                setModalState(() {
                  index++;
                  revealed = false;
                });
              } else {
                StudyStreakHelper.recordActivity('flashcard', points: 10, course: topicTitle);
                setModalState(() {
                  revealed = false;
                });
                Get.snackbar(
                  'Deck Complete',
                  'Mastered ${mastered.length} of ${deck.length} cards (${reviewLater.length} marked for revision).',
                  snackPosition: SnackPosition.BOTTOM,
                );
              }
            }

            return Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(Icons.style_rounded, color: accent, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Active Recall • $topicTitle',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textDark,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Shuffle Deck',
                        icon: Icon(Icons.shuffle_rounded, color: accent, size: 20),
                        onPressed: () {
                          setModalState(() {
                            deck.shuffle();
                            index = 0;
                            revealed = false;
                            mastered.clear();
                            reviewLater.clear();
                          });
                        },
                      ),
                      Text(
                        '${index + 1}/${deck.length}',
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 6,
                      backgroundColor: accent.withValues(alpha: 0.12),
                      valueColor: AlwaysStoppedAnimation<Color>(accent),
                    ),
                  ),
                  const SizedBox(height: 16),
                  GestureDetector(
                    onTap: () => setModalState(() => revealed = !revealed),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      width: double.infinity,
                      constraints: const BoxConstraints(minHeight: 190),
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: revealed
                              ? [const Color(0xFFECFDF5), const Color(0xFFD1FAE5)]
                              : [const Color(0xFFF8FAFC), const Color(0xFFEEF2FF)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: (revealed ? accent : const Color(0xFF6366F1)).withValues(alpha: 0.35),
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            revealed ? 'ANSWER' : 'QUESTION / CLUE',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: revealed ? accent : const Color(0xFF4F46E5),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            front,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textDark,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (revealed)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                back,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                  height: 1.4,
                                ),
                              ),
                            )
                          else
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.visibility_rounded, size: 15, color: Color(0xFF4F46E5)),
                                  SizedBox(width: 6),
                                  Text(
                                    'Tap card to reveal answer',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF4F46E5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => goNext(know: false),
                          icon: const Icon(Icons.refresh_rounded, size: 17, color: Color(0xFFD97706)),
                          label: const Text('Revise Again'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFD97706),
                            side: const BorderSide(color: Color(0xFFF59E0B)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => goNext(know: true),
                          icon: const Icon(Icons.check_rounded, size: 17),
                          label: const Text('Know It'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Personalized Weak-Spot & Missed Questions Revision Queue Page.
class WeakTopicsRevisionPage extends StatefulWidget {
  const WeakTopicsRevisionPage({super.key});

  @override
  State<WeakTopicsRevisionPage> createState() => _WeakTopicsRevisionPageState();
}

class _WeakTopicsRevisionPageState extends State<WeakTopicsRevisionPage> {
  bool _loading = true;
  String _error = '';
  List<Map<String, dynamic>> _weakTopics = [];
  List<Map<String, dynamic>> _questions = [];

  @override
  void initState() {
    super.initState();
    _loadWeakTopics();
  }

  Future<void> _loadWeakTopics() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final uid = AuthController.instance.userId.value;
      if (uid <= 0) {
        setState(() {
          _loading = false;
          _error = 'Sign in to track your missed questions across exams.';
        });
        return;
      }
      final uri = Uri.parse('${AppConfig.weakTopicsRevision}?userid=$uid&limit=25');
      final res = await AppHttpClient.get(uri, timeout: const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          setState(() {
            _weakTopics = ((decoded['weak_topics'] as List?) ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            _questions = ((decoded['questions'] as List?) ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            _loading = false;
          });
          return;
        }
      }
      setState(() {
        _loading = false;
        _error = 'Unable to load revision deck (${res.statusCode})';
      });
    } catch (_) {
      setState(() {
        _loading = false;
        _error = 'Network error loading missed questions.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Smart Weak-Spot Revision'),
        backgroundColor: Colors.white,
        foregroundColor: AppTheme.textDark,
        elevation: 0.5,
        actions: [
          PageGuideHelper.helpButton(context, PageGuides.weakRevision),
        ],
      ),
      body: Column(
        children: [
          const PageGuideBanner(
            guide: PageGuides.weakRevision,
            margin: EdgeInsets.fromLTRB(16, 12, 16, 4),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
                : _error.isNotEmpty
                    ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error)))
                    : _questions.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.verified_rounded, size: 56, color: AppTheme.primary),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'No Missed Questions Yet!',
                                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Attempt exams or Quick Check polls — wrong answers automatically appear here for 10-minute revision.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13.5),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFB45309), Color(0xFFF59E0B)],
                            ),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.psychology_rounded, color: Colors.white, size: 32),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${_questions.length} Questions to Master',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const Text(
                                      'Built from your past wrong answers & polls',
                                      style: TextStyle(color: Colors.white70, fontSize: 12.5),
                                    ),
                                  ],
                                ),
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: const Color(0xFFB45309),
                                ),
                                onPressed: () => Get.toNamed('/studyExam', arguments: _questions),
                                child: const Text('Practice Now'),
                              ),
                            ],
                          ),
                        ),
                        if (_weakTopics.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          const Text(
                            'Topics Needing Attention',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _weakTopics.map((t) {
                              return Chip(
                                backgroundColor: const Color(0xFFFEF3C7),
                                label: Text(
                                  '${t['topic']} (${t['missed_count']})',
                                  style: const TextStyle(
                                    color: Color(0xFF92400E),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                        const SizedBox(height: 16),
                        ...List.generate(_questions.length, (i) {
                          final q = _questions[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Q${i + 1}. ${q['question'] ?? ''}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.flag_outlined, size: 18, color: Colors.grey),
                                        onPressed: () => ContentReportSheet.show(
                                          context,
                                          targetType: 'question',
                                          targetId: int.tryParse((q['id'] ?? 0).toString()) ?? 0,
                                          topicName: (q['category'] ?? '').toString(),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '✓ Correct: ${q['answer'] ?? ''}',
                                    style: const TextStyle(
                                      color: AppTheme.primary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                  if ((q['user_wrong_selected'] ?? '').toString().isNotEmpty)
                                    Text(
                                      '✕ Your choice: ${q['user_wrong_selected']}',
                                      style: const TextStyle(
                                        color: Color(0xFFDC2626),
                                        fontSize: 12.5,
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
        ],
      ),
    );
  }
}

/// Daily Study Streak & Course Leaderboard Page.
class StreakLeaderboardPage extends StatefulWidget {
  const StreakLeaderboardPage({super.key});

  @override
  State<StreakLeaderboardPage> createState() => _StreakLeaderboardPageState();
}

class _StreakLeaderboardPageState extends State<StreakLeaderboardPage> {
  bool _loading = true;
  Map<String, dynamic> _streak = {};
  List<Map<String, dynamic>> _leaders = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    try {
      final auth = AuthController.instance;
      final uid = auth.userId.value;
      final course = Uri.encodeComponent(auth.selectedCourseName.value.trim());
      final uri = Uri.parse('${AppConfig.studyStreak}?userid=$uid&course=$course');
      final res = await AppHttpClient.get(uri, timeout: const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          setState(() {
            _streak = decoded['user_streak'] is Map
                ? Map<String, dynamic>.from(decoded['user_streak'])
                : {};
            _leaders = ((decoded['leaderboard'] as List?) ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            _loading = false;
          });
          return;
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final int curStreak = int.tryParse((_streak['current_streak'] ?? 0).toString()) ?? 0;
    final int bestStreak = int.tryParse((_streak['longest_streak'] ?? 0).toString()) ?? 0;
    final int xp = int.tryParse((_streak['total_xp'] ?? 0).toString()) ?? 0;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Daily Streak & Leaderboard'),
        backgroundColor: Colors.white,
        foregroundColor: AppTheme.textDark,
        elevation: 0.5,
        actions: [
          PageGuideHelper.helpButton(context, PageGuides.streakLeaderboard),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
          : RefreshIndicator(
              onRefresh: _loadData,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const PageGuideBanner(
                    guide: PageGuides.streakLeaderboard,
                    margin: EdgeInsets.only(bottom: 14),
                  ),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0F3D24), Color(0xFF1B8A4E)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _streakStat('🔥 Streak', '$curStreak Days'),
                        _streakStat('🏆 Best', '$bestStreak Days'),
                        _streakStat('⚡ Total XP', '$xp'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Top Aspirants Leaderboard',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  if (_leaders.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Text(
                        'Complete lessons, flashcards, or quizzes to climb the leaderboard!',
                        textAlign: TextAlign.center,
                      ),
                    )
                  else
                    ..._leaders.map((row) {
                      final rank = row['rank'] ?? 0;
                      final isMe = row['userid'] == AuthController.instance.userId.value;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: isMe ? const Color(0xFFECFDF5) : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isMe ? AppTheme.primary : Colors.grey.shade200,
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 15,
                              backgroundColor: rank <= 3
                                  ? const Color(0xFFFEF3C7)
                                  : Colors.grey.shade100,
                              child: Text(
                                '#$rank',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: rank <= 3
                                      ? const Color(0xFFB45309)
                                      : Colors.grey.shade700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    (row['name'] ?? 'Learner').toString(),
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    '🔥 ${row['current_streak']}d streak',
                                    style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '${row['total_xp']} XP',
                              style: const TextStyle(
                                color: AppTheme.primary,
                                fontWeight: FontWeight.w800,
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
  }

  Widget _streakStat(String label, String val) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 4),
        Text(
          val,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

/// PSC Statement-Style & Chronology Practice Generator Page.
class StatementPracticePage extends StatefulWidget {
  const StatementPracticePage({super.key});

  @override
  State<StatementPracticePage> createState() => _StatementPracticePageState();
}

class _StatementPracticePageState extends State<StatementPracticePage> {
  final TextEditingController _rootCtrl = TextEditingController();
  bool _loading = true;
  List<Map<String, dynamic>> _questions = [];
  String _error = '';

  @override
  void initState() {
    super.initState();
    final course = AuthController.instance.selectedCourseName.value.trim();
    _rootCtrl.text = course.isNotEmpty ? course : 'LDC';
    _fetchPractice();
  }

  Future<void> _fetchPractice() async {
    final kw = _rootCtrl.text.trim().isNotEmpty ? _rootCtrl.text.trim() : 'LDC';
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final uri = Uri.parse(AppConfig.statementPractice).replace(queryParameters: {
        'root_keyword': kw,
        'limit': '15',
      });
      final res = await AppHttpClient.get(uri, timeout: const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          setState(() {
            _questions = ((decoded['questions'] as List?) ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            _loading = false;
          });
          return;
        }
      }
      setState(() {
        _loading = false;
        _error = 'No statement questions found for "$kw".';
      });
    } catch (_) {
      setState(() {
        _loading = false;
        _error = 'Network error generating statement quiz.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('PSC Statement & Chronology'),
        backgroundColor: Colors.white,
        foregroundColor: AppTheme.textDark,
        elevation: 0.5,
        actions: [
          PageGuideHelper.helpButton(context, PageGuides.statementPractice),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const PageGuideBanner(
              guide: PageGuides.statementPractice,
              margin: EdgeInsets.only(bottom: 12),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _rootCtrl,
                    decoration: InputDecoration(
                      labelText: 'Course / Hierarchy Root',
                      hintText: 'e.g. LDC',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    onSubmitted: (_) => _fetchPractice(),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                  onPressed: _fetchPractice,
                  child: const Text('Generate'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator(color: AppTheme.primary)))
            else if (_error.isNotEmpty)
              Expanded(child: Center(child: Text(_error)))
            else if (_questions.isEmpty)
              const Expanded(child: Center(child: Text('No statement items available for this course yet.')))
            else
              Expanded(
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text('Start ${_questions.length}-Question Statement Quiz'),
                        onPressed: () {
                          StudyStreakHelper.recordActivity('statement_quiz', points: 15, course: _rootCtrl.text.trim());
                          Get.toNamed('/studyExam', arguments: _questions);
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView.builder(
                        itemCount: _questions.length,
                        itemBuilder: (_, i) {
                          final q = _questions[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${i + 1}. ${q['question'] ?? ''}',
                                    style: const TextStyle(fontWeight: FontWeight.w700, height: 1.4),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Answer: ${q['answer'] ?? ''}',
                                    style: const TextStyle(
                                      color: AppTheme.primary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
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
              ),
          ],
        ),
      ),
    );
  }
}

/// Offline Downloaded Syllabus Packs Manager Page.
class OfflineDownloadsPage extends StatefulWidget {
  const OfflineDownloadsPage({super.key});

  @override
  State<OfflineDownloadsPage> createState() => _OfflineDownloadsPageState();
}

class _OfflineDownloadsPageState extends State<OfflineDownloadsPage> {
  List<Map<String, dynamic>> _packs = [];
  List<Map<String, dynamic>> _sectionPacks = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      SyllabusOfflineStore.listSavedPacks(),
      SectionOfflineStore.listSavedPacks(),
    ]);
    if (mounted) {
      setState(() {
        _packs = results[0];
        _sectionPacks = results[1];
        _loading = false;
      });
    }
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'timeline':
        return Icons.timeline_rounded;
      case 'search':
        return Icons.manage_search_rounded;
      case 'today_in_history':
        return Icons.history_edu_rounded;
      default:
        return Icons.menu_book_rounded;
    }
  }

  void _openSectionPack(Map<String, dynamic> p) {
    final type = (p['pack_type'] ?? 'study').toString();
    final title = (p['title'] ?? 'Offline Pack').toString();
    final kws = (p['keywords'] is List)
        ? (p['keywords'] as List).map((e) => e.toString()).toList()
        : <String>[];
    final route = (p['route'] ?? '').toString();
    if (type == 'timeline') {
      Get.toNamed('/timeline', arguments: {
        'title': title,
        if (kws.isNotEmpty) 'keyword': kws.last,
        'offlineDownload': true,
      });
      return;
    }
    if (type == 'today_in_history') {
      Get.toNamed('/todayinhistory', arguments: {
        'title': title,
        if (kws.isNotEmpty) 'keyword': kws.last,
        if (kws.isNotEmpty) 'keywords': kws,
        'offlineDownload': true,
      });
      return;
    }
    if (type == 'search') {
      if (route == '/keywordSummary' && kws.isNotEmpty) {
        Get.toNamed('/keywordSummary', arguments: {
          'keyword': kws.first,
          'title': title,
          'offlineDownload': true,
        });
      } else {
        Get.toNamed('/keywordSearch', arguments: {
          if (kws.isNotEmpty) 'keyword': kws.join(','),
          'title': title,
          'offlineDownload': true,
        });
      }
      return;
    }
    final endpoint = (p['endpoint'] ?? '').toString();
    if (type == 'page' && route.isNotEmpty) {
      Get.toNamed(route, arguments: {
        'title': title,
        if (endpoint.isNotEmpty) 'endpoint': endpoint,
        if (kws.isNotEmpty) 'keywords': kws,
        if (kws.isNotEmpty) 'keyword': kws.last,
        'offlineDownload': true,
      });
      return;
    }
    Get.toNamed('/studyFull', arguments: {
      'title': title,
      'keywords': kws.isNotEmpty ? kws : [title],
      'offlineDownload': true,
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isEmpty = _packs.isEmpty && _sectionPacks.isEmpty;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Offline Study Packs'),
        backgroundColor: Colors.white,
        foregroundColor: AppTheme.textDark,
        elevation: 0.5,
        actions: [
          PageGuideHelper.helpButton(context, PageGuides.offlineDownloads),
        ],
      ),
      body: Column(
        children: [
          const PageGuideBanner(
            guide: PageGuides.offlineDownloads,
            margin: EdgeInsets.fromLTRB(16, 12, 16, 4),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
                : isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No offline packs saved yet.\nTap the Download icon in Syllabus Study, Study, Timeline, or Search to read offline!',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          if (_packs.isNotEmpty) ...[
                            const Padding(
                              padding: EdgeInsets.only(bottom: 8),
                              child: Text(
                                'Syllabus Books',
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppTheme.textMid),
                              ),
                            ),
                            ..._packs.map((p) {
                              final rid = int.tryParse((p['root_id'] ?? 0).toString()) ?? 0;
                              final kw = (p['root_keyword'] ?? 'Course').toString();
                              return Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                child: ListTile(
                                  leading: const CircleAvatar(
                                    backgroundColor: Color(0xFFECFDF5),
                                    child: Icon(Icons.offline_pin_rounded, color: AppTheme.primary),
                                  ),
                                  title: Text(kw, style: const TextStyle(fontWeight: FontWeight.w800)),
                                  subtitle: Text('${p['topics_count'] ?? 0} lessons saved locally'),
                                  trailing: IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                                    onPressed: () async {
                                      await SyllabusOfflineStore.removePack(rid);
                                      _load();
                                    },
                                  ),
                                  onTap: () => Get.toNamed('/syllabusstudy', arguments: {
                                    'title': kw,
                                    'keyword': kw,
                                    'kid': rid,
                                  }),
                                ),
                              );
                            }),
                          ],
                          if (_sectionPacks.isNotEmpty) ...[
                            const Padding(
                              padding: EdgeInsets.only(top: 6, bottom: 8),
                              child: Text(
                                'Saved Sections (Study, Timeline & Search)',
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppTheme.textMid),
                              ),
                            ),
                            ..._sectionPacks.map((p) {
                              final pid = (p['pack_id'] ?? '').toString();
                              final type = (p['pack_type'] ?? 'study').toString();
                              final title = (p['title'] ?? 'Offline Pack').toString();
                              final itemsCount = p['items_count'] ?? 0;
                              return Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: const Color(0xFFECFDF5),
                                    child: Icon(_iconForType(type), color: AppTheme.primary),
                                  ),
                                  title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                                  subtitle: Text('${type.replaceAll('_', ' ').toUpperCase()} • $itemsCount items saved offline'),
                                  trailing: IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                                    onPressed: () async {
                                      await SectionOfflineStore.removePack(pid);
                                      _load();
                                    },
                                  ),
                                  onTap: () => _openSectionPack(p),
                                ),
                              );
                            }),
                          ],
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}
