import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'auth_controller.dart';
import 'study_controller.dart';
import 'story_controller.dart';
import 'home_controller.dart';
import 'ad_controller.dart';
import 'exam_model.dart';
import 'syllabus_offline_store.dart';

class NavigationSlideController extends GetxController {
  var items = [].obs;
  var isLoading = false.obs;
  var currentPage = 0.obs;

  String currentUrl = "";
  String currentNav = "";

  @override
  void onInit() {
    final args = Get.arguments ?? {};
    currentUrl = args['endpoint'] ?? "";
    currentNav = args['parentNavigation'] ?? "";
    final initialItems = args['items'];

    if (currentUrl.isNotEmpty) {
      fetchData(currentUrl);
    } else if (initialItems != null) {
      items.assignAll(initialItems);
    }

    super.onInit();
  }

  Future<void> fetchData(String url) async {
    try {
      isLoading(true);
      final fullUrl = AppConfig.baseUrl + url;
      final res = await AppHttpClient.get(
        Uri.parse(fullUrl),
        ttl: const Duration(minutes: 5),
      );
      if (res.statusCode == 200) {
        final data = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
        items.assignAll(data is List ? data : [data]);
      }
    } catch (e) {
      debugPrint("Error fetching nav items: $e");
    } finally {
      isLoading(false);
    }
  }

  String getTitle(dynamic item) {
    String name = (item["name"] ?? "").toString().trim();
    if (name.isNotEmpty) return name;
    if (item["keyword"] != null) return item["keyword"].toString();
    return "Menu";
  }

  String getImageUrl(dynamic item) {
    if (item["image_url"] != null && item["image_url"].toString().isNotEmpty) {
      return item["image_url"];
    }
    if (item["image"] != null && item["image"].toString().isNotEmpty) {
      return item["image"];
    }
    return "";
  }

  Future<void> onNodeTap(dynamic item) async {
    final auth = AuthController.instance;
    if (!auth.canAccess(item)) {
      auth.showPremiumAlert();
      return;
    }
    if (Get.isRegistered<AdController>() &&
        !await AdController.instance.ensureNodeUnlocked(item)) {
      return;
    }

    final String title = getTitle(item);
    final String navStr = item["navigation"]?.toString().trim() ?? '';
    final String urlStr = item["url"]?.toString().trim() ?? '';
    final bool parentOffline =
        Get.arguments is Map && Get.arguments['offlineDownload'] == true;
    final bool itemOffline = parentOffline ||
        SectionOfflineStore.isNodeOfflineEnabled(item: item, title: title);

    if (navStr.toLowerCase().contains('timeline') || urlStr.toLowerCase().contains('keywordtimeline')) {
      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }
      Map<String, dynamic> args = {'title': title, 'endpoint': urlStr};
      if (keywords.isNotEmpty) {
        String kw = keywords.last.trim();
        if (kw.toLowerCase() != 'timeline' && kw.toLowerCase() != '/timeline') {
          args['keyword'] = kw;
        }
      }
      Get.toNamed('/timeline', arguments: args);
      return;
    }

    // 1. Children -> Open another NavigationSlide or DynamicMenu
    if (item["children"] != null && item["children"].isNotEmpty) {
      Get.toNamed('/navigationSlide', arguments: {
        'items': item["children"],
        'title': title,
        'parentNavigation': navStr.isNotEmpty ? navStr : currentNav,
      }, preventDuplicates: false);
      return;
    }

    final String navLower = navStr.toLowerCase();
    if (navLower == 'knowledgeflashcard' ||
        navLower == '/knowledgeflashcard' ||
        navLower == 'quickknowledgeflashcard' ||
        navLower == '/quickknowledgeflashcard') {
      Get.toNamed('/knowledgeFlashcard', arguments: {'title': title});
      return;
    }

    if (navLower == 'knowledgecapsule' || navLower == '/knowledgecapsule') {
      Get.toNamed('/knowledgeCapsule', arguments: {'title': title});
      return;
    }

    // 2. URL -> Push to a new view or list
    if (navStr.toLowerCase() == 'exambattle' || navStr.toLowerCase() == '/exambattle') {
      Get.toNamed('/exambattle');
      return;
    }

