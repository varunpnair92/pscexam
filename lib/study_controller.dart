import 'package:get/get.dart';
import 'api_client.dart';
import 'auth_controller.dart';
import 'app_config.dart';
import 'home_controller.dart';
import 'test_controller.dart';
import 'tree_service.dart'; // 🔥 Import TreeService
import 'syllabus_offline_store.dart';
import 'ad_controller.dart';

class StudyController extends GetxController {
  /// FULL TREE
  var fullTree = [].obs;

  /// CURRENT LEVEL
  var items = [].obs;

  /// BREADCRUMB
  var keys = <String>[].obs;
  var rootKeyword = "".obs;
  var activeHierarchyPath = <String>[].obs;
  var searchQuery = "".obs;

  List<dynamic> get displayedItems {
    if (searchQuery.value.isEmpty) return items;
    return items
        .where(
          (e) => (e["name"] ?? "").toString().toLowerCase().contains(
            searchQuery.value.toLowerCase(),
          ),
        )
        .toList();
  }

  /// BACK STACK
  var stack = <dynamic>[].obs;

  var questions = [].obs;
  var description = "".obs;
  var summary = "".obs;
  var summaryLines = <String>[].obs;
  var pointByPointList = <dynamic>[].obs;
  var point = "".obs;
  var isNoteLoading = false.obs;

  /// 🔥 NEW
  var descriptionPages = <String>[].obs;
  var currentPage = 0.obs;

  var showQuestions = false.obs;

  var examIndex = 0.obs;
  var examAnswers = <int, String>{}.obs;

  var isDirectLoad = false.obs;
  var initialTab = 0.obs;
  var isLoading = true.obs;
  var offlineDownloadEnabled = false.obs;
  var currentNodeId = 0.obs;
  var shouldShowAd = false.obs;
  var adFormat = 'banner'.obs;
  var adStack = <Map<String, dynamic>>[];

  @override
  void onInit() {
    super.onInit();

    // 🔄 RE-FETCH ON COURSE CHANGE
    ever(AuthController.instance.selectedCourseName, (_) {
      fetchTree();
      stack.clear();
      keys.clear();
      showQuestions.value = false;
    });

    final args = Get.arguments;
    if (args != null && (args["keywords"] != null || args["title"] != null)) {
      isDirectLoad.value = true;
      loadArguments(args);
    } else {
      fetchTree();
    }
  }

  List<String> _buildHierarchyPath({String? extraLeaf}) {
    final List<String> path = [];
    void addStep(String raw) {
      final clean = raw.trim();
      if (clean.isEmpty || clean.toUpperCase() == 'STUDY') return;
      if (path.isEmpty || path.last.toLowerCase() != clean.toLowerCase()) {
        path.add(clean);
      }
    }

    final rk = rootKeyword.value.trim().isNotEmpty
        ? rootKeyword.value.trim()
        : AuthController.instance.selectedCourseName.value.trim();
    if (rk.isNotEmpty) addStep(rk);
    for (final k in keys) {
      addStep(k);
    }
    if (extraLeaf != null) {
      addStep(extraLeaf);
    }
    return path;
  }

