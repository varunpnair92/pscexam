import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'auth_controller.dart';
import 'study_controller.dart';
import 'test_controller.dart';
import 'story_controller.dart';
import 'home_controller.dart';
import 'exam_model.dart';
import 'syllabus_offline_store.dart';
import 'ad_controller.dart';

class DynamicMenuController extends GetxController {
  var items = [].obs;
  var stack = <dynamic>[].obs;
  var keys = <String>[].obs;
  
  var navStack = <String>[];
  var slideStack = <bool>[].obs;
  var orientationStack = <String>[].obs;
  var adStack = <Map<String, dynamic>>[];
  var shouldShowAd = false.obs;
  var adFormat = 'banner'.obs;
  var isSlideView = false.obs;
  var orientation = "".obs;
  String currentNav = "";
  String currentUrl = "";

  @override
  void onInit() {
    final args = Get.arguments ?? {};
    currentUrl = args['endpoint'] ?? "";
    String title = args['title'] ?? "Menu";
    final initialItems = args['items'];
    currentNav = args['parentNavigation'] ?? "";
    orientation.value = (args['orientation'] ?? "").toString().toLowerCase();

    if (Get.isRegistered<AdController>()) {
      final cfg = AdController.instance.resolveNodeAdConfig(
        explicitShow: args is Map && args.containsKey('shouldShowAd') && args['shouldShowAd'] != null
            ? (args['shouldShowAd'] == true)
            : null,
        explicitFormat: args is Map ? args['adFormat']?.toString() : null,
        title: title,
        nodeId: args is Map ? (int.tryParse((args['nodeId'] ?? args['id'] ?? 0).toString()) ?? 0) : 0,
      );
      shouldShowAd.value = cfg['show'] == true;
      adFormat.value = (cfg['format'] ?? 'banner').toString();
    }

    navStack.clear();
    navStack.add(currentNav);
    keys.clear();
    keys.add(title);

    if (currentUrl.isNotEmpty) {
      fetchData(currentUrl);
    } else if (initialItems != null) {
      items.value = HomeController.sortByAppOrder(List.from(initialItems));
    }
    super.onInit();
  }

  Future<void> fetchData(String url) async {
    try {
      final fullUrl = AppConfig.baseUrl + url;
      final res = await AppHttpClient.get(
        Uri.parse(fullUrl),
        ttl: const Duration(minutes: 5),
      );
      final data = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
      
      if (data is List) {
        items.value = HomeController.sortByAppOrder(data);
      } else if (data is Map) {
        // Automatically redirect to KeywordSummaryPage if the API returns a keyword summary response or missing parameter error
        bool isSummary = data.containsKey('type') && (data['type'] == 'parent' || data['type'] == 'child') || data.containsKey('summary');
        bool isSummaryError = data.containsKey('error') && data['error'].toString().toLowerCase().contains('keyword');
        
        if (isSummary || isSummaryError) {
          String kw = keys.isNotEmpty ? keys.last : "summary";
          Get.offNamed('/keywordSummary', arguments: {'keyword': kw});
          return;
        }

        if (data.containsKey('data') && data['data'] is List) {
          items.value = HomeController.sortByAppOrder(data['data']);
        } else if (data.containsKey('children') && data['children'] is List) {
          items.value = HomeController.sortByAppOrder(data['children']);
        } else {
          items.value = [];
        }
      } else {
        items.value = [];
      }
    } catch (e) {
     // print("DynamicMenuController fetch error: $e");
      items.value = [];
    }
  }

  String getTitle(dynamic item) {
    String name = (item["name"] ?? "").toString().trim();
    if (name.isNotEmpty) return name;
    if (item["keywords"] != null && item["keywords"].isNotEmpty) {
      return item["keywords"].last.toString();
    }
    if (item["keyword"] != null) {
      return item["keyword"].toString();
    }
    if (item["url"] != null) {
      return item["url"].toString().replaceAll("/", "");
    }
    return "Menu";
  }

