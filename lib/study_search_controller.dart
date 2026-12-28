import 'dart:convert';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'exam_keyword_filter.dart';
import 'home_controller.dart';
import 'test_controller.dart';

class StudySearchController extends GetxController {
  var isLoading = false.obs;
  var isSearched = false.obs;
  var currentKeyword = "".obs;
  
  var questions = [].obs;
  var description = "".obs;
  var summary = "".obs;
  var summaryLines = <String>[].obs;
  var pointByPointList = <dynamic>[].obs;
  var associatedKeywords = <Map<String, dynamic>>[].obs;
  var point = "".obs;
  var isNoteLoading = false.obs;
  var descriptionPages = <String>[].obs;
  var currentPage = 0.obs;

  var searchHistory = <String>[].obs;

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    if (args != null && args["keyword"] != null) {
      final String kw = args["keyword"].toString();
      performSearch(kw);
    }
  }

  /// Perform search with Malayalam or English keyword
  Future<void> performSearch(String rawQuery) async {
    final String query = rawQuery.trim();
    if (query.isEmpty) return;

    if (!searchHistory.contains(query)) {
      searchHistory.insert(0, query);
      if (searchHistory.length > 10) {
        searchHistory.removeLast();
      }
    }

    currentKeyword.value = query;
    isSearched.value = true;
    isLoading.value = true;

    List<String> keywords = query
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    if (keywords.isEmpty) {
      keywords = [query];
    }

    try {
      await Future.wait([
        fetchQuestionsByKeyword(keywords),
        if (keywords.length == 1) fetchKeywordDescription(keywords.first) else fetchKeywordDescription(query),
      ]);
    } catch (e) {
      Get.snackbar("Error", "Could not fetch search details. Please try again.");
    } finally {
      isLoading.value = false;
    }
  }

  /// Fetch questions using same API as studyFull page
  Future<void> fetchQuestionsByKeyword(List<String> keywords) async {
    // Check for Live Exam exact match if single keyword
    if (keywords.length == 1) {
      try {
        if (Get.isRegistered<HomeController>()) {
          final homeCtrl = Get.find<HomeController>();
          final liveExam = homeCtrl.findExamByName(keywords.first);

          if (liveExam != null && liveExam['id'] != null) {
            if (Get.isRegistered<TestController>()) {
              final testCtrl = Get.find<TestController>();
              await testCtrl.loadQuestionsOnly(liveExam['id']);

              questions.assignAll(
                testCtrl.questions
                    .map(
                      (q) => {
                        "id": q.id,
                        "question": q.question,
                        "options": q.options,
                        "answer": q.answer,
                        "description": q.description,
                      },
                    )
                    .toList(),
              );
              return;
            }
          }
        }
      } catch (_) {}
    }

    final res = await AppHttpClient.postJson(
      Uri.parse(AppConfig.keywordQuestions),
      body: {"keywords": keywords},
      cacheTtl: const Duration(minutes: 15),
    );

    if (res.statusCode == 200) {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      questions.value = decoded is List ? sanitizeSearchQuestions(decoded) : [];
    } else {
      questions.clear();
    }
  }

  /// Fetch keyword description + classified summary using keywordSearchSummary + keywordDesc fallback
  Future<void> fetchKeywordDescription(String keyword) async {
    final cleanKw = keyword.trim();
    if (cleanKw.isEmpty) return;

    isNoteLoading.value = true;
    description.value = "";
    summary.value = "";
    summaryLines.clear();
    pointByPointList.clear();
    associatedKeywords.clear();
    point.value = "";
    descriptionPages.clear();

    String cleanText(String raw) => raw
        .replaceAll(RegExp(r'\[citation:\s*\d+\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[citation:[^\]]+\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[\d+\]'), '')
        .trim();

    try {
      try {
        final sumUri = Uri.parse(AppConfig.keywordSearchSummary)
            .replace(queryParameters: {'keyword': cleanKw});
        final sumRes = await AppHttpClient.get(
          sumUri,
          ttl: const Duration(minutes: 15),
          timeout: const Duration(seconds: 8),
        );
        if (sumRes.statusCode == 200) {
          final sumData = jsonDecode(utf8.decode(sumRes.bodyBytes));
          if (sumData is Map) {
            final d = cleanText((sumData['description'] ?? '').toString());
            if (d.isNotEmpty && d.toLowerCase() != 'null') {
              description.value = d;
            }
            final s = (sumData['summary'] ?? '').toString().trim();
            if (s.isNotEmpty && s.toLowerCase() != 'null') {
              summary.value = s;
            }
            final pt = (sumData['point'] ?? '').toString().trim();
            if (pt.isNotEmpty && pt.toLowerCase() != 'null') {
              point.value = pt;
            }
            if (sumData['summary_lines'] is List) {
              summaryLines.assignAll(
                (sumData['summary_lines'] as List).map((e) => e.toString()),
              );
            }
            if (sumData['point_by_point'] is List) {
              pointByPointList.assignAll(sumData['point_by_point'] as List);
            }
            associatedKeywords.assignAll(
              extractAssociatedKeywords(sumData['children']),
            );
          }
        }
      } catch (_) {}

      if (description.value.isEmpty) {
        final res = await AppHttpClient.get(
          Uri.parse("${AppConfig.keywordDesc}${Uri.encodeComponent(cleanKw)}/"),
          ttl: const Duration(minutes: 15),
        );
        if (res.statusCode == 200) {
          final data = jsonDecode(utf8.decode(res.bodyBytes));
          final rawDesc = (data["note"] ?? data["notes"] ?? data["description"] ?? "").toString();
          final cleaned = cleanText(rawDesc);
          if (cleaned.isNotEmpty && cleaned.toLowerCase() != 'null') {
            description.value = cleaned;
          }
        }
      }

      if (description.value.isNotEmpty) {
        descriptionPages.value = splitDescription(description.value);
      } else {
        descriptionPages.clear();
      }
      currentPage.value = 0;
    } catch (e) {
      if (description.value.isEmpty) {
        description.value = "";
      }
    } finally {
      isNoteLoading.value = false;
    }
  }

  /// Split description text into paginated chunks
  List<String> splitDescription(String text) {
    final cleaned = text
        .replaceAll(RegExp(r'\[citation:\s*\d+\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[citation:[^\]]+\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[\d+\]'), '')
        .trim();
    if (cleaned.isEmpty) return [];

    final lines = cleaned
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (cleaned.length < 1500 && lines.length <= 15) {
      return [cleaned];
    }

    const int linesPerPage = 10;
    List<String> pages = [];
    for (int i = 0; i < lines.length; i += linesPerPage) {
      final chunk = lines.sublist(i, (i + linesPerPage).clamp(0, lines.length));
      pages.add(chunk.join('\n'));
    }

    return pages;
  }

  /// Clear current search results
  void clearSearch() {
    currentKeyword.value = "";
    isSearched.value = false;
    questions.clear();
    description.value = "";
    summary.value = "";
    summaryLines.clear();
    pointByPointList.clear();
    point.value = "";
    descriptionPages.clear();
  }

  void handleBack() {
    Get.back();
  }
}