  void loadArguments(dynamic args) {
    if (args == null) return;

    final String title = args["title"] ?? "Study";
    List<String> kws = [];

    if (args["keywords"] != null) {
      kws = List<String>.from(args["keywords"]);
    } else {
      kws = [title];
    }

    final String argRoot = (args["rootKeyword"] ?? "").toString().trim();
    rootKeyword.value = argRoot.isNotEmpty
        ? argRoot
        : AuthController.instance.selectedCourseName.value.trim();

    final List<String> argPath = [];
    if (args["hierarchyPath"] is List) {
      for (final p in (args["hierarchyPath"] as List)) {
        final s = p.toString().trim();
        if (s.isNotEmpty && s.toUpperCase() != 'STUDY') {
          if (argPath.isEmpty || argPath.last.toLowerCase() != s.toLowerCase()) {
            argPath.add(s);
          }
        }
      }
    }
    if (argPath.isEmpty) {
      if (rootKeyword.value.isNotEmpty) argPath.add(rootKeyword.value);
      final cleanTitle = title.trim();
      if (cleanTitle.isNotEmpty &&
          (argPath.isEmpty || argPath.last.toLowerCase() != cleanTitle.toLowerCase())) {
        argPath.add(cleanTitle);
      }
    }
    activeHierarchyPath.assignAll(argPath);

    keys.clear();
    keys.add(title);
    currentNodeId.value = int.tryParse((args["nodeId"] ?? args["id"] ?? 0).toString()) ?? 0;
    offlineDownloadEnabled.value = SectionOfflineStore.isNodeOfflineEnabled(
      explicitFlag: args.containsKey("offlineDownload") && args["offlineDownload"] != null
          ? (args["offlineDownload"] == true)
          : null,
      title: title,
      keywords: kws,
      nodeId: currentNodeId.value,
    );
    if (Get.isRegistered<AdController>()) {
      final adCfg = AdController.instance.resolveNodeAdConfig(
        explicitShow: args.containsKey("shouldShowAd") && args["shouldShowAd"] != null
            ? (args["shouldShowAd"] == true)
            : null,
        explicitFormat: args["adFormat"]?.toString(),
        title: title,
        keywords: kws,
        nodeId: currentNodeId.value,
      );
      shouldShowAd.value = adCfg['show'] == true;
      adFormat.value = (adCfg['format'] ?? 'banner').toString();
    }
    if (args["initialTab"] != null) {
      initialTab.value = int.tryParse(args["initialTab"].toString()) ?? 0;
    } else {
      initialTab.value = 1;
    }
    showQuestions.value = true;
    fetchQuestionsByKeyword(
      kws,
      rootKw: rootKeyword.value,
      hierarchyPath: activeHierarchyPath.toList(),
    );

    final String noteKw = (args["noteKeyword"] ?? "").toString().trim();
    if (noteKw.isNotEmpty) {
      fetchKeywordDescription(
        noteKw,
        rootKw: rootKeyword.value,
        hierarchyPath: activeHierarchyPath.toList(),
      );
    } else if (kws.isNotEmpty) {
      fetchKeywordDescription(
        kws.last,
        rootKw: rootKeyword.value,
        hierarchyPath: activeHierarchyPath.toList(),
      );
    } else {
      fetchKeywordDescription(
        title,
        rootKw: rootKeyword.value,
        hierarchyPath: activeHierarchyPath.toList(),
      );
    }
  }

  /// 🔥 SPLIT DESCRIPTION INTO PAGES (OR SINGLE UNIFIED VIEW IF SUITABLE)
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

    // If description fits comfortably in one page, keep it unified for Smart Card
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

  /// Recursively searches for a real STUDY container node.
  /// Prefers exact name "STUDY" with non-empty children so leaf nodes like "MasterStudy" are skipped.
  Map<String, dynamic>? _findStudyNode(List list) {
    Map<String, dynamic>? containsWithChildren;
    Map<String, dynamic>? exactEmpty;

    void walk(List nodes) {
      for (final item in nodes) {
        if (item is! Map) continue;
        final String upper = (item['name'] ?? '').toString().trim().toUpperCase();
        final bool hasChildren = item['children'] is List && (item['children'] as List).isNotEmpty;

        if (upper == 'STUDY' && hasChildren) {
          containsWithChildren ??= Map<String, dynamic>.from(item);
          if ((containsWithChildren!['name'] ?? '').toString().trim().toUpperCase() != 'STUDY') {
            containsWithChildren = Map<String, dynamic>.from(item);
          }
          return;
        }
        if (upper == 'STUDY' && !hasChildren) {
          exactEmpty ??= Map<String, dynamic>.from(item);
        } else if (upper.contains('STUDY') && hasChildren) {
          containsWithChildren ??= Map<String, dynamic>.from(item);
        }

        if (item['children'] is List && (item['children'] as List).isNotEmpty) {
          walk(item['children'] as List);
        }
      }
    }

    // First pass: exact "STUDY" with children
    Map<String, dynamic>? findExactWithChildren(List nodes) {
      for (final item in nodes) {
        if (item is! Map) continue;
        final String upper = (item['name'] ?? '').toString().trim().toUpperCase();
        final bool hasChildren = item['children'] is List && (item['children'] as List).isNotEmpty;
        if (upper == 'STUDY' && hasChildren) {
          return Map<String, dynamic>.from(item);
        }
        if (hasChildren) {
          final found = findExactWithChildren(item['children'] as List);
          if (found != null) return found;
        }
      }
      return null;
    }

    final exact = findExactWithChildren(list);
    if (exact != null) return exact;

    walk(list);
    return containsWithChildren ?? exactEmpty;
  }

