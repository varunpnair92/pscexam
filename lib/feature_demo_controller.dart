import 'dart:convert';
import 'package:get/get.dart';
import 'api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_config.dart';
import 'feature_demo_model.dart';
import 'feature_demo_dialog.dart';

class FeatureDemoController extends GetxController {
  static FeatureDemoController get instance => Get.find<FeatureDemoController>();

  var demoItems = <FeatureDemoModel>[].obs;
  var isLoading = false.obs;
  var hasShownThisSession = false;

  @override
  void onInit() {
    super.onInit();
    fetchDemoNodes();
  }

  Future<void> fetchDemoNodes() async {
    try {
      isLoading.value = true;
      final res = await AppHttpClient.get(
        Uri.parse(AppConfig.demoNodes),
        ttl: const Duration(minutes: 10),
        timeout: const Duration(seconds: 8),
      );

      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is List) {
          demoItems.value = decoded.map((e) => FeatureDemoModel.fromJson(e)).toList();
        }
      }
    } catch (_) {
      // Silently catch error, fallback features will be provided or demo skipped
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> checkAndShowDemo({bool force = false}) async {
    if (!force && hasShownThisSession) return;

    // Check SharedPreferences if shown before (only show on very first app open)
    final prefs = await SharedPreferences.getInstance();
    const String firstTimeKey = "demo_shown_first_time_v1";
    final bool alreadyShown = prefs.getBool(firstTimeKey) ?? false;

    if (!force && alreadyShown) {
      hasShownThisSession = true;
      return;
    }

    if (demoItems.isEmpty) {
      await fetchDemoNodes();
    }

    if (demoItems.isNotEmpty) {
      hasShownThisSession = true;
      await prefs.setBool(firstTimeKey, true);

      // Delay slightly so the home page renders smoothly first
      await Future.delayed(const Duration(milliseconds: 1000));
      FeatureDemoDialog.show(demoItems);
    }
  }

  static void navigateFromDemo(FeatureDemoModel item) {
    Get.back(); // Dismiss demo dialog

    final nav = item.navigation.trim();
    final url = item.url.trim().toLowerCase();
    final title = item.name;
    final kw = item.demoQuery.isNotEmpty ? item.demoQuery : (item.keywords.isNotEmpty ? item.keywords.last : item.name);

    if (item.isTimeline || url.contains('keywordtimeline') || nav.toLowerCase().contains('timeline')) {
      final tKw = item.demoQuery.isNotEmpty && !item.demoQuery.toLowerCase().contains('timeline')
          ? item.demoQuery
          : 'കേരള സമരങ്ങൾ';
      Get.toNamed('/timeline', arguments: {
        'title': item.categoryTitle.isNotEmpty ? item.categoryTitle : title,
        'endpoint': item.url,
        'keyword': tKw,
      });
      return;
    }

    if (url.contains('keyword-search-summary') ||
        url.contains('keywordsummary') ||
        nav.toLowerCase().contains('keywordsummary')) {
      Get.toNamed('/keywordSummary', arguments: {'keyword': kw});
      return;
    }

    if (nav.toLowerCase() == 'exambattle' || nav.toLowerCase() == '/exambattle') {
      Get.toNamed('/exambattle');
      return;
    }

    if (nav == 'searchParentNavigation' || nav.toLowerCase() == 'searchparentnavigation') {
      Get.toNamed('/searchParentNavigation', arguments: {'keyword': kw, 'title': title});
      return;
    }

    if (nav == 'parentNavigation' || nav.toLowerCase() == 'parentnavigation') {
      Get.toNamed('/parentNavigation', arguments: {'keyword': kw, 'title': title});
      return;
    }

    if (nav.toLowerCase() == 'examcreate' ||
        nav.toLowerCase() == '/examcreate' ||
        item.isExamCreate ||
        url.contains('create-exam') ||
        (title.toLowerCase() == 'exam' && (url.contains('exam') || nav.contains('exam')))) {
      Get.toNamed('/examcreate', arguments: {'keyword': kw});
      return;
    }

    if (nav.toLowerCase() == 'studysearch' ||
        nav.toLowerCase() == '/studysearch' ||
        item.isStudySearch ||
        url.contains('studysearch')) {
      Get.toNamed('/studySearch', arguments: {'keyword': kw, 'title': title});
      return;
    }

    if (nav == 'navigationSlide' || nav == '/navigationSlide') {
      Get.toNamed('/navigationSlide', arguments: {'title': title, 'endpoint': item.url});
      return;
    }

    if (nav.toLowerCase() == 'todayinhistory' ||
        nav.toLowerCase() == '/todayinhistory' ||
        nav.toLowerCase() == 'today_in_history' ||
        nav.toLowerCase() == '/today_in_history') {
      Get.toNamed('/todayinhistory', arguments: {
        'title': title,
        'keyword': kw,
        'keywords': item.keywords,
      });
      return;
    }

    if (nav.isNotEmpty) {
      Get.toNamed('/$nav', arguments: {'keyword': kw, 'title': title, 'endpoint': item.url});
      return;
    }

    // Default fallback to keyword summary
    Get.toNamed('/keywordSummary', arguments: {'keyword': kw});
  }
}