    if (urlStr.isNotEmpty && (navStr == 'dynamicExamList' || navStr == 'examstorypage')) {
      Get.toNamed('/$navStr', arguments: {'endpoint': urlStr, 'title': title});
      return;
    }

    if (navStr.toLowerCase() == 'examcreate' || navStr.toLowerCase() == '/examcreate') {
      String kw = item["keyword"]?.toString() ?? "";
      if (kw.isEmpty && item["keywords"] != null && (item["keywords"] as List).isNotEmpty) {
        kw = (item["keywords"] as List).last.toString();
      }
      Get.toNamed('/examcreate', arguments: {
        'endpoint': urlStr,
        'keyword': kw,
        'title': title,
      });
      return;
    }

    // 3. Specific Routing
    if (navStr.isNotEmpty) {
      String nav = navStr.startsWith('/') ? navStr : '/$navStr';
      
      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }

      final String courseRoot = AuthController.instance.selectedCourseName.value.trim();
      Map<String, dynamic> routeArgs = {
        "keywords": keywords,
        "title": title,
        "endpoint": urlStr,
        "id": int.tryParse(item["id"]?.toString() ?? "0") ?? 0,
        "offlineDownload": itemOffline,
        "nodeId": int.tryParse(item["id"]?.toString() ?? "0") ?? 0,
        "rootKeyword": courseRoot,
        "hierarchyPath": [
          if (courseRoot.isNotEmpty) courseRoot,
          if (title.trim().isNotEmpty) title.trim(),
        ],
      };

      if (nav.toLowerCase() == '/syllabusstudy') {
        Get.toNamed('/syllabusstudy', arguments: routeArgs);
        return;
      }

      if (nav.toLowerCase() == '/todayinhistory' ||
          nav.toLowerCase() == '/today_in_history') {
        Get.toNamed('/todayinhistory', arguments: routeArgs);
        return;
      }

      if (nav.toLowerCase() == '/quickcheck') {
        routeArgs['node'] = item;
        routeArgs['exam_id'] = HomeController.resolveNodeExamId(item);
        Get.toNamed('/quickcheck', arguments: routeArgs);
        return;
      }

      if (nav == '/examSplash') {
        _fetchAndNavigateSplash(routeArgs["id"], item, title);
        return;
      }

      if (nav == '/studyFull') Get.delete<StudyController>();
      if (nav == '/story') Get.delete<StoryController>();

      Get.toNamed(nav, arguments: routeArgs);
      return;
    }

    // 4. Fallback Leaf Node
    String targetNav = currentNav.isNotEmpty ? currentNav : '/studyFull';
    if (!targetNav.startsWith('/')) targetNav = '/$targetNav';

    List<String> keywords = [];
    if (item["keyword"] != null) keywords = [item["keyword"].toString()];

    Get.toNamed(targetNav, arguments: {
      "title": title,
      "keywords": keywords,
      "endpoint": urlStr,
      "id": int.tryParse(item["id"]?.toString() ?? "0") ?? 0,
    });
  }

  Future<void> _fetchAndNavigateSplash(int examId, dynamic item, String fallbackTitle) async {
    Get.dialog(const Center(child: CircularProgressIndicator(color: Color(0xFF1B8A4E))), barrierDismissible: false);
    try {
      final res = await AppHttpClient.get(
        Uri.parse('${AppConfig.testExam}$examId/'),
        ttl: const Duration(minutes: 5),
      );
      if (res.statusCode == 200) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(
          await AppHttpClient.decodeJsonAsync(res.bodyBytes) as Map,
        );
        final exam = Exam(
          id: examId,
          category: data["category"]?.toString() ?? item["category"]?.toString() ?? "Exam",
          specialization: data["specialization"]?.toString() ?? fallbackTitle,
          locked: item["locked"] == true || item["locked"] == "true" || item["locked"] == 1,
          totalQuestions: data["questions"]?.length ?? 50,
          accessType: item["access_type"]?.toString() ?? "free",
        );
        Get.back();
        Get.toNamed('/examSplash', arguments: {'exam': exam});
      } else {
        Get.back();
        Get.snackbar("Notice", "Exam not available");
      }
    } catch (_) {
      Get.back();
      Get.snackbar("Error", "Network error");
    }
  }
}