  /// LOAD TREE
  Future<void> fetchTree({bool force = false}) async {
    isLoading.value = true;
    try {
      await TreeService.instance.fetchTree(force: force);
      final data = TreeService.instance.fullTree;

      fullTree.value = data;

      // 🎯 DYNAMIC ENTRY POINT
      final auth = AuthController.instance;
      final String selectedName = auth.selectedCourseName.value;
      
      var rootNode = data.firstWhere(
        (e) => e["name"] == selectedName,
        orElse: () => null,
      );

      // Fallback to LDC if selected course not found in tree
      if (rootNode == null && selectedName != "LDC") {
         rootNode = data.firstWhere(
          (e) => e["name"] == "LDC",
          orElse: () => null,
        );
      }

      Map<String, dynamic>? studyNode;

      if (rootNode != null && rootNode["children"] is List) {
        // 1. Look for "STUDY" strictly inside the selected course's hierarchy
        // (never pull another course's STUDY node like LGS -> GK into LDC).
        studyNode = _findStudyNode(rootNode["children"] as List);
      } else if (rootNode == null) {
        // 2. Global search only if the selected course node wasn't found at root level
        studyNode = _findStudyNode(data);
      }

      List<dynamic> children = [];
      String topTitle = "Study";

      if (studyNode != null) {
        children = HomeController.sortByAppOrder(List<dynamic>.from(studyNode["children"] ?? []));
        topTitle = (studyNode["name"] ?? "Study").toString();
      }

      final parentAccess = (studyNode ?? rootNode)?['access_type'] ??
          (studyNode ?? rootNode)?['accessType'] ??
          (studyNode ?? rootNode)?['access_level'] ??
          (studyNode ?? rootNode)?['accessLevel'] ??
          (studyNode ?? rootNode)?['access'];

      // 🔥 Propagate access status to children if they don't have their own
      if (parentAccess != null) {
        for (var child in children) {
          if (child is Map &&
              child['access_type'] == null &&
              child['accessType'] == null &&
              child['access_level'] == null &&
              child['accessLevel'] == null &&
              child['access'] == null) {
            child['access_type'] = parentAccess;
          }
        }
      }

      rootKeyword.value = (rootNode?["name"] ?? selectedName).toString().trim();
      items.value = children;
      keys.clear();
      keys.add(topTitle);
      currentNodeId.value = int.tryParse(((studyNode ?? rootNode)?['id'] ?? 0).toString()) ?? 0;
      offlineDownloadEnabled.value = SectionOfflineStore.isNodeOfflineEnabled(
        item: studyNode ?? rootNode,
        title: topTitle,
        nodeId: currentNodeId.value,
      );
      if (offlineDownloadEnabled.value) {
        for (final ch in children) {
          if (ch is Map && ch['offline_download'] == null) {
            ch['offline_download'] = true;
          }
        }
      }
      if (Get.isRegistered<AdController>()) {
        final studyAdCfg = AdController.instance.resolveNodeAdConfig(
          item: studyNode ?? rootNode,
          title: topTitle,
          nodeId: currentNodeId.value,
        );
        shouldShowAd.value = studyAdCfg['show'] == true;
        adFormat.value = (studyAdCfg['format'] ?? 'banner').toString();
        AdController.propagateAdToChildren(
          studyNode ?? rootNode,
          children,
          parentShouldShow: shouldShowAd.value,
          parentFormat: adFormat.value,
        );
      }
    } finally {
      isLoading.value = false;
    }
  }

