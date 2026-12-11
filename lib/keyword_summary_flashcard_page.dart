import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'ad_controller.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'exam_model.dart';
import 'question_model.dart';
import 'study_mode_page.dart';
import 'summary_card_model.dart';

class KeywordSummaryFlashcard {
  final int id;
  final int kid;
  final String keyword;
  final String? summary;
  final int examQuestionCount;
  final String? addedAt;

  KeywordSummaryFlashcard({
    required this.id,
    required this.kid,
    required this.keyword,
    this.summary,
    this.examQuestionCount = 10,
    this.addedAt,
  });

  factory KeywordSummaryFlashcard.fromJson(Map<String, dynamic> json) {
    final int qCount =
        int.tryParse((json['exam_question_count'] ?? 10).toString()) ?? 10;
    return KeywordSummaryFlashcard(
      id: int.tryParse((json['id'] ?? 0).toString()) ?? 0,
      kid: int.tryParse((json['kid'] ?? 0).toString()) ?? 0,
      keyword: (json['keyword'] ?? '').toString(),
      summary: json['summary']?.toString(),
      examQuestionCount: qCount < 0 ? 0 : qCount,
      addedAt: json['added_at']?.toString(),
    );
  }

  String get formattedDate {
    if (addedAt == null || addedAt!.isEmpty) return '';
    final parsed = DateTime.tryParse(addedAt!);
    if (parsed == null) return '';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year}';
  }
}

class KeywordSummaryFlashcardController extends GetxController {
  var flashcards = <KeywordSummaryFlashcard>[].obs;
  var isLoading = true.obs;
  var isCreatingExam = false.obs;
  var errorMsg = ''.obs;
  var currentIndex = 0.obs;

  final PageController pageController = PageController();

  @override
  void onInit() {
    super.onInit();
    fetchFlashcards();
  }

  @override
  void onClose() {
    pageController.dispose();
    super.onClose();
  }

  Future<void> fetchFlashcards({bool force = false}) async {
    try {
      isLoading(true);
      errorMsg('');
      final res = await AppHttpClient.get(
        Uri.parse(AppConfig.keywordSummaryKnowledgeFlashcard),
        ttl: const Duration(minutes: 5),
        forceRefresh: force,
      );
      if (res.statusCode == 200) {
        final List data = json.decode(utf8.decode(res.bodyBytes));
        flashcards.value =
            data.map((e) => KeywordSummaryFlashcard.fromJson(e)).toList();
        if (currentIndex.value >= flashcards.length) {
          currentIndex.value = 0;
        }
      } else {
        errorMsg('Failed to load: ${res.statusCode}');
      }
    } catch (e) {
      errorMsg('Error: $e');
    } finally {
      isLoading(false);
    }
  }

  void jumpToCard(int index) {
    if (index < 0 || index >= flashcards.length) return;
    currentIndex.value = index;
    if (pageController.hasClients) {
      pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void goPrevious() {
    if (currentIndex.value > 0) {
      jumpToCard(currentIndex.value - 1);
    }
  }

  void goNext() {
    if (currentIndex.value < flashcards.length - 1) {
      jumpToCard(currentIndex.value + 1);
    }
  }

  Future<void> attendExamForCard(KeywordSummaryFlashcard card) async {
    if (isCreatingExam.value) return;
    final String kw = card.keyword.trim();
    if (kw.isEmpty) return;

    isCreatingExam.value = true;
    try {
      final Map<String, dynamic> bodyMap = {'keyword': kw};
      if (card.examQuestionCount > 0) {
        bodyMap['count'] = card.examQuestionCount;
      }

      final response = await http
          .post(
            Uri.parse(AppConfig.createExamByKeyword),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(bodyMap),
          )
          .timeout(const Duration(seconds: 25));

      Map<String, dynamic> data = {};
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          data = decoded;
        }
      } catch (_) {}

      if (response.statusCode == 200 || response.statusCode == 201) {
        final examMap = (data['exam'] is Map<String, dynamic>)
            ? Map<String, dynamic>.from(data['exam'])
            : <String, dynamic>{};

        final int examId = data['exam_id'] ?? examMap['id'] ?? 0;
        final String cat =
            (data['category'] ?? examMap['category'] ?? kw).toString();
        final String spec = (examMap['specialization'] != null &&
                examMap['specialization'].toString().isNotEmpty)
            ? examMap['specialization'].toString()
            : 'Flashcard Exam: $kw';

        final int count = (data['qid'] is List)
            ? (data['qid'] as List).length
            : (data['question_count'] ??
                (data['questions'] is List
                    ? (data['questions'] as List).length
                    : card.examQuestionCount));

        final Exam exam = Exam(
          id: examId,
          category: cat,
          specialization: spec,
          locked: examMap['locked'] == true ||
              examMap['locked'] == 'true' ||
              examMap['locked'] == 1,
          totalQuestions: count,
          accessType:
              (examMap['access_type'] ?? examMap['accessType'] ?? 'free')
                  .toString(),
          instructions: examMap['instructions']?.toString() ??
              'Exam generated for keyword: $kw',
          description: examMap['description']?.toString() ??
              'Exam covering $kw with $count questions.',
          plans: examMap['plans'] ?? [],
        );

        List<Question> questions = [];
        if (data['questions'] != null && data['questions'] is List) {
          questions = (data['questions'] as List)
              .map((q) => Question.fromJson(q))
              .toList();
        }

        Get.toNamed('/examSplash', arguments: {
          'exam': exam,
          'questions': questions,
        });
      } else {
        final msg =
            data['error'] ?? data['message'] ?? 'No MCQs found for "$kw".';
        Get.snackbar(
          'Exam Notice',
          msg.toString(),
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.orange.shade800,
          colorText: Colors.white,
          margin: const EdgeInsets.all(14),
          borderRadius: 12,
        );
      }
    } catch (e) {
      Get.snackbar(
        'Connection Error',
        'Could not create exam. Please check your connection.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red.shade700,
        colorText: Colors.white,
        margin: const EdgeInsets.all(14),
        borderRadius: 12,
      );
    } finally {
      isCreatingExam.value = false;
    }
  }
}

