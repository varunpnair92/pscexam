import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'package:psc_exam/auth_controller.dart';
import 'app_config.dart';
import 'study_controller.dart';
import 'news_controller.dart';
import 'test_controller.dart';
import 'exam_model.dart';
import 'tree_service.dart'; // 🔥 Import TreeService
import 'syllabus_offline_store.dart';
import 'ad_controller.dart';

class HomeController extends GetxController {
  // ─── Node tree data ───────────────────────────────────────────
  var examCategories = [].obs;
  var examSectionName = "Exam Categories".obs; // 🎯 Dynamic
  var examOrientation = "fixed".obs;
  var attemptCategories = [].obs;
  var attemptSectionName = "Attempts".obs; // 🎯 Dynamic
  var attemptOrientation = "fixed".obs;
  var studyTopics = [].obs;
  var boosterTopics = [].obs;
  var boosterSectionName = "Booster".obs; // 🎯 Dynamic
  var boosterOrientation = "collapse".obs;
  var extraDynamicCategories = <Map<String, dynamic>>[].obs; // 🎯 For unknown nodes
  var borderlessNodes = <Map<String, dynamic>>[].obs; // ✨ Borderless nodes below Flash News
  final RxnInt boosterOrder = RxnInt();
  final RxnInt attemptOrder = RxnInt();
  final RxnInt examOrder = RxnInt();
  var isLoading = true.obs;

  var liveExamsNode = {}.obs;

  // ─── Stats (from shared_prefs) ────────────────────────────────
  var totalAttempts = 0.obs;
  var lastExamName = ''.obs;
  var lastExamId = ''.obs;

  // ─── User Exam Stats (from API) ───────────────────────────────
  var userName = ''.obs;
  var totalExams = 0.obs;
  var attemptedExams = 0.obs;
  var remainingExams = 0.obs;
  var successRatio = 0.0.obs;

  var totalQuestionsAttended = 0.obs;
  var totalCorrectAnswers = 0.obs;
  var questionSuccessRatio = 0.0.obs;
  
  var cumulativeTime = {}.obs;

  var statsLoading = true.obs;

  @override
  void onInit() {
    super.onInit();
    Get.put(NewsController());
    
    // 🔄 RE-FETCH ON COURSE CHANGE
    ever(AuthController.instance.selectedCourseName, (_) {
      fetchHomeData();
      fetchUserStats();
    });

    fetchHomeData();
    loadLocalStats();
    
    // ⏳ Stagger non-critical stats loading
    Future.delayed(const Duration(seconds: 2), () {
      fetchUserStats();
    });
  }

  static int? parseAppOrder(dynamic raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    return int.tryParse(s);
  }

  /// Sorts nodes by `app_order` ascending when any item specifies one;
  /// preserves the original order when all items have null `app_order`.
  static List<dynamic> sortByAppOrder(List<dynamic> items) {
    if (items.length <= 1) return List<dynamic>.from(items);
    final bool hasAnyOrder = items.any(
      (e) => parseAppOrder(e is Map ? e['app_order'] : null) != null,
    );
    if (!hasAnyOrder) return List<dynamic>.from(items);
    final indexed = items.asMap().entries.toList();
    indexed.sort((a, b) {
      final ao = parseAppOrder(a.value is Map ? a.value['app_order'] : null);
      final bo = parseAppOrder(b.value is Map ? b.value['app_order'] : null);
      if (ao != null && bo != null) {
        final cmp = ao.compareTo(bo);
        return cmp != 0 ? cmp : a.key.compareTo(b.key);
      }
      if (ao != null) return -1;
      if (bo != null) return 1;
      return a.key.compareTo(b.key);
    });
    return indexed.map((e) => e.value).toList();
  }

  static bool isTruthy(dynamic v) =>
      v == true || v == 'true' || v == 1 || v == '1';

  static bool _isTruthy(dynamic v) => isTruthy(v);

  static String nodeKey(dynamic node) =>
      (node is Map && node['id'] != null)
          ? 'id:${node['id']}'
          : 'name:${(node is Map ? node['name'] : '').toString().toLowerCase()}';

  static String _nodeKey(dynamic node) => nodeKey(node);

