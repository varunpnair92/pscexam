import 'dart:convert';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'auth_controller.dart';
import 'app_config.dart';
import 'home_controller.dart';
import 'test_controller.dart';
import 'tree_service.dart'; // 🔥 Import TreeService

class StudyController extends GetxController {
  /// FULL TREE
  var fullTree = [].obs;

  /// CURRENT LEVEL
  var items = [].obs;

  /// BREADCRUMB
  var keys = <String>[].obs;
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

  void loadArguments(dynamic args) {
    if (args == null) return;

    final String title = args["title"] ?? "Study";
    List<String> kws = [];

    if (args["keywords"] != null) {
      kws = List<String>.from(args["keywords"]);
    } else {
      kws = [title];
    }

    keys.clear();
    keys.add(title);
    if (args["initialTab"] != null) {
      initialTab.value = int.tryParse(args["initialTab"].toString()) ?? 0;
    } else {
      initialTab.value = 1;
    }
    showQuestions.value = true;
    fetchQuestionsByKeyword(kws);

    if (kws.length > 1) {
      // The description endpoint doesn't support multiple comma-separated keywords well.
      description.value = "No data available for multiple keywords.";
      descriptionPages.value = splitDescription(description.value);
      currentPage.value = 0;
    } else {
      fetchKeywordDescription(kws.isNotEmpty ? kws.last : title);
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

  /// 🔍 RECURSIVE SEARCH FOR ANY NODE BY NAME
  Map<String, dynamic>? _findNodeByName(String name, List list) {
    for (var item in list) {
      if (item is Map) {
        String itemName = (item['name'] ?? "").toString().toUpperCase();
        if (itemName == name.toUpperCase() || itemName.contains(name.toUpperCase())) {
          return Map<String, dynamic>.from(item);
        }
        if (item['children'] != null && item['children'] is List) {
          final found = _findNodeByName(name, item['children']);
          if (found != null) return found;
        }
      }
    }
    return null;
  }

  /// LOAD TREE
  Future<void> fetchTree({bool force = false}) async {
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

    dynamic studyNode;

    if (rootNode != null && rootNode["children"] != null) {
      // 1. Look for "STUDY" child under selected course first
      studyNode = (rootNode["children"] as List).firstWhereOrNull(
        (c) => (c["name"] ?? "").toString().toUpperCase().contains("STUDY"),
      );
    }

    // 2. Global search for any node containing "STUDY" if not found under rootNode
    studyNode ??= _findNodeByName("STUDY", data);

    List<dynamic> children = [];
    String topTitle = selectedName;

    if (studyNode != null && studyNode["children"] != null && (studyNode["children"] as List).isNotEmpty) {
      children = List<dynamic>.from(studyNode["children"]);
      topTitle = (studyNode["name"] ?? "Study").toString();
    } else if (rootNode != null && rootNode["children"] != null) {
      // 3. Fallback to rootNode children BUT filter out non-study feature nodes (EXAM, NEWS, BOOSTER, STORY, LIVEEXAM)
      final allChildren = List<dynamic>.from(rootNode["children"]);
      children = allChildren.where((c) {
        final cName = (c["name"] ?? "").toString().toUpperCase();
        return !cName.contains("EXAM") &&
               !cName.contains("NEWS") &&
               !cName.contains("BOOSTER") &&
               !cName.contains("STORY") &&
               !cName.contains("LIVE");
      }).toList();
      topTitle = rootNode["name"] ?? selectedName;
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

    items.value = children;
    keys.clear();
    keys.add(topTitle);
  }

  /// TILE CLICK
  void onTileTap(dynamic item) {
    // 🌟 CENTRALIZED ACCESS CHECK
    final auth = AuthController.instance;
    if (!auth.canAccess(item)) {
      auth.showPremiumAlert();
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

    if (navigation.toLowerCase() == "exambattle" || navigation.toLowerCase() == "/exambattle") {
      Get.toNamed("/exambattle");
      return;
    }

    if (navigation.toLowerCase() == "masterkeyword" || navigation.toLowerCase() == "/masterkeyword") {
      Get.toNamed("/masterkeyword", arguments: {
        if (explicitKeyword != null) "keyword": explicitKeyword,
        "title": name,
      });
      return;
    }

    if (navigation.toLowerCase() == "examcreate" || navigation.toLowerCase() == "/examcreate") {
      Get.toNamed("/examcreate", arguments: {
        "endpoint": item["url"] ?? "",
        "keyword": lastKeyword,
        "title": name,
      });
      return;
    }

    if (navigation.toLowerCase() == "searchparentnavigation") {
      Get.toNamed("/searchParentNavigation", arguments: {
        "keyword": lastKeyword,
        "title": name,
      });
      return;
    }

    if (navigation.toLowerCase() == "parentnavigation") {
      Get.toNamed("/parentNavigation", arguments: {
        "keyword": lastKeyword,
        "title": name,
      });
      return;
    }

    if (item["url"] != null && item["url"] != "") {
      Get.toNamed('/parentNavigation', arguments: {
        'keyword': lastKeyword,
        'title': name,
      });
      return;
    }

    if (item["children"] != null && item["children"].isNotEmpty) {
      final parentAccess =
          item['access_type'] ??
          item['accessType'] ??
          item['access_level'] ??
          item['accessLevel'] ??
          item['access'];

      final List<dynamic> children = List<dynamic>.from(item["children"]);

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

    fetchQuestionsByKeyword(keywords);
    fetchKeywordDescription(lastKeyword);

    // Route based on navigation metadata from hierarchy
    if (navigation.isNotEmpty) {
      if (navigation == "studyFull") {
        // internal in-page rendering for study mode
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
          arguments: {"title": name, "keywords": keywords},
        );
      }
      return;
    }

    // default leaf behavior: fallback to full study view when no navigation is provided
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
      return;
    }

    if (stack.isNotEmpty) {
      items.assignAll(stack.removeLast());
      if (keys.isNotEmpty) keys.removeLast();
      searchQuery.value = ""; // 🔥 Reset search
    } else {
      Get.back();
    }
  }

  void clearSearch() {
    searchQuery.value = "";
  }

  /// QUESTIONS
  Future<void> fetchQuestionsByKeyword(List<String> keywords) async {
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

    final res = await http.post(
      Uri.parse(AppConfig.keywordQuestions),
      headers: {"Content-Type": "application/json"},
      body: jsonEncode({"keywords": keywords}),
    );

    if (res.statusCode == 200) {
      questions.value = jsonDecode(utf8.decode(res.bodyBytes));
    }
  }

  /// DESCRIPTION + CLASSIFIED SUMMARY (for Study Mode Note tab)
  Future<void> fetchKeywordDescription(String keyword) async {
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
        final sumUri = Uri.parse(AppConfig.keywordSearchSummary)
            .replace(queryParameters: {'keyword': cleanKw});
        final sumRes = await http.get(sumUri).timeout(const Duration(seconds: 8));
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
          }
        }
      } catch (_) {}

      // 2. Fallback: fetch legacy kbkeyword/ if description is still empty
      if (description.value.isEmpty) {
        final res = await http.get(
          Uri.parse("${AppConfig.keywordDesc}${Uri.encodeComponent(cleanKw)}/"),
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