  Future<void> onTileTap(dynamic item) async {
   // print("onTileTap tapped item: $item");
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
    final int itemNodeId = int.tryParse((item["id"] ?? 0).toString()) ?? 0;
    
   // print("navStr: '$navStr', urlStr: '$urlStr', title: '$title'");

    String decodedUrlStr = urlStr;
    try {
      decodedUrlStr = Uri.decodeFull(urlStr);
    } catch (_) {}
    final String navLowerEarly = navStr.toLowerCase();
    if (navLowerEarly == 'currentaffairs' ||
        navLowerEarly == '/currentaffairs' ||
        navLowerEarly == 'currentaffair' ||
        navLowerEarly == '/currentaffair' ||
        decodedUrlStr.toLowerCase().contains('keywords-by-category/കറന്റ്')) {
      Get.toNamed('/currentAffairs', arguments: AdController.applyNodeAdArgs(
        {'title': title.isNotEmpty ? title : 'ആനുകാലികം', 'nodeId': itemNodeId},
        item,
        parentShouldShow: shouldShowAd.value,
        parentFormat: adFormat.value,
      ));
      return;
    }

    // FORCE intercept if the url belongs to keyword summary (overrides bad 'navigation' config)
    if (urlStr.toLowerCase().contains('keyword-search-summary') || urlStr.toLowerCase().contains('keywordsummary')) {
      String kw = item["keyword"]?.toString() ?? title;
      if (item["keywords"] != null && (item["keywords"] as List).isNotEmpty) {
        kw = item["keywords"].last.toString();
      }
      Get.toNamed('/keywordSummary', arguments: AdController.applyNodeAdArgs(
        {'keyword': kw, 'title': title, 'offlineDownload': itemOffline, 'nodeId': itemNodeId},
        item,
        parentShouldShow: shouldShowAd.value,
        parentFormat: adFormat.value,
      ));
      return;
    }

    if (urlStr.toLowerCase().contains('keywordtimeline')) {
      String? kw = item["keyword"]?.toString();
      if (item["keywords"] != null && (item["keywords"] as List).isNotEmpty) {
        kw = (item["keywords"] as List).last.toString();
      }
      Map<String, dynamic> args = {'title': title, 'endpoint': urlStr, 'offlineDownload': itemOffline, 'nodeId': itemNodeId};
      if (kw != null && kw.trim().isNotEmpty && kw.trim().toLowerCase() != 'timeline') {
        args['keyword'] = kw.trim();
      }
      Get.toNamed('/timeline', arguments: AdController.applyNodeAdArgs(
        args,
        item,
        parentShouldShow: shouldShowAd.value,
        parentFormat: adFormat.value,
      ));
      return;
    }

    if (navStr.isNotEmpty) {
      if (navStr.toLowerCase().contains('timeline')) {
        String? kw = item["keyword"]?.toString();
        if (item["keywords"] != null && (item["keywords"] as List).isNotEmpty) {
          kw = (item["keywords"] as List).last.toString();
        }
        Map<String, dynamic> args = {'title': title, 'endpoint': urlStr, 'offlineDownload': itemOffline, 'nodeId': itemNodeId};
        if (kw != null && kw.trim().isNotEmpty && kw.trim().toLowerCase() != 'timeline') {
          args['keyword'] = kw.trim();
        }
        Get.toNamed('/timeline', arguments: AdController.applyNodeAdArgs(
          args,
          item,
          parentShouldShow: shouldShowAd.value,
          parentFormat: adFormat.value,
        ));
        return;
      }
      if (navStr == 'navigationSlide' || navStr == '/navigationSlide') {
        if (item["children"] is List) {
          AdController.propagateAdToChildren(item, item["children"], parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value);
        }
        Get.toNamed('/navigationSlide', arguments: AdController.applyNodeAdArgs({
          'items': item["children"],
          'endpoint': urlStr,
          'title': title,
        }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
        return;
      }

      if (navStr == 'searchParentNavigation' || navStr.toLowerCase() == 'searchparentnavigation') {
        Get.toNamed('/searchParentNavigation', arguments: AdController.applyNodeAdArgs({
          'keyword': item["keywords"] != null && item["keywords"].isNotEmpty ? item["keywords"].last : (item["keyword"] ?? title),
          'title': title,
          'offlineDownload': itemOffline,
          'nodeId': itemNodeId,
        }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
        return;
      }

      if (navStr == 'parentNavigation' || navStr.toLowerCase() == 'parentnavigation') {
        Get.toNamed('/parentNavigation', arguments: AdController.applyNodeAdArgs({
          'keyword': item["keywords"] != null && item["keywords"].isNotEmpty ? item["keywords"].last : (item["keyword"] ?? title),
          'title': title,
          'offlineDownload': itemOffline,
          'nodeId': itemNodeId,
        }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
        return;
      }

      final String navLower = navStr.toLowerCase();
      if (navLower == 'knowledgeflashcard' ||
          navLower == '/knowledgeflashcard' ||
          navLower == 'quickknowledgeflashcard' ||
          navLower == '/quickknowledgeflashcard') {
        Get.toNamed('/knowledgeFlashcard', arguments: AdController.applyNodeAdArgs(
          {'title': title, 'nodeId': itemNodeId},
          item,
          parentShouldShow: shouldShowAd.value,
          parentFormat: adFormat.value,
        ));
        return;
      }

      if (navLower == 'knowledgecapsule' || navLower == '/knowledgecapsule') {
        Get.toNamed('/knowledgeCapsule', arguments: AdController.applyNodeAdArgs(
          {'title': title, 'nodeId': itemNodeId},
          item,
          parentShouldShow: shouldShowAd.value,
          parentFormat: adFormat.value,
        ));
        return;
      }

      if (navLower == 'exambattle' || navLower == '/exambattle') {
        Get.toNamed('/exambattle', arguments: AdController.applyNodeAdArgs(
          {'title': title},
          item,
          parentShouldShow: shouldShowAd.value,
          parentFormat: adFormat.value,
        ));
        return;
      }

      if (navStr.toLowerCase() == 'masterkeyword' || navStr.toLowerCase() == '/masterkeyword') {
        String? kw;
        if (item["keywords"] != null && (item["keywords"] as List).isNotEmpty) {
          kw = (item["keywords"] as List).last.toString().trim();
        } else if (item["keyword"] != null && item["keyword"].toString().trim().isNotEmpty) {
          kw = item["keyword"].toString().trim();
        }
        Get.toNamed('/masterkeyword', arguments: AdController.applyNodeAdArgs({
          if (kw != null && kw.isNotEmpty) 'keyword': kw,
          'title': title,
        }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
        return;
      }

      if ((navStr == 'dynamicExamList' || navStr == 'examstorypage') && urlStr.isNotEmpty) {
        Get.toNamed('/$navStr', arguments: AdController.applyNodeAdArgs(
          {'endpoint': urlStr, 'title': title},
          item,
          parentShouldShow: shouldShowAd.value,
          parentFormat: adFormat.value,
        ));
        return;
      }

      if (navStr.toLowerCase() == 'examcreate' || navStr.toLowerCase() == '/examcreate') {
        String kw = item["keyword"]?.toString() ?? "";
        if (kw.isEmpty && item["keywords"] != null && (item["keywords"] as List).isNotEmpty) {
          kw = (item["keywords"] as List).last.toString();
        }
        Get.toNamed('/examcreate', arguments: AdController.applyNodeAdArgs({
          'endpoint': urlStr,
          'keyword': kw,
          'title': title,
        }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
        return;
      }

      if (navStr.toLowerCase().contains('keywordsummary') || navStr.toLowerCase() == 'summary') {
        String kw = item["keyword"]?.toString() ?? title;
        if (item["keywords"] != null && (item["keywords"] as List).isNotEmpty) {
          kw = item["keywords"].last.toString();
        }
        Get.toNamed('/keywordSummary', arguments: AdController.applyNodeAdArgs(
          {'keyword': kw, 'title': title, 'offlineDownload': itemOffline, 'nodeId': itemNodeId},
          item,
          parentShouldShow: shouldShowAd.value,
          parentFormat: adFormat.value,
        ));
        return;
      }

      String nav = navStr;
      if (!nav.startsWith('/')) nav = '/$nav';

      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }

      final String courseRoot = AuthController.instance.selectedCourseName.value.trim();
      final List<String> hPath = [
        if (courseRoot.isNotEmpty) courseRoot,
        for (final k in keys)
          if (k.trim().isNotEmpty && k.trim().toUpperCase() != 'STUDY') k.trim(),
        if (title.trim().isNotEmpty) title.trim(),
      ];
      Map<String, dynamic> routeArgs = {
        "keywords": keywords,
        "title": title,
        "endpoint": urlStr,
        "items": item["children"],
        "initialTab": 1,
        "rootKeyword": courseRoot,
        "hierarchyPath": hPath,
        "offlineDownload": itemOffline,
        "nodeId": itemNodeId,
      };
      if (item["id"] != null) {
        routeArgs["id"] = int.tryParse(item["id"].toString()) ?? 0;
      }

      if (nav == '/studyFull') Get.delete<StudyController>();
      if (nav == '/story') Get.delete<StoryController>();

      final bool isExamRoute = nav == '/exam' || nav == '/exams' || nav == '/examSplash' || nav == '/studyExam';
      AdController.applyNodeAdArgs(
        routeArgs,
        item,
        parentShouldShow: shouldShowAd.value,
        parentFormat: adFormat.value,
        triggerInterstitial: !isExamRoute,
      );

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
        int examId = routeArgs["id"] ?? 0;
        _fetchAndNavigateSplash(examId, item, title);
        return;
      }

      Get.toNamed(nav, arguments: routeArgs);
      return;
    }

    if (item["children"] != null && item["children"].isNotEmpty) {
      AdController.propagateAdToChildren(item, item["children"], parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value);
      adStack.add({'show': shouldShowAd.value, 'format': adFormat.value});
      if (Get.isRegistered<AdController>()) {
        final cfg = AdController.instance.resolveNodeAdConfig(
          item: item,
          explicitShow: shouldShowAd.value ? true : null,
          explicitFormat: adFormat.value,
          title: title,
          nodeId: itemNodeId,
        );
        shouldShowAd.value = cfg['show'] == true;
        adFormat.value = (cfg['format'] ?? 'banner').toString();
      }
      stack.add(items.toList());
      slideStack.add(isSlideView.value);
      orientationStack.add(orientation.value);
      items.value = item["children"];
      orientation.value = (item["orientation"] ?? "").toString().toLowerCase();
      keys.add(title);
      isSlideView.value = false;
      navStack.add(currentNav);
      return;
    }

    if (item["url"] != null && (item["url"].toString().toLowerCase().contains('keyword-search-summary') || item["url"].toString().toLowerCase().contains('keywordsummary'))) {
      String kw = item["keyword"]?.toString() ?? title;
      if (item["keywords"] != null && (item["keywords"] as List).isNotEmpty) {
        kw = item["keywords"].last.toString();
      }
      Get.toNamed('/keywordSummary', arguments: AdController.applyNodeAdArgs(
        {'keyword': kw, 'title': title, 'offlineDownload': itemOffline, 'nodeId': itemNodeId},
        item,
        parentShouldShow: shouldShowAd.value,
        parentFormat: adFormat.value,
      ));
      return;
    }

    if (item["url"] != null && item["url"] != "") {
      adStack.add({'show': shouldShowAd.value, 'format': adFormat.value});
      if (Get.isRegistered<AdController>()) {
        final cfg = AdController.instance.resolveNodeAdConfig(
          item: item,
          explicitShow: shouldShowAd.value ? true : null,
          explicitFormat: adFormat.value,
          title: title,
          nodeId: itemNodeId,
        );
        shouldShowAd.value = cfg['show'] == true;
        adFormat.value = (cfg['format'] ?? 'banner').toString();
      }
      stack.add(items.toList());
      keys.add(title);
      orientationStack.add(orientation.value);
      navStack.add(currentNav);
      if (item["navigation"] != null && item["navigation"].toString().trim().isNotEmpty) {
        currentNav = item["navigation"].toString().trim();
      }
      fetchData(item["url"]);
      return;
    }

    String targetNav = currentNav.isNotEmpty ? currentNav : '/studyFull';
    if (!targetNav.startsWith('/')) targetNav = '/$targetNav';

    List<String> keywords = [];
    if (item["keywords"] != null) {
      keywords = List<String>.from(item["keywords"]);
    } else if (item["keyword"] != null) {
      keywords = [item["keyword"].toString()];
    }

    final String courseRoot = AuthController.instance.selectedCourseName.value.trim();
    final List<String> hPath = [
      if (courseRoot.isNotEmpty) courseRoot,
      for (final k in keys)
        if (k.trim().isNotEmpty && k.trim().toUpperCase() != 'STUDY') k.trim(),
      if (title.trim().isNotEmpty) title.trim(),
    ];
    Map<String, dynamic> routeArgs = {
      "title": title,
      "keywords": keywords,
      "endpoint": item["url"] ?? "",
      "rootKeyword": courseRoot,
      "hierarchyPath": hPath,
      "offlineDownload": itemOffline,
      "nodeId": itemNodeId,
    };
    if (item["id"] != null) {
      routeArgs["id"] = int.tryParse(item["id"].toString()) ?? 0;
    }

    if (targetNav == '/exam' || targetNav == '/exams') {
      int examId = routeArgs["id"] ?? 0;
      await handleExamNavigation(item, examId);
      return; 
    }

    if (targetNav == '/studyFull') Get.delete<StudyController>();
    AdController.applyNodeAdArgs(
      routeArgs,
      item,
      parentShouldShow: shouldShowAd.value,
      parentFormat: adFormat.value,
      triggerInterstitial: targetNav != '/studyExam',
    );
    Get.toNamed(targetNav, arguments: routeArgs);
  }

  Future<void> handleExamNavigation(dynamic item, int examId) async {
    final auth = AuthController.instance;
    if (!auth.canAccess(item)) {
      auth.showPremiumAlert();
      return;
    }
    if (Get.isRegistered<AdController>() &&
        !await AdController.instance.ensureNodeUnlocked(item)) {
      return;
    }

    final TestController testController = Get.find<TestController>();
    bool isLocked = item["locked"] == true || item["locked"] == "true" || item["locked"] == 1;

    if (isLocked) {
      final userType = auth.userType.value.toLowerCase();
      if (userType != "trial" && userType != "paid") {
        Get.snackbar("Exam Locked", "This exam is currently locked", snackPosition: SnackPosition.BOTTOM);
        return;
      }
    }

    bool resume = await testController.hasProgressForExam(examId);
    if (resume) {
      Get.defaultDialog(
        title: "Resume Exam",
        middleText: "You have unfinished progress",
        textCancel: "Restart",
        textConfirm: "Resume",
        confirmTextColor: Colors.white,
        onConfirm: () async {
          Get.back();
          await testController.loadProgress(examId);
          Get.toNamed('/exam', arguments: {'id': examId});
        },
        onCancel: () async {
          Get.back();
          await testController.clearProgress(examId);
          await testController.loadQuestions(examId);
          Get.toNamed('/exam', arguments: {'id': examId});
        },
      );
    } else {
      await testController.loadQuestions(examId);
      Get.toNamed('/exam', arguments: {'id': examId});
    }
  }

  void goBack() {
    if (stack.isNotEmpty) {
      items.value = stack.removeLast();
      keys.removeLast();
      if (slideStack.isNotEmpty) isSlideView.value = slideStack.removeLast();
      if (orientationStack.isNotEmpty) orientation.value = orientationStack.removeLast();
      if (navStack.isNotEmpty) currentNav = navStack.removeLast();
      if (adStack.isNotEmpty) {
        final prevAd = adStack.removeLast();
        shouldShowAd.value = prevAd['show'] == true;
        adFormat.value = (prevAd['format'] ?? 'banner').toString();
      }
    } else {
      Get.back();
    }
  }

  Future<void> _fetchAndNavigateSplash(int examId, dynamic item, String fallbackTitle) async {
    Get.dialog(const Center(child: CircularProgressIndicator(color: Color(0xFF1B8A4E))), barrierDismissible: false);
    try {
      final auth = AuthController.instance;
      Uri uri = Uri.parse('${AppConfig.testExam}$examId/');
      if (auth.isLoggedIn.value && auth.userId.value > 0) {
        uri = uri.replace(queryParameters: {'userid': auth.userId.value.toString()});
      }
      final res = await AppHttpClient.get(
        uri,
        ttl: const Duration(minutes: 5),
      );
      if (res.statusCode == 200) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(
          await AppHttpClient.decodeJsonAsync(res.bodyBytes) as Map,
        );
        final exam = Exam.fromDetailJson(
          data,
          examId: examId,
          fallbackItem: item,
          fallbackTitle: fallbackTitle,
        );
        Get.back();
        Get.toNamed('/examSplash', arguments: {'exam': exam});
      } else {
        Get.back(); Get.snackbar("Notice", "Exam content not available");
      }
    } catch (_) {
      Get.back(); Get.snackbar("Error", "Network error loading exam");
    }
  }
}