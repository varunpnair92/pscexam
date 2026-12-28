import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'exam_keyword_filter.dart';
import 'syllabus_offline_store.dart';

class KeywordSearchController extends GetxController {
  var isLoading = false.obs;
  var questions = [].obs;
  var offlineDownloadEnabled = false.obs;
  var nodeId = 0.obs;
  
  // ─── History & Keywords Management ───
  var searchHistory = <String>[].obs;
  var keywordsList = <String>[].obs;
  var selectedKeyword = "".obs; // empty string = combined mode (all keywords)

  // ─── Associated Keywords & Topic Summary (Shown in Default Search Results) ───
  var associatedKeywords = <Map<String, dynamic>>[].obs;
  var isAssociatedLoading = false.obs;
  var searchNoteDescription = "".obs;
  var searchNoteSummary = "".obs;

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
    nodeId.value = (args is Map) ? (int.tryParse((args['nodeId'] ?? args['id'] ?? 0).toString()) ?? 0) : 0;
    offlineDownloadEnabled.value = SectionOfflineStore.isNodeOfflineEnabled(
      explicitFlag: (args is Map && args.containsKey('offlineDownload') && args['offlineDownload'] != null)
          ? (args['offlineDownload'] == true)
          : null,
      title: (args is Map && args['title'] != null) ? args['title'].toString() : 'Keyword Search',
      keywords: (args is Map && args['keyword'] != null) ? [args['keyword'].toString()] : const <String>[],
      nodeId: nodeId.value,
    );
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
    fetchAssociatedKeywords();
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
    fetchAssociatedKeywords();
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
    fetchAssociatedKeywords();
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