  /// TILE CLICK
  Future<void> onTileTap(dynamic item) async {
    // 🌟 CENTRALIZED ACCESS CHECK
    final auth = AuthController.instance;
    if (!auth.canAccess(item)) {
      auth.showPremiumAlert();
      return;
    }
    if (Get.isRegistered<AdController>() &&
        !await AdController.instance.ensureNodeUnlocked(item)) {
      return;
    }

    final name = item["name"];
    final List kws = item["keywords"] ?? [];
    String? explicitKeyword;
    if (item["keyword"] != null && item["keyword"].toString().trim().isNotEmpty) {
      explicitKeyword = item["keyword"].toString().trim();
    } else if (kws.isNotEmpty && kws.last.toString().trim().isNotEmpty) {
      explicitKeyword = kws.last.toString().trim();
    }
    final String lastKeyword = explicitKeyword ?? (kws.isNotEmpty ? kws.last : name);
    final String navigation = (item["navigation"] ?? "").toString().trim();

    final String lowerNav = navigation.toLowerCase();
    final String itemUrl = (item["url"] ?? "").toString().trim();
    final bool itemOffline = offlineDownloadEnabled.value ||
        SectionOfflineStore.isNodeOfflineEnabled(
          item: item,
          title: (name ?? '').toString(),
          keywords: kws.map((e) => e.toString()).toList(),
        );
    final int itemNodeId = int.tryParse((item["id"] ?? 0).toString()) ?? 0;

    if (lowerNav == "exambattle" || lowerNav == "/exambattle") {
      Get.toNamed("/exambattle", arguments: AdController.applyNodeAdArgs(
        {"title": name},
        item,
        parentShouldShow: shouldShowAd.value,
        parentFormat: adFormat.value,
      ));
      return;
    }

    if ((lowerNav == "dynamicexamlist" || lowerNav == "/dynamicexamlist") && itemUrl.isNotEmpty) {
      Get.toNamed("/dynamicExamList", arguments: AdController.applyNodeAdArgs({
        "endpoint": itemUrl,
        "title": name,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "examstorypage" && itemUrl.isNotEmpty) {
      Get.toNamed("/examstorypage", arguments: AdController.applyNodeAdArgs(
        {"endpoint": itemUrl, "title": name},
        item,
        parentShouldShow: shouldShowAd.value,
        parentFormat: adFormat.value,
      ));
      return;
    }

    if (lowerNav == "navigationslide" || lowerNav == "/navigationslide") {
      if (item["children"] is List) {
        AdController.propagateAdToChildren(item, item["children"], parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value);
      }
      Get.toNamed("/navigationSlide", arguments: AdController.applyNodeAdArgs({
        "items": item["children"] ?? [],
        "title": name,
        "endpoint": itemUrl,
        "offlineDownload": itemOffline,
        "nodeId": itemNodeId,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "syllabusstudy" || lowerNav == "/syllabusstudy") {
      Get.toNamed("/syllabusstudy", arguments: AdController.applyNodeAdArgs({
        "keyword": lastKeyword,
        "keywords": kws.isNotEmpty ? List<String>.from(kws) : [lastKeyword],
        "title": name,
        "offlineDownload": itemOffline,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "todayinhistory" ||
        lowerNav == "/todayinhistory" ||
        lowerNav == "today_in_history" ||
        lowerNav == "/today_in_history") {
      Get.toNamed("/todayinhistory", arguments: AdController.applyNodeAdArgs({
        "keyword": lastKeyword,
        "keywords": kws.isNotEmpty ? List<String>.from(kws) : [lastKeyword],
        "title": name,
        "offlineDownload": itemOffline,
        "nodeId": itemNodeId,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "timeline" || lowerNav == "/timeline") {
      Get.toNamed("/timeline", arguments: AdController.applyNodeAdArgs({
        "keyword": (lastKeyword.toLowerCase() != "timeline") ? lastKeyword : "",
        "keywords": kws.isNotEmpty ? List<String>.from(kws) : <String>[],
        "title": name,
        "offlineDownload": itemOffline,
        "nodeId": itemNodeId,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "keywordsearch" || lowerNav == "/keywordsearch") {
      Get.toNamed("/keywordSearch", arguments: AdController.applyNodeAdArgs({
        if (explicitKeyword != null && explicitKeyword.toLowerCase() != "search") "keyword": explicitKeyword,
        "title": name,
        "offlineDownload": itemOffline,
        "nodeId": itemNodeId,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "keywordsummary" || lowerNav == "/keywordsummary") {
      Get.toNamed("/keywordSummary", arguments: AdController.applyNodeAdArgs({
        "keyword": lastKeyword,
        "title": name,
        "offlineDownload": itemOffline,
        "nodeId": itemNodeId,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "studymode" || lowerNav == "/studymode") {
      Get.toNamed("/studyMode", arguments: AdController.applyNodeAdArgs({
        "keyword": lastKeyword,
        "keywords": kws.isNotEmpty ? List<String>.from(kws) : [lastKeyword],
        "title": name,
        "offlineDownload": itemOffline,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "dynamicmenu" || lowerNav == "/dynamicmenu") {
      if (item["children"] is List) {
        AdController.propagateAdToChildren(item, item["children"], parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value);
      }
      Get.toNamed("/dynamicMenu", arguments: AdController.applyNodeAdArgs({
        if (itemUrl.isNotEmpty) "endpoint": itemUrl,
        if (item["children"] != null) "items": item["children"],
        "title": name,
        "parentNavigation": navigation,
        "offlineDownload": itemOffline,
        "nodeId": itemNodeId,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "masterkeyword" || lowerNav == "/masterkeyword") {
      Get.toNamed("/masterkeyword", arguments: AdController.applyNodeAdArgs({
        if (explicitKeyword != null) "keyword": explicitKeyword,
        "title": name,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "knowledgeflashcard" ||
        lowerNav == "/knowledgeflashcard" ||
        lowerNav == "quickknowledgeflashcard" ||
        lowerNav == "/quickknowledgeflashcard") {
      Get.toNamed("/knowledgeFlashcard", arguments: AdController.applyNodeAdArgs({
        "title": name,
        "nodeId": itemNodeId,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "knowledgecapsule" || lowerNav == "/knowledgecapsule") {
      Get.toNamed("/knowledgeCapsule", arguments: AdController.applyNodeAdArgs({
        "title": name,
        "nodeId": itemNodeId,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "examcreate" || lowerNav == "/examcreate") {
      Get.toNamed("/examcreate", arguments: AdController.applyNodeAdArgs({
        "endpoint": itemUrl,
        "keyword": lastKeyword,
        "title": name,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "searchparentnavigation" || lowerNav == "/searchparentnavigation") {
      Get.toNamed("/searchParentNavigation", arguments: AdController.applyNodeAdArgs({
        "keyword": lastKeyword,
        "title": name,
        "offlineDownload": itemOffline,
        "nodeId": itemNodeId,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (lowerNav == "parentnavigation" || lowerNav == "/parentnavigation") {
      Get.toNamed("/parentNavigation", arguments: AdController.applyNodeAdArgs({
        "keyword": lastKeyword,
        "title": name,
        "offlineDownload": itemOffline,
        "nodeId": itemNodeId,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (itemUrl.isNotEmpty) {
      Get.toNamed('/dynamicMenu', arguments: AdController.applyNodeAdArgs({
        'endpoint': itemUrl,
        'title': name,
        'parentNavigation': navigation,
        'offlineDownload': itemOffline,
        'nodeId': itemNodeId,
      }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value));
      return;
    }

    if (item["children"] != null && (item["children"] as List).isNotEmpty) {
      final parentAccess =
          item['access_type'] ??
          item['accessType'] ??
          item['access_level'] ??
          item['accessLevel'] ??
          item['access'];

      final List<dynamic> children = HomeController.sortByAppOrder(List<dynamic>.from(item["children"]));

      // 🔥 Propagate access status to children if they don't have their own
      if (parentAccess != null) {
        for (var child in children) {
          if (child is Map &&
              child['access_type'] == null &&
              child['accessType'] == null &&
              child['access_level'] == null &&
              child['accessLevel'] == null &&
              child['access'] == null) {
            child['access_type'] = parentAccess;
          }
        }
      }

      if (itemOffline) {
        for (var child in children) {
          if (child is Map && child['offline_download'] == null) {
            child['offline_download'] = true;
          }
        }
      }
      adStack.add({'show': shouldShowAd.value, 'format': adFormat.value});
      if (Get.isRegistered<AdController>()) {
        final cfg = AdController.instance.resolveNodeAdConfig(
          item: item,
          explicitShow: shouldShowAd.value ? true : null,
          explicitFormat: adFormat.value,
          title: (name ?? '').toString(),
          nodeId: itemNodeId,
        );
        shouldShowAd.value = cfg['show'] == true;
        adFormat.value = (cfg['format'] ?? 'banner').toString();
        AdController.propagateAdToChildren(
          item,
          children,
          parentShouldShow: shouldShowAd.value,
          parentFormat: adFormat.value,
        );
      }
      offlineDownloadEnabled.value = itemOffline;
      currentNodeId.value = itemNodeId;

      stack.add(items.toList());
      items.assignAll(children);
      keys.add(name);
      searchQuery.value = ""; // 🔥 Reset search
      return;
    }

    List<String> keywords = kws.isNotEmpty ? List<String>.from(kws) : (item["keyword"] != null ? [item["keyword"].toString()] : [name]);

    if (keywords.isEmpty) {
      keywords = [name];
    }

    final List<String> hPath = _buildHierarchyPath(extraLeaf: name);
    activeHierarchyPath.assignAll(hPath);
    final String activeRoot = rootKeyword.value.trim().isNotEmpty
        ? rootKeyword.value.trim()
        : AuthController.instance.selectedCourseName.value.trim();

    fetchQuestionsByKeyword(keywords, rootKw: activeRoot, hierarchyPath: hPath);
    fetchKeywordDescription(lastKeyword, rootKw: activeRoot, hierarchyPath: hPath);

    // Route based on navigation metadata from hierarchy
    if (navigation.isNotEmpty) {
      if (navigation == "studyFull") {
        // internal in-page rendering for study mode
        adStack.add({'show': shouldShowAd.value, 'format': adFormat.value});
        if (Get.isRegistered<AdController>()) {
          final cfg = AdController.instance.resolveNodeAdConfig(
            item: item,
            explicitShow: shouldShowAd.value ? true : null,
            explicitFormat: adFormat.value,
            title: (name ?? '').toString(),
            nodeId: itemNodeId,
          );
          shouldShowAd.value = cfg['show'] == true;
          adFormat.value = (cfg['format'] ?? 'banner').toString();
          AdController.instance.maybeShowInterstitialForNode(
            item,
            explicitShow: shouldShowAd.value,
            explicitFormat: adFormat.value,
            title: (name ?? '').toString(),
            nodeId: itemNodeId,
          );
        }
        showQuestions.value = true;
        keys.add(name);
        return;
      }

      final routeName = navigation.startsWith("/")
          ? navigation
          : "/$navigation";

      keys.add(name);

      if (routeName == "/studyExam") {
        // pass data for exam route
        Get.toNamed(routeName, arguments: questions.toList());
      } else {
        // fully dynamic API-driven route
        Get.toNamed(
          routeName,
          arguments: AdController.applyNodeAdArgs({
            "title": name,
            "keywords": keywords,
            "rootKeyword": activeRoot,
            "hierarchyPath": hPath,
            "offlineDownload": itemOffline,
            "nodeId": itemNodeId,
          }, item, parentShouldShow: shouldShowAd.value, parentFormat: adFormat.value),
        );
      }
      return;
    }

    // default leaf behavior: fallback to full study view when no navigation is provided
    adStack.add({'show': shouldShowAd.value, 'format': adFormat.value});
    if (Get.isRegistered<AdController>()) {
      final cfg = AdController.instance.resolveNodeAdConfig(
        item: item,
        explicitShow: shouldShowAd.value ? true : null,
        explicitFormat: adFormat.value,
        title: (name ?? '').toString(),
        nodeId: itemNodeId,
      );
      shouldShowAd.value = cfg['show'] == true;
      adFormat.value = (cfg['format'] ?? 'banner').toString();
      AdController.instance.maybeShowInterstitialForNode(
        item,
        explicitShow: shouldShowAd.value,
        explicitFormat: adFormat.value,
        title: (name ?? '').toString(),
        nodeId: itemNodeId,
      );
    }
    showQuestions.value = true;
    keys.add(name);
  }

  /// BACK
  void goBack() {
    if (isDirectLoad.value) {
      Get.back();
      return;
    }

    if (showQuestions.value) {
      showQuestions.value = false;
      questions.clear();
      descriptionPages.clear(); // 🔥 clear pages
      if (keys.isNotEmpty) keys.removeLast();
      if (adStack.isNotEmpty) {
        final prevAd = adStack.removeLast();
        shouldShowAd.value = prevAd['show'] == true;
        adFormat.value = (prevAd['format'] ?? 'banner').toString();
      }
      return;
    }

    if (stack.isNotEmpty) {
      items.assignAll(stack.removeLast());
      if (keys.isNotEmpty) keys.removeLast();
      if (adStack.isNotEmpty) {
        final prevAd = adStack.removeLast();
        shouldShowAd.value = prevAd['show'] == true;
        adFormat.value = (prevAd['format'] ?? 'banner').toString();
      }
      searchQuery.value = ""; // 🔥 Reset search
    } else {
      Get.back();
    }
  }

  void clearSearch() {
    searchQuery.value = "";
  }

  /// QUESTIONS
  Future<void> fetchQuestionsByKeyword(
    List<String> keywords, {
    String? rootKw,
    List<String>? hierarchyPath,
  }) async {
    // 🔥 NEW: Check for Live Exam EXACT Match (prioritize full live exams over fuzzy keywords)
    if (keywords.length == 1) {
      final homeCtrl = Get.find<HomeController>();
      final liveExam = homeCtrl.findExamByName(keywords.first);

      if (liveExam != null && liveExam['id'] != null) {
        final testCtrl = Get.find<TestController>();
        await testCtrl.loadQuestionsOnly(liveExam['id']);

        // Convert test_controller questions (ObsList<Question>) to study_controller expected format (ObsList<dynamic>)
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

    final Map<String, dynamic> body = {"keywords": keywords};
    final String effectiveRoot = (rootKw ?? rootKeyword.value).trim();
    final List<String> effectivePath = hierarchyPath ?? activeHierarchyPath.toList();
    if (effectiveRoot.isNotEmpty) {
      body["root_keyword"] = effectiveRoot;
    }
    if (effectivePath.isNotEmpty) {
      body["hierarchy_path"] = effectivePath;
    }

    bool loadedOnline = false;
    try {
      final res = await AppHttpClient.postJson(
        Uri.parse(AppConfig.keywordQuestions),
        body: body,
        cacheTtl: const Duration(minutes: 15),
      );

      if (res.statusCode == 200) {
        questions.value = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
        loadedOnline = true;
      }
    } catch (_) {}

    if (!loadedOnline) {
      final offlineQs = await SectionOfflineStore.findSearchQuestions(keywords);
      if (offlineQs != null && offlineQs.isNotEmpty) {
        questions.value = offlineQs;
      } else if (keywords.isNotEmpty) {
        final offlineTopic = await SectionOfflineStore.findStudyTopic(keywords.last);
        if (offlineTopic != null && offlineTopic['questions'] is List) {
          questions.value = List<dynamic>.from(offlineTopic['questions']);
        }
      }
    }
  }

  /// DESCRIPTION + CLASSIFIED SUMMARY (for Study Mode Note tab)
  Future<void> fetchKeywordDescription(
    String keyword, {
    String? rootKw,
    List<String>? hierarchyPath,
  }) async {
    final cleanKw = keyword.trim();
    if (cleanKw.isEmpty) return;

    isNoteLoading.value = true;
    description.value = "";
    summary.value = "";
    summaryLines.clear();
    pointByPointList.clear();
    point.value = "";
    descriptionPages.clear();

    String cleanText(String raw) => raw
        .replaceAll(RegExp(r'\[citation:\s*\d+\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[citation:[^\]]+\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[\d+\]'), '')
        .trim();

    try {
      // 1. Primary: fetch combined Description + Classified Summary
      try {
        final String effectiveRoot = (rootKw ?? rootKeyword.value).trim();
        final List<String> effectivePath = hierarchyPath ?? activeHierarchyPath.toList();
        final Map<String, String> qp = {
          'keyword': cleanKw,
          if (effectiveRoot.isNotEmpty) 'root_keyword': effectiveRoot,
          if (effectivePath.isNotEmpty) 'hierarchy_path': effectivePath.join('|'),
        };
        final sumUri = Uri.parse(AppConfig.keywordSearchSummary)
            .replace(queryParameters: qp);
        final sumRes = await AppHttpClient.get(
          sumUri,
          ttl: const Duration(minutes: 15),
          timeout: const Duration(seconds: 8),
        );
        if (sumRes.statusCode == 200) {
          final sumData = await AppHttpClient.decodeJsonAsync(sumRes.bodyBytes);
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
          }
        }
      } catch (_) {}

      // 2. Fallback: fetch legacy kbkeyword/ if description is still empty
      if (description.value.isEmpty) {
        final res = await AppHttpClient.get(
          Uri.parse("${AppConfig.keywordDesc}${Uri.encodeComponent(cleanKw)}/"),
          ttl: const Duration(minutes: 15),
        );
        if (res.statusCode == 200) {
          final data = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
          final rawDesc = (data["note"] ?? data["notes"] ?? data["description"] ?? "").toString();
          final cleaned = cleanText(rawDesc);
          if (cleaned.isNotEmpty && cleaned.toLowerCase() != 'null') {
            description.value = cleaned;
          }
        }
      }

      if (description.value.isEmpty && summary.value.isEmpty && pointByPointList.isEmpty) {
        final offlineTopic = await SectionOfflineStore.findStudyTopic(cleanKw);
        if (offlineTopic != null) {
          final d = cleanText((offlineTopic['description'] ?? '').toString());
          if (d.isNotEmpty && d.toLowerCase() != 'null') description.value = d;
          final s = (offlineTopic['summary'] ?? '').toString().trim();
          if (s.isNotEmpty && s.toLowerCase() != 'null') summary.value = s;
          final pt = (offlineTopic['point'] ?? '').toString().trim();
          if (pt.isNotEmpty && pt.toLowerCase() != 'null') point.value = pt;
          if (offlineTopic['summary_lines'] is List) {
            summaryLines.assignAll(
              (offlineTopic['summary_lines'] as List).map((e) => e.toString()),
            );
          }
          if (offlineTopic['point_by_point'] is List) {
            pointByPointList.assignAll(offlineTopic['point_by_point'] as List);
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

  /// EXAM
  void selectExamAnswer(String ans) {
    examAnswers[examIndex.value] = ans;
  }

  void nextExam() {
    if (examIndex.value < questions.length - 1) {
      examIndex.value++;
    }
  }

  void previousExam() {
    if (examIndex.value > 0) {
      examIndex.value--;
    }
  }
}
