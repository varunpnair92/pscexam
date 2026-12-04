import 'dart:convert';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';

class KeywordSearchController extends GetxController {
  var isLoading = false.obs;
  var questions = [].obs;
  
  // ─── History & Keywords Management ───
  var searchHistory = <String>[].obs;
  var keywordsList = <String>[].obs;
  var selectedKeyword = "".obs; // empty string = combined mode (all keywords)

  // ─── Show Point & Study Mode State ───
  var showPoint = false.obs;
  RxBool get isPointByPointMode => showPoint;
  var isPointsLoading = false.obs;
  var pointsList = <Map<String, String>>[].obs;

  var showStudyMode = false.obs;
  var isStudyModeLoading = false.obs;
  var studyModeItems = <Map<String, dynamic>>[].obs;

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    if (args != null && args["keyword"] != null) {
      String rawKw = args["keyword"].toString();
      processSearchQuery(rawKw);
    }
  }

  void processSearchQuery(String query) {
    if (query.trim().isEmpty) return;

    List<String> parsedKws = query
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    if (parsedKws.isEmpty) return;

    for (String kw in parsedKws) {
      if (!keywordsList.any((k) => k.toLowerCase() == kw.toLowerCase())) {
        keywordsList.add(kw);
      }
    }
    
    if (!searchHistory.contains(query)) {
      searchHistory.add(query);
    }
    
    selectedKeyword.value = "";
    fetchQuestions();
    if (showPoint.value) {
      fetchPoints();
    }
    if (showStudyMode.value) {
      fetchStudyModeData();
    }
  }

  void selectKeywordTile(String keyword) {
    String trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      selectedKeyword.value = "";
    } else if (selectedKeyword.value.toLowerCase() == trimmed.toLowerCase()) {
      // Toggle off to combined mode if tapped again
      selectedKeyword.value = "";
    } else {
      selectedKeyword.value = trimmed;
    }
    fetchQuestions();
    if (showPoint.value) {
      fetchPoints();
    }
    if (showStudyMode.value) {
      fetchStudyModeData();
    }
  }

  void removeKeywordTile(String keyword) {
    String trimmed = keyword.trim();
    keywordsList.removeWhere((k) => k.toLowerCase() == trimmed.toLowerCase());
    
    if (selectedKeyword.value.toLowerCase() == trimmed.toLowerCase()) {
      selectedKeyword.value = "";
    }

    fetchQuestions();
    if (showPoint.value) {
      fetchPoints();
    }
    if (showStudyMode.value) {
      fetchStudyModeData();
    }
  }

  void toggleShowPoint(bool enabled) {
    showPoint.value = enabled;
    if (enabled) {
      showStudyMode.value = false;
      if (pointsList.isEmpty) {
        fetchPoints();
      }
    }
  }

  void toggleShowStudyMode(bool enabled) {
    showStudyMode.value = enabled;
    if (enabled) {
      showPoint.value = false;
      fetchStudyModeData();
    }
  }

  Future<void> fetchStudyModeData() async {
    final List<String> targets = selectedKeyword.value.isNotEmpty
        ? [selectedKeyword.value]
        : (keywordsList.isNotEmpty ? keywordsList.toList() : <String>[]);

    if (targets.isEmpty) {
      studyModeItems.clear();
      return;
    }

    isStudyModeLoading.value = true;
    final List<Map<String, dynamic>> collected = [];

    for (final kw in targets) {
      if (kw.trim().isEmpty) continue;
      final String cleanKw = kw.trim();
      String desc = '';
      String summary = '';
      String point = '';
      List<String> summaryLines = [];
      List<dynamic> pointByPoint = [];

      try {
        final urlSum = "${AppConfig.keywordSearchSummary}?keyword=${Uri.encodeComponent(cleanKw)}";
        final resSum = await AppHttpClient.get(
          Uri.parse(urlSum),
          ttl: const Duration(minutes: 15),
          timeout: const Duration(seconds: 8),
        );
        if (resSum.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(resSum.bodyBytes));
          if (decoded is Map) {
            desc = (decoded['description'] ?? '').toString().trim();
            summary = (decoded['summary'] ?? '').toString().trim();
            point = (decoded['point'] ?? '').toString().trim();
            if (decoded['summary_lines'] is List) {
              summaryLines = List<String>.from(
                (decoded['summary_lines'] as List).map((e) => e.toString()),
              );
            }
            if (decoded['point_by_point'] is List) {
              pointByPoint = List<dynamic>.from(decoded['point_by_point'] as List);
            }
          }
        }
      } catch (_) {}

      if (desc.isEmpty || desc.toLowerCase() == 'null') {
        try {
          final resDesc = await AppHttpClient.get(
            Uri.parse('${AppConfig.keywordDesc}${Uri.encodeComponent(cleanKw)}/'),
            ttl: const Duration(minutes: 15),
            timeout: const Duration(seconds: 6),
          );
          if (resDesc.statusCode == 200) {
            final d = jsonDecode(utf8.decode(resDesc.bodyBytes));
            if (d is Map && d['description'] != null) {
              desc = d['description'].toString().trim();
            } else if (d is List && d.isNotEmpty && d.first is Map) {
              desc = (d.first['description'] ?? '').toString().trim();
            }
          }
        } catch (_) {}
      }

      collected.add({
        'keyword': cleanKw,
        'description': desc,
        'summary': summary,
        'point': point,
        'summaryLines': summaryLines,
        'pointByPoint': pointByPoint,
      });
    }

    studyModeItems.assignAll(collected);
    isStudyModeLoading.value = false;
  }

  void togglePointByPointMode(bool enabled) => toggleShowPoint(enabled);

  Future<void> fetchPoints() async {
    final List<String> targets = selectedKeyword.value.isNotEmpty
        ? [selectedKeyword.value]
        : (keywordsList.isNotEmpty ? keywordsList.toList() : <String>[]);

    if (targets.isEmpty) {
      pointsList.clear();
      return;
    }

    isPointsLoading.value = true;
    final List<Map<String, String>> collected = [];

    for (final kw in targets) {
      if (kw.trim().isEmpty) continue;

      try {
        // Fetch from keyword-search-summary API (returns full self & child points in 1 request)
        final urlSum = "${AppConfig.keywordSearchSummary}?keyword=${Uri.encodeComponent(kw.trim())}&point_by_point=true";
        final resSum = await AppHttpClient.get(
          Uri.parse(urlSum),
          ttl: const Duration(minutes: 15),
          timeout: const Duration(seconds: 8),
        );
        if (resSum.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(resSum.bodyBytes));
          if (decoded is Map) {
            final selfPoint = (decoded['point'] ?? "").toString().trim();
            final selfKw = (decoded['keyword'] ?? kw).toString().trim();
            if (selfPoint.isNotEmpty && !collected.any((e) => e['keyword'] == selfKw)) {
              collected.insert(0, {'keyword': selfKw, 'point': selfPoint});
            }

            if (decoded['point_by_point'] is List) {
              for (var item in decoded['point_by_point']) {
                final k = (item['keyword'] ?? "").toString().trim();
                final p = (item['point'] ?? "").toString().trim();
                if (k.isNotEmpty && p.isNotEmpty && !collected.any((e) => e['keyword'] == k)) {
                  collected.add({'keyword': k, 'point': p});
                }
              }
            }
          }
        }
      } catch (_) {}

      // Fallback to masterKeywordPoints only if no points found
      if (collected.isEmpty) {
        try {
          final urlMaster = "${AppConfig.masterKeywordPoints}?keyword=${Uri.encodeComponent(kw.trim())}";
          final resMaster = await AppHttpClient.get(
            Uri.parse(urlMaster),
            ttl: const Duration(minutes: 15),
            timeout: const Duration(seconds: 5),
          );
          if (resMaster.statusCode == 200) {
            final decoded = jsonDecode(utf8.decode(resMaster.bodyBytes));
            if (decoded is Map && decoded['items'] is List) {
              for (var item in decoded['items']) {
                final k = (item['keyword'] ?? "").toString().trim();
                final p = (item['point'] ?? item['category'] ?? "").toString().trim();
                if (k.isNotEmpty && p.isNotEmpty && !collected.any((e) => e['keyword'] == k)) {
                  collected.add({'keyword': k, 'point': p});
                }
              }
            }
          }
        } catch (_) {}
      }
    }

    pointsList.assignAll(collected);
    isPointsLoading.value = false;
  }

  Future<void> fetchQuestions() async {
    if (keywordsList.isEmpty) {
      questions.clear();
      return;
    }

    isLoading.value = true;
    
    List<String> targetKeywords = selectedKeyword.value.isNotEmpty
        ? [selectedKeyword.value]
        : keywordsList.toList();

    try {
      final res = await AppHttpClient.postJson(
        Uri.parse(AppConfig.keywordMultipleCombinedSimilarWithKeyword),
        body: {"keywords": targetKeywords},
        cacheTtl: const Duration(minutes: 15),
      );

      if (res.statusCode == 200) {
        questions.value = jsonDecode(utf8.decode(res.bodyBytes));
      } else {
        questions.clear();
        Get.snackbar("Error", "Failed to load results (${res.statusCode})");
      }
    } catch (e) {
      questions.clear();
      Get.snackbar("Error", "Check your internet connection");
    } finally {
      isLoading.value = false;
    }
  }

  void onHashtagTap(String keyword) {
    String trimmed = keyword.trim();
    if (trimmed.isEmpty) return;
    
    if (!keywordsList.any((k) => k.toLowerCase() == trimmed.toLowerCase())) {
      keywordsList.add(trimmed);
    }
    selectedKeyword.value = trimmed;
    fetchQuestions();
  }

  void handleBack() {
    Get.back();
  }
}