class KeywordSummaryKnowledgeFlashcardPage extends StatelessWidget {
  KeywordSummaryKnowledgeFlashcardPage({super.key});

  final KeywordSummaryFlashcardController controller =
      Get.put(KeywordSummaryFlashcardController());

  void _openPreviousCardsSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Row(
                  children: [
                    Icon(Icons.history_rounded, color: Colors.indigo.shade700),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'All & Previous Flashcards',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      '${controller.flashcards.length} cards',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.grey.shade600,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: controller.flashcards.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, idx) {
                    final fc = controller.flashcards[idx];
                    final bool isCurrent = idx == controller.currentIndex.value;
                    final bool isLatest = idx == 0;
                    final String qLabel = fc.examQuestionCount > 0
                        ? '${fc.examQuestionCount} Qs Exam'
                        : 'Full MCQ Exam';
                    return ListTile(
                      selected: isCurrent,
                      selectedTileColor: Colors.indigo.withValues(alpha: 0.06),
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: isLatest
                            ? Colors.green.shade600
                            : Colors.indigo.shade100,
                        child: Text(
                          '${idx + 1}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isLatest
                                ? Colors.white
                                : Colors.indigo.shade800,
                          ),
                        ),
                      ),
                      title: Text(
                        fc.keyword,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                      subtitle: Text(
                        '${isLatest ? "Latest" : "Previous"}${fc.formattedDate.isNotEmpty ? " • ${fc.formattedDate}" : ""} • $qLabel',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                      trailing: isCurrent
                          ? Icon(Icons.check_circle_rounded,
                              color: Colors.indigo.shade700, size: 20)
                          : const Icon(Icons.arrow_forward_ios_rounded,
                              size: 14),
                      onTap: () {
                        Navigator.of(context).pop();
                        controller.jumpToCard(idx);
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

  @override
  Widget build(BuildContext context) {
    final dynamic rawArgs = Get.arguments;
    final String appBarTitle = (rawArgs is Map &&
            rawArgs['title'] != null &&
            rawArgs['title'].toString().trim().isNotEmpty)
        ? rawArgs['title'].toString().trim()
        : 'Knowledge Flashcard';

    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      bottomNavigationBar: NodeAdBanner.forCurrentRoute(
        navHints: const [
          'knowledgeFlashcard',
          'quickKnowledgeFlashcard',
        ],
      ),
      appBar: AppBar(
        title: Text(appBarTitle),
        backgroundColor: Colors.white,
        elevation: 1,
        iconTheme: const IconThemeData(color: Colors.black),
        titleTextStyle: const TextStyle(
          color: Colors.black87,
          fontWeight: FontWeight.bold,
          fontSize: 19,
        ),
        actions: [
          Obx(() {
            if (controller.flashcards.isEmpty) return const SizedBox.shrink();
            return TextButton.icon(
              onPressed: () => _openPreviousCardsSheet(context),
              icon: Icon(Icons.history_rounded,
                  size: 18, color: Colors.indigo.shade800),
              label: Text(
                'Previous (${controller.flashcards.length})',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: Colors.indigo.shade800,
                ),
              ),
            );
          }),
          IconButton(
            tooltip: 'Refresh Flashcards',
            onPressed: () => controller.fetchFlashcards(force: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Obx(() {
        if (controller.isLoading.value) {
          return const Center(child: CircularProgressIndicator());
        }
        if (controller.errorMsg.isNotEmpty) {
          return Center(
            child: Text(
              controller.errorMsg.value,
              style: const TextStyle(color: Colors.black54),
            ),
          );
        }
        if (controller.flashcards.isEmpty) {
          return const Center(
            child: Text(
              'No flashcards available yet.',
              style: TextStyle(color: Colors.black54),
            ),
          );
        }

        return PageView.builder(
          controller: controller.pageController,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          onPageChanged: (idx) => controller.currentIndex.value = idx,
          itemCount: controller.flashcards.length,
          itemBuilder: (context, index) {
            final card = controller.flashcards[index];
            final bool isLatest = index == 0;
            final String qBadge = card.examQuestionCount > 0
                ? '${card.examQuestionCount} Qs'
                : 'Full';

            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.blue.shade50,
                    Colors.purple.shade50,
                    Colors.white,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 20,
                    spreadRadius: 2,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Status badge row (Latest / Previous + Date)
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: isLatest
                              ? Colors.green.shade600
                              : Colors.indigo.shade600,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          isLatest
                              ? 'LATEST FLASHCARD'
                              : 'PREVIOUS FLASHCARD',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      if (card.formattedDate.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          card.formattedDate,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.grey.shade700,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Heading
                  Text(
                    card.keyword,
                    style: TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w900,
                      color: Colors.indigo.shade900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Study Mode + Attend Exam Actions
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      InkWell(
                        onTap: () {
                          StudyModeHelper.open(
                            keyword: card.keyword,
                            kid: card.kid > 0 ? card.kid : null,
                            summary: card.summary,
                          );
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.indigo.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: Colors.indigo.withValues(alpha: 0.25)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.auto_stories_rounded,
                                  size: 15, color: Colors.indigo.shade800),
                              const SizedBox(width: 5),
                              Text(
                                'Study Mode',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.indigo.shade800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Obx(() => InkWell(
                            onTap: controller.isCreatingExam.value
                                ? null
                                : () => controller.attendExamForCard(card),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFF1B8A4E),
                                    Color(0xFF27AE60),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF1B8A4E)
                                        .withValues(alpha: 0.25),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (controller.isCreatingExam.value)
                                    const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  else
                                    const Icon(Icons.quiz_rounded,
                                        size: 15, color: Colors.white),
                                  const SizedBox(width: 5),
                                  Text(
                                    'Attend Exam ($qBadge)',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )),
                    ],
                  ),
                  const Divider(height: 24, thickness: 1.5),
                  // Summary Body (Same GUI as Knowledge Capsule)
                  Expanded(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: Builder(
                        builder: (context) {
                          final summaryText = card.summary ?? '';
                          if (summaryText.isEmpty) {
                            return const Text(
                              'No summary available.',
                              style: TextStyle(
                                fontSize: 18,
                                color: Colors.black87,
                                height: 1.7,
                                fontWeight: FontWeight.w600,
                              ),
                            );
                          }
                          final cards = SummaryCardModel.parse(summaryText);
                          if (cards.isNotEmpty) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: cards.map((sc) {
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 16),
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: sc.accentColor
                                          .withValues(alpha: 0.25),
                                      width: 1.2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: sc.accentColor
                                            .withValues(alpha: 0.06),
                                        blurRadius: 10,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(6),
                                            decoration: BoxDecoration(
                                              color: sc.accentColor
                                                  .withValues(alpha: 0.12),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(sc.icon,
                                                color: sc.accentColor,
                                                size: 16),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              sc.cleanTitle,
                                              style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.indigo.shade900,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      ...sc.items.map((item) {
                                        return Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 8),
                                          child: item.hasValue
                                              ? RichText(
                                                  text: TextSpan(
                                                    children: [
                                                      TextSpan(
                                                        text:
                                                            '${item.label}  —  ',
                                                        style: const TextStyle(
                                                          fontSize: 14.5,
                                                          color: Colors.black87,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          height: 1.5,
                                                        ),
                                                      ),
                                                      TextSpan(
                                                        text: item.value,
                                                        style: TextStyle(
                                                          fontSize: 14.5,
                                                          color: sc.accentColor,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          height: 1.5,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                )
                                              : Text(
                                                  item.rawText,
                                                  style: const TextStyle(
                                                    fontSize: 14.5,
                                                    color: Colors.black87,
                                                    fontWeight: FontWeight.w500,
                                                    height: 1.5,
                                                  ),
                                                ),
                                        );
                                      }),
                                    ],
                                  ),
                                );
                              }).toList(),
                            );
                          }
                          return Text(
                            summaryText,
                            style: const TextStyle(
                              fontSize: 18,
                              color: Colors.black87,
                              height: 1.7,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Footer with Previous / Next Controls + Card Indicator
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        onPressed:
                            index > 0 ? () => controller.jumpToCard(index - 1) : null,
                        icon: const Icon(Icons.chevron_left_rounded, size: 20),
                        label: const Text('Newer'),
                      ),
                      Text(
                        '${index + 1} of ${controller.flashcards.length}',
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: index < controller.flashcards.length - 1
                            ? () => controller.jumpToCard(index + 1)
                            : null,
                        icon: const Text('Previous'),
                        label: const Icon(Icons.chevron_right_rounded, size: 20),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      }),
    );
  }
}