  Future<void> fetchAssociatedKeywords() async {
    final List<String> targets = selectedKeyword.value.isNotEmpty
        ? [selectedKeyword.value]
        : (keywordsList.isNotEmpty ? [keywordsList.last] : <String>[]);

    if (targets.isEmpty) {
      associatedKeywords.clear();
      searchNoteDescription.value = "";
      searchNoteSummary.value = "";
      return;
    }

    isAssociatedLoading.value = true;
    try {
      final List<Map<String, dynamic>> mergedChildren = [];
      final Set<String> seenChildKeys = {};
      String firstDesc = "";
      String firstSummary = "";

      for (final rawTarget in targets) {
        final cleanKw = rawTarget.trim();
        if (cleanKw.isEmpty) continue;

        dynamic decoded;
        try {
          final urlSum = "${AppConfig.keywordSearchSummary}?keyword=${Uri.encodeComponent(cleanKw)}";
          final resSum = await AppHttpClient.get(
            Uri.parse(urlSum),
            ttl: const Duration(minutes: 15),
            timeout: const Duration(seconds: 8),
          );
          if (resSum.statusCode == 200) {
            decoded = await AppHttpClient.decodeJsonAsync(resSum.bodyBytes);
          }
        } catch (_) {}

        decoded ??= await SectionOfflineStore.findSearchSummary(cleanKw);

        if (decoded is Map) {
          final d = (decoded['description'] ?? '').toString().trim();
          final s = (decoded['summary'] ?? '').toString().trim();
          if (firstDesc.isEmpty && d.isNotEmpty && d.toLowerCase() != 'null') {
            firstDesc = d;
          }
          if (firstSummary.isEmpty && s.isNotEmpty && s.toLowerCase() != 'null') {
            firstSummary = s;
          }
          final extracted = extractAssociatedKeywords(decoded['children']);
          for (final item in extracted) {
            final k = (item['keyword'] ?? '').toString().toLowerCase();
            if (k.isNotEmpty && seenChildKeys.add(k)) {
              mergedChildren.add(item);
            }
          }
        }
      }

      associatedKeywords.assignAll(mergedChildren);
      searchNoteDescription.value = firstDesc;
      searchNoteSummary.value = firstSummary;
    } finally {
      isAssociatedLoading.value = false;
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
    final cleanTargets = targets.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final List<Map<String, dynamic>?> parallelResults = await Future.wait<Map<String, dynamic>?>(
      cleanTargets.map((cleanKw) async {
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
            final decoded = await AppHttpClient.decodeJsonAsync(resSum.bodyBytes);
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
          final offSum = await SectionOfflineStore.findSearchSummary(cleanKw);
          if (offSum != null) {
            desc = (offSum['description'] ?? '').toString().trim();
            if (summary.isEmpty) summary = (offSum['summary'] ?? '').toString().trim();
            if (point.isEmpty) point = (offSum['point'] ?? '').toString().trim();
            if (summaryLines.isEmpty && offSum['summary_lines'] is List) {
              summaryLines = List<String>.from((offSum['summary_lines'] as List).map((e) => e.toString()));
            }
            if (pointByPoint.isEmpty && offSum['point_by_point'] is List) {
              pointByPoint = List<dynamic>.from(offSum['point_by_point'] as List);
            }
          }
        }

        if (desc.isEmpty || desc.toLowerCase() == 'null') {
          try {
            final resDesc = await AppHttpClient.get(
              Uri.parse('${AppConfig.keywordDesc}${Uri.encodeComponent(cleanKw)}/'),
              ttl: const Duration(minutes: 15),
              timeout: const Duration(seconds: 6),
            );
            if (resDesc.statusCode == 200) {
              final d = await AppHttpClient.decodeJsonAsync(resDesc.bodyBytes);
              if (d is Map && d['description'] != null) {
                desc = d['description'].toString().trim();
              } else if (d is List && d.isNotEmpty && d.first is Map) {
                desc = (d.first['description'] ?? '').toString().trim();
              }
            }
          } catch (_) {}
        }

        return {
          'keyword': cleanKw,
          'description': desc,
          'summary': summary,
          'point': point,
          'summaryLines': summaryLines,
          'pointByPoint': pointByPoint,
        };
      }),
    );

    final collected = parallelResults.whereType<Map<String, dynamic>>().toList();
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
    final cleanTargets = targets.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    final List<List<Map<String, String>>> perKeywordChunks = await Future.wait(
      cleanTargets.map((cleanKw) async {
        final List<Map<String, String>> chunk = [];
        try {
          final urlSum = "${AppConfig.keywordSearchSummary}?keyword=${Uri.encodeComponent(cleanKw)}&point_by_point=true";
          final resSum = await AppHttpClient.get(
            Uri.parse(urlSum),
            ttl: const Duration(minutes: 15),
            timeout: const Duration(seconds: 8),
          );
          if (resSum.statusCode == 200) {
            final decoded = await AppHttpClient.decodeJsonAsync(resSum.bodyBytes);
            if (decoded is Map) {
              final selfPoint = (decoded['point'] ?? "").toString().trim();
              final selfKw = (decoded['keyword'] ?? cleanKw).toString().trim();
              if (selfPoint.isNotEmpty) {
                chunk.add({'keyword': selfKw, 'point': selfPoint});
              }

              if (decoded['point_by_point'] is List) {
                for (var item in decoded['point_by_point']) {
                  final k = (item['keyword'] ?? "").toString().trim();
                  final p = (item['point'] ?? "").toString().trim();
                  if (k.isNotEmpty && p.isNotEmpty && !isExamMappedKeyword(k)) {
                    chunk.add({'keyword': k, 'point': p});
                  }
                }
              }
            }
          }
        } catch (_) {}

        if (chunk.isEmpty) {
          try {
            final urlMaster = "${AppConfig.masterKeywordPoints}?keyword=${Uri.encodeComponent(cleanKw)}";
            final resMaster = await AppHttpClient.get(
              Uri.parse(urlMaster),
              ttl: const Duration(minutes: 15),
              timeout: const Duration(seconds: 5),
            );
            if (resMaster.statusCode == 200) {
              final decoded = await AppHttpClient.decodeJsonAsync(resMaster.bodyBytes);
              if (decoded is Map && decoded['items'] is List) {
                for (var item in decoded['items']) {
                  final k = (item['keyword'] ?? "").toString().trim();
                  final p = (item['point'] ?? item['category'] ?? "").toString().trim();
                  if (k.isNotEmpty && p.isNotEmpty && !isExamMappedKeyword(k)) {
                    chunk.add({'keyword': k, 'point': p});
                  }
                }
              }
            }
          } catch (_) {}
        }
        return chunk;
      }),
    );

    final List<Map<String, String>> collected = [];
    final Set<String> seenKeys = {};
    for (final chunk in perKeywordChunks) {
      for (final row in chunk) {
        final k = row['keyword'] ?? '';
        if (k.isNotEmpty && !seenKeys.contains(k)) {
          seenKeys.add(k);
          collected.add(row);
        }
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
        final decoded = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
        questions.value = decoded is List ? sanitizeSearchQuestions(decoded) : [];
      } else {
        final offQs = await SectionOfflineStore.findSearchQuestions(targetKeywords);
        if (offQs != null && offQs.isNotEmpty) {
          questions.value = sanitizeSearchQuestions(offQs);
        } else {
          questions.clear();
          Get.snackbar("Error", "Failed to load results (${res.statusCode})");
        }
      }
    } catch (e) {
      final offQs = await SectionOfflineStore.findSearchQuestions(targetKeywords);
      if (offQs != null && offQs.isNotEmpty) {
        questions.value = sanitizeSearchQuestions(offQs);
      } else {
        questions.clear();
        Get.snackbar("Error", "Check your internet connection");
      }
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
    fetchAssociatedKeywords();
    if (showPoint.value) {
      fetchPoints();
    }
    if (showStudyMode.value) {
      fetchStudyModeData();
    }
  }

  void handleBack() {
    Get.back();
  }
}
