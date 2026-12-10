import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'timeline_model.dart';
import 'syllabus_offline_store.dart';

class TimelineController extends GetxController {
  var timelineYears = <TimelineYear>[].obs;
  var isLoading = false.obs;
  var currentKeyword = "".obs;
  var pageTitle = "Timeline".obs;
  var errorMessage = "".obs;
  var hasInitialKeyword = false.obs;
  var offlineDownloadEnabled = false.obs;
  var nodeId = 0.obs;

  final TextEditingController searchCtrl = TextEditingController();

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments ?? {};
    nodeId.value = int.tryParse((args['nodeId'] ?? args['id'] ?? 0).toString()) ?? 0;
    
    if (args['title'] != null && args['title'].toString().trim().isNotEmpty) {
      pageTitle.value = args['title'].toString().trim();
    }

    String initialKeyword = "";
    if (args['keyword'] != null && args['keyword'].toString().trim().isNotEmpty) {
      initialKeyword = args['keyword'].toString().trim();
    } else if (args['keywords'] != null && args['keywords'] is List && (args['keywords'] as List).isNotEmpty) {
      initialKeyword = (args['keywords'] as List).last.toString().trim();
    }

    final lower = initialKeyword.toLowerCase();
    if (initialKeyword.isNotEmpty &&
        lower != 'timeline' &&
        lower != '/timeline' &&
        lower != 'timelinenavigation' &&
        lower != 'timeline navigation') {
      hasInitialKeyword.value = true;
      searchCtrl.text = initialKeyword;
      currentKeyword.value = initialKeyword;
      offlineDownloadEnabled.value = SectionOfflineStore.isNodeOfflineEnabled(
        explicitFlag: args.containsKey('offlineDownload') && args['offlineDownload'] != null
            ? (args['offlineDownload'] == true)
            : null,
        title: pageTitle.value,
        keywords: [initialKeyword],
        nodeId: nodeId.value,
      );
      fetchTimeline(initialKeyword);
    } else {
      hasInitialKeyword.value = false;
      searchCtrl.clear();
      currentKeyword.value = "";
      timelineYears.clear();
      errorMessage.value = "";
      offlineDownloadEnabled.value = SectionOfflineStore.isNodeOfflineEnabled(
        explicitFlag: args.containsKey('offlineDownload') && args['offlineDownload'] != null
            ? (args['offlineDownload'] == true)
            : null,
        title: pageTitle.value,
        nodeId: nodeId.value,
      );
    }
  }

  Future<void> fetchTimeline(String keyword) async {
    final cleanKeyword = keyword.trim();
    if (cleanKeyword.isEmpty) return;

    isLoading.value = true;
    errorMessage.value = "";
    timelineYears.clear();

    try {
      final encodedKeyword = Uri.encodeComponent(cleanKeyword);
      final url = "${AppConfig.keywordTimeline}$encodedKeyword/";
      
      final res = await AppHttpClient.get(
        Uri.parse(url),
        ttl: const Duration(minutes: 15),
      );

      if (res.statusCode == 200) {
        final data = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
        List<TimelineYear> parsed = [];

        if (data is List) {
          parsed = data
              .map((e) => TimelineYear.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        } else if (data is Map) {
          if (data['timeline'] != null && data['timeline'] is List) {
            parsed = (data['timeline'] as List)
                .map((e) => TimelineYear.fromJson(Map<String, dynamic>.from(e)))
                .toList();
          } else if (data['data'] != null && data['data'] is List) {
            parsed = (data['data'] as List)
                .map((e) => TimelineYear.fromJson(Map<String, dynamic>.from(e)))
                .toList();
          }
        }

        timelineYears.assignAll(parsed);
        currentKeyword.value = cleanKeyword;

        if (parsed.isEmpty) {
          errorMessage.value = "No timeline events found for '$cleanKeyword'.";
        }
      } else {
        final offlineList = await SectionOfflineStore.findTimeline(cleanKeyword);
        if (offlineList != null && offlineList.isNotEmpty) {
          timelineYears.assignAll(
            offlineList.map((e) => TimelineYear.fromJson(Map<String, dynamic>.from(e))).toList(),
          );
          currentKeyword.value = cleanKeyword;
        } else {
          errorMessage.value = "Failed to load timeline (Status: ${res.statusCode}).";
        }
      }
    } catch (e) {
      final offlineList = await SectionOfflineStore.findTimeline(cleanKeyword);
      if (offlineList != null && offlineList.isNotEmpty) {
        timelineYears.assignAll(
          offlineList.map((e) => TimelineYear.fromJson(Map<String, dynamic>.from(e))).toList(),
        );
        currentKeyword.value = cleanKeyword;
      } else {
        errorMessage.value = "Network error loading timeline.";
      }
    } finally {
      isLoading.value = false;
    }
  }

  void onSearchSubmit(String query) {
    if (query.trim().isNotEmpty) {
      fetchTimeline(query);
    }
  }

  void clearSearch() {
    searchCtrl.clear();
    currentKeyword.value = "";
    timelineYears.clear();
    errorMessage.value = "";
  }

  @override
  void onClose() {
    searchCtrl.dispose();
    super.onClose();
  }
}