  static bool isQuickCheckNode(dynamic raw) {
    if (raw is! Map) return false;
    final String nav = (raw['navigation'] ?? '')
        .toString()
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'^/'), '');
    final String name = (raw['name'] ?? '').toString().trim().toLowerCase();
    return nav == 'quickcheck' || name == 'quickcheck' || name == 'quick check';
  }

  /// Resolves a numeric exam ID using the same conventions as examSplash:
  /// explicit `exam_id`, first numeric entry in `keywords`/`keyword`, trailing
  /// digits in `url`, or `id` when [item] is an exam payload rather than a tree node.
  static int resolveNodeExamId(dynamic item) {
    if (item is! Map) return 0;

    final int direct = int.tryParse((item['exam_id'] ?? '').toString()) ?? 0;
    if (direct > 0) return direct;

    List<String> keywords = [];
    if (item['keywords'] is List) {
      keywords = List<String>.from(
        (item['keywords'] as List).map((e) => e.toString().trim()),
      );
    } else if (item['keyword'] != null &&
        item['keyword'].toString().trim().isNotEmpty) {
      keywords = [item['keyword'].toString().trim()];
    }
    for (final kw in keywords) {
      final int? parsed = int.tryParse(kw);
      if (parsed != null && parsed > 0) return parsed;
    }

    final String url = (item['url'] ?? '').toString().trim();
    if (url.isNotEmpty) {
      final int? directUrl = int.tryParse(url);
      if (directUrl != null && directUrl > 0) return directUrl;
      final match = RegExp(r'(\d+)/?$').firstMatch(url);
      if (match != null) {
        final int? trailing = int.tryParse(match.group(1) ?? '');
        if (trailing != null && trailing > 0) return trailing;
      }
    }

    final bool looksLikeTreeNode = item.containsKey('children') ||
        item.containsKey('show_in_app') ||
        item.containsKey('app_order');
    if (!looksLikeTreeNode && item['id'] != null) {
      return int.tryParse(item['id'].toString()) ?? 0;
    }
    return 0;
  }

  void _collectBorderlessNodes(
    List<dynamic> nodes,
    Set<String> handledKeys,
  ) {
    for (final raw in sortByAppOrder(nodes)) {
      if (raw is! Map) continue;
      final node = Map<String, dynamic>.from(raw);
      if (_isTruthy(node['is_borderless'])) {
        final key = _nodeKey(node);
        if (!handledKeys.contains(key)) {
          handledKeys.add(key);
          borderlessNodes.add(node);
        }
      }
      if (node['children'] is List && (node['children'] as List).isNotEmpty) {
        _collectBorderlessNodes(node['children'] as List, handledKeys);
      }
    }
  }

  void _addExtraSectionFromNode(
    Map<String, dynamic> node,
    Set<String> handledKeys,
  ) {
    final key = _nodeKey(node);
    if (handledKeys.contains(key)) return;
    if (_isTruthy(node['is_borderless'])) {
      handledKeys.add(key);
      borderlessNodes.add(node);
      return;
    }
    handledKeys.add(key);

    final String orientation = (node['orientation'] ?? '').toString().trim().toLowerCase();
    final List<dynamic> rawChildren = List.from(node['children'] ?? [])
        .where((c) => !_isTruthy(c is Map ? c['is_borderless'] : null))
        .toList();
    final List<dynamic> items = rawChildren.isNotEmpty
        ? sortByAppOrder(rawChildren)
        : [node]; // Standalone/leaf node renders as a tappable card itself

    extraDynamicCategories.add({
      'id': node['id'],
      'title': node['name'] ?? 'Extra',
      'orientation': orientation.isNotEmpty ? orientation : 'horizontal',
      'items': items,
      'app_order': parseAppOrder(node['app_order']),
      'is_quickcheck': isQuickCheckNode(node),
      'node': node,
    });
  }

  void _collectShowInAppNodes(
    List<dynamic> nodes,
    Set<String> handledKeys, {
    int depth = 0,
  }) {
    for (final raw in sortByAppOrder(nodes)) {
      if (raw is! Map) continue;
      final node = Map<String, dynamic>.from(raw);
      final String upper = (node['name'] ?? '').toString().trim().toUpperCase();
      if (upper == 'LIVEEXAM' || upper == 'LIVE EXAMS' || upper.contains('NEWS') || upper.contains('STORY')) {
        continue;
      }
      if (_isTruthy(node['show_in_app']) || (depth == 0 && isQuickCheckNode(node))) {
        _addExtraSectionFromNode(node, handledKeys);
      }
      if (node['children'] is List && (node['children'] as List).isNotEmpty) {
        _collectShowInAppNodes(node['children'] as List, handledKeys, depth: depth + 1);
      }
    }
  }

  String _lastParsedCourse = "";

  Future<void> fetchHomeData({bool force = false}) async {
    final String currentCourse = AuthController.instance.selectedCourseName.value;
    if (!force && _lastParsedCourse == currentCourse && TreeService.instance.fullTree.isNotEmpty) return;

    isLoading.value = true;
    try {
      await TreeService.instance.fetchTree(force: force);
      if (TreeService.instance.fullTree.isNotEmpty) {
        final List<dynamic> data = TreeService.instance.fullTree;

        // 🎯 SAVE LIVE EXAMS NODE IF PRESENT
        final foundLiveExamNode = findNodeByName('LIVEEXAM', data) ?? findNodeByName('LIVE EXAMS', data);
        if (foundLiveExamNode != null) {
          liveExamsNode.value = foundLiveExamNode;
        } else {
          liveExamsNode.value = {};
        }

        // 🎯 1. FIND THE SELECTED COURSE NODE
        final auth = AuthController.instance;
        final String selectedCourse = auth.selectedCourseName.value;
        final courseNode = findNodeByName(selectedCourse, data);

        examCategories.clear();
        attemptCategories.clear();
        boosterTopics.clear();
        studyTopics.clear();
        extraDynamicCategories.clear();
        borderlessNodes.clear();
        boosterOrder.value = null;
        attemptOrder.value = null;
        examOrder.value = null;

        final Set<String> handledKeys = <String>{};
        if (courseNode != null) {
          _collectBorderlessNodes([courseNode], handledKeys);
          for (final rawRoot in sortByAppOrder(data)) {
            if (rawRoot is Map && _isTruthy(rawRoot['is_borderless'])) {
              final k = _nodeKey(rawRoot);
              if (!handledKeys.contains(k)) {
                handledKeys.add(k);
                borderlessNodes.add(Map<String, dynamic>.from(rawRoot));
              }
            }
          }
        } else {
          _collectBorderlessNodes(data, handledKeys);
        }

        if (courseNode != null && courseNode['children'] != null) {
          final List<dynamic> children = sortByAppOrder(List.from(courseNode['children'] ?? []));

          // 🎯 2. MAP CHILDREN TO CATEGORIES
          for (var rawChild in children) {
            if (rawChild is! Map) continue;
            final child = Map<String, dynamic>.from(rawChild);
            final String cName = (child['name'] ?? "").toString().trim().toUpperCase();
            final String orientation = (child['orientation'] ?? "").toString().trim().toLowerCase();
            final bool isQc = isQuickCheckNode(child);
            final bool forceExtra = isQc || (_isTruthy(child['show_in_app']) && cName != 'EXAM' && cName != 'EXAMS' && !cName.contains('GUI1') && !cName.contains('ATTEMPT') && !cName.contains('BOOSTER') && !cName.contains('STUDY'));

            if (!forceExtra && cName.contains("EXAM") && cName != "LIVEEXAM" && cName != "LIVE EXAMS") {
              handledKeys.add(_nodeKey(child));
              examCategories.value = sortByAppOrder(List.from(child['children'] ?? []))
                  .where((e) => !_isTruthy(e is Map ? e['is_borderless'] : null))
                  .toList();
              examSectionName.value = child['name'] ?? "Exam Categories";
              examOrder.value = parseAppOrder(child['app_order']);
              if (orientation.isNotEmpty) examOrientation.value = orientation;
            } else if (!forceExtra && (cName.contains("GUI1") || cName.contains("ATTEMPT"))) {
              handledKeys.add(_nodeKey(child));
              attemptCategories.value = sortByAppOrder(List.from(child['children'] ?? []))
                  .where((e) => !_isTruthy(e is Map ? e['is_borderless'] : null))
                  .toList();
              attemptSectionName.value = child['name'] ?? "Attempts";
              attemptOrder.value = parseAppOrder(child['app_order']);
              if (orientation.isNotEmpty) attemptOrientation.value = orientation;
            } else if (!forceExtra && cName.contains("BOOSTER")) {
              handledKeys.add(_nodeKey(child));
              boosterTopics.addAll(
                sortByAppOrder(List.from(child['children'] ?? []))
                    .where((e) => !_isTruthy(e is Map ? e['is_borderless'] : null)),
              );
              boosterSectionName.value = child['name'] ?? "Booster";
              boosterOrder.value = parseAppOrder(child['app_order']);
              if (orientation.isNotEmpty) boosterOrientation.value = orientation;
            } else if (!forceExtra && cName.contains("STUDY")) {
              handledKeys.add(_nodeKey(child));
              studyTopics.value = sortByAppOrder(List.from(child['children'] ?? []));
            } else if (cName.contains("NEWS") || cName.contains("NEWSFEEDER")) {
              handledKeys.add(_nodeKey(child));
              _handleNewsNode(child);
            } else if (cName != "LIVEEXAM" && cName != "LIVE EXAMS" && !cName.contains("STORY")) {
              _addExtraSectionFromNode(child, handledKeys);
            }
          }
        } else {
          // ─── FALLBACK TO GLOBAL SEARCH (PREVIOUS LOGIC) ───
          final examNode = data.firstWhereOrNull((e) => e['name'] == 'EXAM');
          if (examNode != null) {
            handledKeys.add(_nodeKey(examNode));
            examCategories.value = sortByAppOrder(List.from(examNode['children'] ?? []))
                .where((e) => !_isTruthy(e is Map ? e['is_borderless'] : null))
                .toList();
            examOrder.value = parseAppOrder(examNode['app_order']);
            final orient = (examNode['orientation'] ?? "").toString().trim().toLowerCase();
            if (orient.isNotEmpty) examOrientation.value = orient;
          }

          final gui1Node = data.firstWhereOrNull((e) => e['name'] == 'GUI1');
          if (gui1Node != null) {
            handledKeys.add(_nodeKey(gui1Node));
            attemptCategories.value = sortByAppOrder(List.from(gui1Node['children'] ?? []))
                .where((e) => !_isTruthy(e is Map ? e['is_borderless'] : null))
                .toList();
            attemptOrder.value = parseAppOrder(gui1Node['app_order']);
            final orient = (gui1Node['orientation'] ?? "").toString().trim().toLowerCase();
            if (orient.isNotEmpty) attemptOrientation.value = orient;
          }

          final boosterNode = findNodeByName('booster', data);
          if (boosterNode != null) {
            handledKeys.add(_nodeKey(boosterNode));
            boosterTopics.addAll(
              sortByAppOrder(List.from(boosterNode['children'] ?? []))
                  .where((e) => !_isTruthy(e is Map ? e['is_borderless'] : null)),
            );
            boosterOrder.value = parseAppOrder(boosterNode['app_order']);
            final orient = (boosterNode['orientation'] ?? "").toString().trim().toLowerCase();
            if (orient.isNotEmpty) boosterOrientation.value = orient;
          }

          final newsNode = findNodeByName('NEWS', data);
          if (newsNode != null) {
            handledKeys.add(_nodeKey(newsNode));
            _handleNewsNode(newsNode);
          }

          final studyRoot = data.firstWhereOrNull((e) => e['name'] != 'EXAM');
          if (studyRoot != null) {
            studyTopics.value = sortByAppOrder(List.from(studyRoot['children'] ?? []));
          }

          // 🎯 Fallback: find any node that wasn't mapped and add it to extra dynamic categories
          for (var rawChild in sortByAppOrder(data)) {
            if (rawChild is! Map) continue;
            final child = Map<String, dynamic>.from(rawChild);
            final String cName = (child['name'] ?? "").toString().trim().toUpperCase();
            if (isQuickCheckNode(child) ||
                (!cName.contains("EXAM") &&
                !cName.contains("GUI1") && 
                !cName.contains("ATTEMPT") && 
                !cName.contains("BOOSTER") && 
                !cName.contains("STUDY") && 
                !cName.contains("NEWS") && 
                !cName.contains("NEWSFEEDER") &&
                !cName.contains("STORY") &&
                cName != "LIVEEXAM" && 
                cName != "LIVE EXAMS")) {
              _addExtraSectionFromNode(child, handledKeys);
            }
          }
        }

        // 🎯 Always surface any root or nested node explicitly marked `show_in_app`
        // (for instance a newly added standalone root node like `mock`)
        _collectShowInAppNodes(data, handledKeys);

        // Sort extra dynamic sections by optional `app_order` while preserving default order when blank
        final sortedBorderless = sortByAppOrder(borderlessNodes.toList());
        borderlessNodes.value = sortedBorderless
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

        final sortedExtras = sortByAppOrder(extraDynamicCategories.toList());
        extraDynamicCategories.value = sortedExtras
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

        _lastParsedCourse = currentCourse;
      }
    } catch (e) {
      print("fetchHomeData Error: $e");
    } finally {
      isLoading.value = false;
    }
  }

  // Removed fetchLiveExams since node handles it dynamically!

  Future<void> loadLocalStats() async {
    final prefs = await AppHttpClient.getPrefs();
    final keys = prefs.getKeys();
    int count = 0;
    for (final k in keys) {
      if (k.startsWith('attempts_')) count += (prefs.getInt(k) ?? 0);
    }
    totalAttempts.value = count;
    lastExamId.value = prefs.getString('last_exam_id') ?? '';
    lastExamName.value = prefs.getString('last_exam_name') ?? '';

    // 🔥 Sync with TestController's detailed resume state
    if (Get.isRegistered<TestController>()) {
      Get.find<TestController>().checkResume();
    }
  }

  Future<void> fetchUserStats() async {
    final int userId = Get.find<AuthController>().userId.value;
    statsLoading.value = true;
    try {
      final res = await AppHttpClient.get(
        Uri.parse('${AppConfig.userExamStats}$userId/'),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        userName.value = data['fullname'] ?? data['username'] ?? '';
        totalExams.value = data['total_exams'] ?? 0;
        attemptedExams.value = data['attempted_exams'] ?? 0;
        remainingExams.value = data['remaining_exams'] ?? 0;
        successRatio.value = (data['success_ratio'] ?? 0.0).toDouble();
        totalQuestionsAttended.value = data['total_questions_attended'] ?? 0;
        totalCorrectAnswers.value = data['total_correct_answers'] ?? 0;
        questionSuccessRatio.value = (data['question_success_ratio'] ?? 0.0)
            .toDouble();
            
        if (data['cumulative_time'] != null && data['cumulative_time'] is Map) {
          cumulativeTime.value = data['cumulative_time'];
        } else {
          cumulativeTime.clear();
        }
      }
    } catch (_) {
    } finally {
      statsLoading.value = false;
    }
  }

  /// 🔍 RECURSIVE SEARCH FOR ANY NODE BY NAME
  Map<String, dynamic>? findNodeByName(String name, List list) {
    for (var item in list) {
      String itemName = (item['name'] ?? "").toString().toUpperCase();
      if (itemName == name.toUpperCase()) {
        return Map<String, dynamic>.from(item);
      }
      if (item['children'] != null && item['children'] is List) {
        final found = findNodeByName(name, item['children']);
        if (found != null) return found;
      }
    }
    return null;
  }

  Future<void> navigateAttemptCategory(dynamic item) async {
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

    final nav = (item['navigation'] ?? '').toString().trim();
    final url = (item['url'] ?? '').toString().trim();
    final children = item['children'];
    final name = (item['name'] ?? 'Browse').toString();
    final bool itemOffline = SectionOfflineStore.isNodeOfflineEnabled(
      item: item,
      title: name,
    );
    final int itemNodeId = int.tryParse((item['id'] ?? 0).toString()) ?? 0;

    // 0. EXPLICIT NAVIGATION TARGETS (Priority)
    final String navLower = nav.toLowerCase();
    if (navLower == 'knowledgeflashcard' ||
        navLower == '/knowledgeflashcard' ||
        navLower == 'quickknowledgeflashcard' ||
        navLower == '/quickknowledgeflashcard') {
      Get.toNamed('/knowledgeFlashcard', arguments: AdController.applyNodeAdArgs({
        'title': name,
        'nodeId': itemNodeId,
      }, item));
      return;
    }

    if (navLower == 'knowledgecapsule' || navLower == '/knowledgecapsule') {
      Get.toNamed('/knowledgeCapsule', arguments: AdController.applyNodeAdArgs({
        'title': name,
        'nodeId': itemNodeId,
      }, item));
      return;
    }

    if (navLower == 'exambattle' || navLower == '/exambattle') {
      Get.toNamed('/exambattle', arguments: AdController.applyNodeAdArgs({'title': name}, item));
      return;
    }

    if (nav.toLowerCase() == 'masterkeyword' || nav.toLowerCase() == '/masterkeyword') {
      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }
      String? kw = keywords.isNotEmpty ? keywords.last.trim() : null;
      Get.toNamed('/masterkeyword', arguments: AdController.applyNodeAdArgs({
        if (kw != null && kw.isNotEmpty) 'keyword': kw,
        'title': name,
      }, item));
      return;
    }

    if (nav.toLowerCase().contains('timeline') || url.toLowerCase().contains('keywordtimeline')) {
      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }
      Map<String, dynamic> args = {
        'title': name,
        'endpoint': url,
        'offlineDownload': itemOffline,
        'nodeId': itemNodeId,
      };
      if (keywords.isNotEmpty) {
        String kw = keywords.last.trim();
        if (kw.toLowerCase() != 'timeline' && kw.toLowerCase() != '/timeline') {
          args['keyword'] = kw;
        }
      }
      Get.toNamed('/timeline', arguments: AdController.applyNodeAdArgs(args, item));
      return;
    }

    if (nav.toLowerCase() == 'keywordsearch' || nav.toLowerCase() == '/keywordsearch') {
      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }
      final String kw = keywords.isNotEmpty ? keywords.last.trim() : '';
      Get.toNamed('/keywordSearch', arguments: AdController.applyNodeAdArgs({
        if (kw.isNotEmpty && kw.toLowerCase() != 'search') 'keyword': kw,
        'title': name,
        'offlineDownload': itemOffline,
        'nodeId': itemNodeId,
      }, item));
      return;
    }

    if (nav.toLowerCase() == 'keywordsummary' || nav.toLowerCase() == '/keywordsummary') {
      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }
      final String kw = keywords.isNotEmpty ? keywords.last.trim() : name;
      Get.toNamed('/keywordSummary', arguments: AdController.applyNodeAdArgs({
        'keyword': kw,
        'title': name,
        'offlineDownload': itemOffline,
        'nodeId': itemNodeId,
      }, item));
      return;
    }

    if (nav.toLowerCase() == 'confucingfacts' ||
        nav.toLowerCase() == '/confucingfacts' ||
        nav.toLowerCase() == 'confusingfacts' ||
        nav.toLowerCase() == '/confusingfacts') {
      Get.toNamed('/confucingfacts', arguments: AdController.applyNodeAdArgs({
        'title': name,
        'nodeId': itemNodeId,
      }, item));
      return;
    }

    if (nav.toLowerCase() == 'pyq' || nav.toLowerCase() == '/pyq') {
      Get.toNamed('/pyq', arguments: AdController.applyNodeAdArgs({
        'title': name,
        'nodeId': itemNodeId,
      }, item));
      return;
    }

    String decodedUrl = url;
    try {
      decodedUrl = Uri.decodeFull(url);
    } catch (_) {}
    if (navLower == 'currentaffairs' ||
        navLower == '/currentaffairs' ||
        navLower == 'currentaffair' ||
        navLower == '/currentaffair' ||
        decodedUrl.toLowerCase().contains('keywords-by-category/കറന്റ്')) {
      Get.toNamed('/currentAffairs', arguments: AdController.applyNodeAdArgs({
        'title': name.isNotEmpty ? name : 'ആനുകാലികം',
        'nodeId': itemNodeId,
      }, item));
      return;
    }

    if (nav.toLowerCase() == 'repeatedquestion' ||
        nav.toLowerCase() == '/repeatedquestion' ||
        nav.toLowerCase() == 'repeatedquestions') {
      Get.toNamed('/repeatedquestion', arguments: AdController.applyNodeAdArgs({
        'title': name,
        'nodeId': itemNodeId,
      }, item));
      return;
    }

    if (nav.toLowerCase() == 'similarquestionpage' ||
        nav.toLowerCase() == '/similarquestionpage' ||
        nav.toLowerCase() == 'similarquestions') {
      Get.toNamed('/similarquestionpage', arguments: AdController.applyNodeAdArgs({
        'title': name,
        'nodeId': itemNodeId,
      }, item));
      return;
    }

    if (nav.toLowerCase() == 'examcreate' || nav.toLowerCase() == '/examcreate') {
      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }
      String kw = keywords.isNotEmpty ? keywords.last.trim() : (item["name"] ?? "").toString().trim();
      Get.toNamed('/examcreate', arguments: AdController.applyNodeAdArgs({
        'endpoint': url,
        'keyword': kw,
        'title': name,
      }, item));
      return;
    }

    if (nav == 'navigationSlide' || nav == '/navigationSlide') {
      if (children is List) {
        AdController.propagateAdToChildren(item, children);
      }
      Get.toNamed('/navigationSlide', arguments: AdController.applyNodeAdArgs({
        'items': children,
        'title': name,
        'endpoint': url,
      }, item));
      return;
    }

    if ((nav == 'dynamicExamList' || nav == '/dynamicExamList') && url.isNotEmpty) {
      Get.toNamed('/dynamicExamList', arguments: AdController.applyNodeAdArgs({
        'endpoint': url,
        'title': item['name'] ?? '',
      }, item));
      return;
    }

    if (nav == 'studyMode' || nav == '/studyMode') {
      List<String> keywords = [];
      if (item['keywords'] != null) {
        keywords = List<String>.from(item['keywords']);
      } else if (item['keyword'] != null && item['keyword'].toString().trim().isNotEmpty) {
        keywords = [item['keyword'].toString().trim()];
      }
      final String kw = keywords.isNotEmpty ? keywords.last.trim() : name;
      Get.toNamed('/studyMode', arguments: AdController.applyNodeAdArgs({
        'keyword': kw,
        'keywords': keywords,
        'title': name,
      }, item));
      return;
    }

    if (nav == 'examstorypage' && url.isNotEmpty) {
      Get.toNamed('/examstorypage', arguments: AdController.applyNodeAdArgs({'endpoint': url, 'title': name}, item));
      return;
    }

    if (nav.toLowerCase() == 'syllabusstudy' || nav.toLowerCase() == '/syllabusstudy') {
      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }
      Get.toNamed('/syllabusstudy', arguments: AdController.applyNodeAdArgs({
        'title': name,
        'keywords': keywords,
        if (keywords.isNotEmpty) 'keyword': keywords.last,
        'offlineDownload': itemOffline,
        'nodeId': itemNodeId,
      }, item));
      return;
    }

    if (nav.toLowerCase() == 'todayinhistory' ||
        nav.toLowerCase() == '/todayinhistory' ||
        nav.toLowerCase() == 'today_in_history' ||
        nav.toLowerCase() == '/today_in_history') {
      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }
      Get.toNamed('/todayinhistory', arguments: AdController.applyNodeAdArgs({
        'title': name,
        'keywords': keywords,
        if (keywords.isNotEmpty) 'keyword': keywords.last,
        'offlineDownload': itemOffline,
        'nodeId': itemNodeId,
      }, item));
      return;
    }

    if (nav.toLowerCase() == 'quickcheck' || nav.toLowerCase() == '/quickcheck') {
      Get.toNamed('/quickcheck', arguments: AdController.applyNodeAdArgs({
        'node': item,
        'title': name,
        'exam_id': resolveNodeExamId(item),
      }, item));
      return;
    }

    if (nav == 'examSplash' || nav == '/examSplash') {
      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }
      int examId = 0;
      if (keywords.isNotEmpty) {
        examId = int.tryParse(keywords.first) ?? 0;
      }
      if (examId == 0 && item["id"] != null) {
        examId = int.tryParse(item["id"].toString()) ?? 0;
      }
      
      _fetchAndNavigateSplash(examId, item, name);
      return;
    }

    // 1. DEFAULT CHILDREN SUBMENU (Fallback)
    if (url.isNotEmpty) {
      Get.toNamed(
        '/dynamicMenu',
        arguments: AdController.applyNodeAdArgs({'endpoint': url, 'title': name, 'parentNavigation': nav}, item),
      );
    } else if (children != null && (children as List).isNotEmpty) {
      AdController.propagateAdToChildren(item, children);
      Get.toNamed(
        '/dynamicMenu',
        arguments: AdController.applyNodeAdArgs({'items': children, 'title': name, 'parentNavigation': nav}, item),
      );
    } else {
      // It's a leaf node. We need to pass keywords if any.
      List<String> keywords = [];
      if (item["keywords"] != null) {
        keywords = List<String>.from(item["keywords"]);
      } else if (item["keyword"] != null) {
        keywords = [item["keyword"].toString()];
      }
      if (keywords.isEmpty) {
        keywords = [name];
      }

      Get.delete<StudyController>();

      String routeName = nav.isNotEmpty ? nav : '/studyFull';
      if (!routeName.startsWith('/')) {
        routeName = '/$routeName';
      }

      Get.toNamed(routeName, arguments: AdController.applyNodeAdArgs({
        "title": name, 
        "keywords": keywords,
        "endpoint": url,
        "offlineDownload": itemOffline,
        "nodeId": itemNodeId,
        "rootKeyword": AuthController.instance.selectedCourseName.value.trim(),
        "hierarchyPath": [
          AuthController.instance.selectedCourseName.value.trim(),
          if (name.trim().isNotEmpty) name.trim(),
        ],
      }, item));
    }
  }

  Future<void> navigateExamCategory(dynamic item) async {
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

    final nav = item['navigation'] ?? '';
    final url = item['url'] ?? '';
    final String navLower = nav.toString().trim().toLowerCase();
    if (navLower == 'knowledgeflashcard' ||
        navLower == '/knowledgeflashcard' ||
        navLower == 'quickknowledgeflashcard' ||
        navLower == '/quickknowledgeflashcard') {
      Get.toNamed('/knowledgeFlashcard', arguments: AdController.applyNodeAdArgs({
        'title': item['name'] ?? 'Knowledge Flashcard',
      }, item));
    } else if (navLower == 'knowledgecapsule' || navLower == '/knowledgecapsule') {
      Get.toNamed('/knowledgeCapsule', arguments: AdController.applyNodeAdArgs({
        'title': item['name'] ?? 'Knowledge Capsule',
      }, item));
    } else if (navLower == 'exambattle' || navLower == '/exambattle') {
      Get.toNamed('/exambattle', arguments: AdController.applyNodeAdArgs({'title': item['name'] ?? ''}, item));
    } else if (nav.toLowerCase() == 'examcreate' || nav.toLowerCase() == '/examcreate') {
      Get.toNamed('/examcreate', arguments: AdController.applyNodeAdArgs({
        'endpoint': url,
        'keyword': item['keyword'] ?? item['name'] ?? '',
        'title': item['name'] ?? '',
      }, item));
    } else if ((nav == 'dynamicExamList' || nav == '/dynamicExamList') && url.isNotEmpty) {
      Get.toNamed('/dynamicExamList', arguments: AdController.applyNodeAdArgs({
        'endpoint': url,
        'title': item['name'] ?? '',
      }, item));
    } else if (nav.toLowerCase() == 'syllabusstudy' || nav.toLowerCase() == '/syllabusstudy') {
      List<String> keywords = [];
      if (item['keywords'] != null) {
        keywords = List<String>.from(item['keywords']);
      } else if (item['keyword'] != null) {
        keywords = [item['keyword'].toString()];
      }
      Get.toNamed('/syllabusstudy', arguments: AdController.applyNodeAdArgs({
        'title': item['name'] ?? 'Syllabus Book',
        'keywords': keywords,
        if (keywords.isNotEmpty) 'keyword': keywords.last,
      }, item));
    } else if (nav.toLowerCase() == 'todayinhistory' ||
        nav.toLowerCase() == '/todayinhistory' ||
        nav.toLowerCase() == 'today_in_history' ||
        nav.toLowerCase() == '/today_in_history') {
      List<String> keywords = [];
      if (item['keywords'] != null) {
        keywords = List<String>.from(item['keywords']);
      } else if (item['keyword'] != null) {
        keywords = [item['keyword'].toString()];
      }
      Get.toNamed('/todayinhistory', arguments: AdController.applyNodeAdArgs({
        'title': item['name'] ?? 'Today in History',
        'keywords': keywords,
        if (keywords.isNotEmpty) 'keyword': keywords.last,
      }, item));
    } else if (nav.toLowerCase() == 'quickcheck' || nav.toLowerCase() == '/quickcheck') {
      Get.toNamed('/quickcheck', arguments: AdController.applyNodeAdArgs({
        'node': item,
        'title': item['name'] ?? 'Quick Check',
        'exam_id': resolveNodeExamId(item),
      }, item));
    } else if (nav == 'studyMode' || nav == '/studyMode') {
      Get.toNamed('/studyMode', arguments: AdController.applyNodeAdArgs({
        'keyword': item['keyword'] ?? item['name'] ?? '',
        'title': item['name'] ?? '',
      }, item));
    } else if (nav == 'examstorypage' && url.isNotEmpty) {
      Get.toNamed('/examstorypage', arguments: AdController.applyNodeAdArgs({'endpoint': url, 'title': item['name'] ?? ''}, item));
    } else if (item['children'] != null &&
        (item['children'] as List).isNotEmpty) {
      Get.toNamed('/home', arguments: {'tab': 1});
    }
  }

  void navigateStudy(dynamic item) {
    Get.toNamed('/home', arguments: {'tab': 2});
  }

  void _handleNewsNode(dynamic newsNode) {
    if (newsNode != null && newsNode['url'] != null) {
      String newsUrl = newsNode['url'].toString();
      if (!newsUrl.startsWith('http')) {
        newsUrl = "${AppConfig.baseUrl}$newsUrl";
      }
      if (!newsUrl.endsWith('/')) {
        newsUrl = "$newsUrl/";
      }
      Get.find<NewsController>().fetchNews(newsUrl);
    }
  }

  Map<String, dynamic>? findExamByName(String name, [List? list]) {
    final searchList = list ?? examCategories;
    for (var item in searchList) {
      String itemName = (item['specialization'] ?? item['name'] ?? "")
          .toString()
          .toLowerCase();
      if (itemName == name.toLowerCase())
        return Map<String, dynamic>.from(item);
      if (item['children'] != null && item['children'] is List) {
        final found = findExamByName(name, item['children']);
        if (found != null) return found;
      }
    }
    return null;
  }

  Future<void> _fetchAndNavigateSplash(int examId, dynamic item, String fallbackTitle) async {
    Get.dialog(Center(child: CircularProgressIndicator(color: const Color(0xFF1B8A4E))), barrierDismissible: false);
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
        final Map<String, dynamic> data = jsonDecode(res.body);
        final exam = Exam.fromDetailJson(
          data,
          examId: examId,
          fallbackItem: item,
          fallbackTitle: fallbackTitle,
        );
        Get.back(); // Remove loading dialog
        Get.toNamed('/examSplash', arguments: {'exam': exam});
      } else {
        Get.back();
        Get.snackbar("Notice", "Exam content not available");
      }
    } catch (_) {
      Get.back();
      Get.snackbar("Error", "Network error loading exam");
    }
  }
}
