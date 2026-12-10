import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'app_theme.dart';
import 'auth_controller.dart';
import 'tree_service.dart';

/// Stores downloaded syllabus book + topic JSON packs in SharedPreferences
/// so students can open saved books and lessons completely offline.
class SyllabusOfflineStore {
  SyllabusOfflineStore._();

  static const String _indexKey = 'syllabus_offline_pack_index_v1';
  static String _packKey(int rootId) => 'syllabus_offline_pack_data_$rootId';

  static Future<void> savePack(int rootId, Map<String, dynamic> pack) async {
    if (rootId <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_packKey(rootId), jsonEncode(pack));

    final List<Map<String, dynamic>> idx = await listSavedPacks();
    idx.removeWhere((e) => (int.tryParse((e['root_id'] ?? 0).toString()) ?? 0) == rootId);
    idx.insert(0, {
      'root_id': rootId,
      'root_keyword': (pack['root_keyword'] ?? '').toString(),
      'topics_count': pack['topics_count'] ?? 0,
      'downloaded_at': (pack['downloaded_at'] ?? DateTime.now().toIso8601String()).toString(),
    });
    await prefs.setString(_indexKey, jsonEncode(idx));
  }

  static Future<bool> hasPack(int rootId) async {
    if (rootId <= 0) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey(_packKey(rootId));
  }

  static Future<Map<String, dynamic>?> _loadRawPack(int rootId) async {
    if (rootId <= 0) return null;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_packKey(rootId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> getBook(int rootId) async {
    final pack = await _loadRawPack(rootId);
    final book = pack?['book'];
    return book is Map ? Map<String, dynamic>.from(book) : null;
  }

  static Future<Map<String, dynamic>?> getBookByKeyword(String keyword) async {
    final clean = keyword.trim().toLowerCase();
    if (clean.isEmpty) return null;
    final packs = await listSavedPacks();
    for (final p in packs) {
      if ((p['root_keyword'] ?? '').toString().trim().toLowerCase() == clean) {
        final rid = int.tryParse((p['root_id'] ?? 0).toString()) ?? 0;
        return getBook(rid);
      }
    }
    return null;
  }

  static Future<Map<String, dynamic>?> getTopic(int rootId, int topicId) async {
    final pack = await _loadRawPack(rootId);
    final topics = pack?['topics'];
    if (topics is Map && topics['$topicId'] is Map) {
      return Map<String, dynamic>.from(topics['$topicId']);
    }
    return null;
  }

  static Future<List<Map<String, dynamic>>> listSavedPacks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_indexKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<void> removePack(int rootId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_packKey(rootId));
    final idx = await listSavedPacks();
    idx.removeWhere((e) => (int.tryParse((e['root_id'] ?? 0).toString()) ?? 0) == rootId);
    await prefs.setString(_indexKey, jsonEncode(idx));
  }
}

/// Permanent offline download store for any node-enabled section:
/// Study topics/folders, Timeline, Search/Summary, and Today in History.
class SectionOfflineStore {
  SectionOfflineStore._();

  static const String _indexKey = 'section_offline_pack_index_v1';
  static const String _packPrefix = 'section_offline_pack_v1_';

  static String _storageKey(String packId) {
    int h1 = 0x811c9dc5;
    int h2 = 0x01000193;
    for (int i = 0; i < packId.length; i++) {
      final c = packId.codeUnitAt(i);
      h1 = ((h1 ^ c) * 0x01000193) & 0x7fffffff;
      h2 = ((h2 + (c * (i + 1))) * 0x85ebca6b) & 0x7fffffff;
    }
    return '$_packPrefix${h1.toRadixString(16)}_${h2.toRadixString(16)}';
  }

  static bool _isTruthyFlag(dynamic val) =>
      val == true || val == 'true' || val == 1 || val == '1';

  /// Checks whether offline download is enabled via:
  /// 1) explicit route arg (`offlineDownload`),
  /// 2) node payload (`item['offline_download']`), or
  /// 3) matching node / ancestor node in [TreeService.fullTree].
  static bool isNodeOfflineEnabled({
    dynamic item,
    bool? explicitFlag,
    List<String> navHints = const <String>[],
    String? title,
    List<String> keywords = const <String>[],
    int nodeId = 0,
  }) {
    if (explicitFlag != null) return explicitFlag;
    if (item is Map && _isTruthyFlag(item['offline_download'])) return true;
    if (!Get.isRegistered<TreeService>()) return false;

    final tree = TreeService.instance.fullTree;
    if (tree.isEmpty) return false;

    final int? parsedItemId =
        item is Map ? int.tryParse((item['id'] ?? '').toString()) : null;
    final int targetId =
        nodeId > 0 ? nodeId : (parsedItemId != null && parsedItemId > 0 ? parsedItemId : 0);
    final cleanTitle = (title ?? '').trim().toLowerCase();
    final kwSet = keywords
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();

    bool? walkById(List nodes, bool ancestorEnabled) {
      for (final raw in nodes) {
        if (raw is! Map) continue;
        final bool selfEnabled = _isTruthyFlag(raw['offline_download']);
        final bool effective = ancestorEnabled || selfEnabled;
        final int nid = int.tryParse((raw['id'] ?? '').toString()) ?? 0;
        if (nid == targetId) return effective;
        if (raw['children'] is List && (raw['children'] as List).isNotEmpty) {
          final res = walkById(raw['children'] as List, effective);
          if (res != null) return res;
        }
      }
      return null;
    }

    if (targetId > 0) {
      return walkById(tree, false) ??
          (item is Map && _isTruthyFlag(item['offline_download']));
    }

    bool walkByNameOrKw(List nodes, bool ancestorEnabled) {
      for (final raw in nodes) {
        if (raw is! Map) continue;
        final bool selfEnabled = _isTruthyFlag(raw['offline_download']);
        final bool effective = ancestorEnabled || selfEnabled;

        final String name = (raw['name'] ?? '').toString().trim().toLowerCase();
        final List<String> nodeKws = (raw['keywords'] is List)
            ? (raw['keywords'] as List)
                .map((e) => e.toString().trim().toLowerCase())
                .where((e) => e.isNotEmpty)
                .toList()
            : <String>[];

        if (effective) {
          if (cleanTitle.isNotEmpty && name == cleanTitle) return true;
          if (kwSet.isNotEmpty &&
              (kwSet.contains(name) || nodeKws.any((k) => kwSet.contains(k)))) {
            return true;
          }
        }

        if (raw['children'] is List && (raw['children'] as List).isNotEmpty) {
          if (walkByNameOrKw(raw['children'] as List, effective)) return true;
        }
      }
      return false;
    }

    return walkByNameOrKw(tree, false);
  }

  /// Auto-resolves whether offline download is enabled for the active route/page
  /// from `Get.arguments` (`offlineDownload`) or matching nodes in `TreeService`.
  static bool isCurrentRouteOfflineEnabled({String? title}) {
    final args = Get.arguments;
    bool? explicitFlag;
    int nodeId = 0;
    final List<String> kws = [];
    String? argTitle = title;
    if (args is Map) {
      if (args.containsKey('offlineDownload') && args['offlineDownload'] != null) {
        explicitFlag = _isTruthyFlag(args['offlineDownload']);
      }
      nodeId = int.tryParse((args['nodeId'] ?? args['id'] ?? 0).toString()) ?? 0;
      if (args['title'] != null && args['title'].toString().trim().isNotEmpty) {
        argTitle = args['title'].toString().trim();
      }
      if (args['keyword'] != null && args['keyword'].toString().trim().isNotEmpty) {
        kws.add(args['keyword'].toString().trim());
      }
      if (args['keywords'] is List) {
        for (final k in (args['keywords'] as List)) {
          final s = k.toString().trim();
          if (s.isNotEmpty) kws.add(s);
        }
      }
    }
    if (explicitFlag != null) return explicitFlag;
    final routeName = Get.currentRoute.trim().replaceFirst(RegExp(r'^/'), '');
    if (routeName == 'offlineDownloads' || routeName == 'home' || routeName == 'login') {
      return false;
    }
    return isNodeOfflineEnabled(
      nodeId: nodeId,
      title: argTitle,
      keywords: kws,
    );
  }

  static String inferPackTypeForRoute([String? route]) {
    final r = (route ?? Get.currentRoute).trim().toLowerCase();
    if (r.contains('timeline')) return 'timeline';
    if (r.contains('today')) return 'today_in_history';
    if (r.contains('keywordsearch') || r.contains('keywordsummary') || r.contains('searchparent')) {
      return 'search';
    }
    if (r.contains('study') || r.contains('parentnavigation') || r.contains('masterkeyword')) {
      return 'study';
    }
    return 'page';
  }

  static String buildPackId({
    required String packType,
    String title = '',
    List<String> keywords = const <String>[],
    int nodeId = 0,
    String rootKeyword = '',
    String route = '',
    String endpointUrl = '',
  }) {
    final normKws = keywords
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .join('|');
    if (packType == 'timeline') {
      return 'timeline:${normKws.isNotEmpty ? normKws : (title.trim().isNotEmpty ? title.trim().toLowerCase() : 'all')}';
    }
    if (packType == 'search') {
      return 'search:${normKws.isNotEmpty ? normKws : (rootKeyword.trim().isNotEmpty ? rootKeyword.trim().toLowerCase() : 'global')}';
    }
    if (packType == 'today_in_history') {
      return 'tih:${normKws.isNotEmpty ? normKws : (title.trim().isNotEmpty ? title.trim().toLowerCase() : 'today')}';
    }
    if (packType == 'page') {
      final cleanEp = endpointUrl.trim().toLowerCase();
      final cleanRoute = route.trim().toLowerCase();
      return 'page:${nodeId > 0 ? nodeId : (cleanEp.isNotEmpty ? cleanEp : (normKws.isNotEmpty ? '$cleanRoute:$normKws' : '$cleanRoute:${title.trim().toLowerCase()}'))}';
    }
    return 'study:${nodeId > 0 ? nodeId : (normKws.isNotEmpty ? normKws : title.trim().toLowerCase())}';
  }

  static Future<void> savePack(
    String packId,
    Map<String, dynamic> pack, {
    String? route,
    List<String>? keywords,
    String? endpointUrl,
  }) async {
    if (packId.trim().isEmpty) return;
    final prefs = await AppHttpClient.getPrefs();
    final stKey = _storageKey(packId);
    await prefs.setString(stKey, jsonEncode(pack));

    final idx = await listSavedPacks();
    idx.removeWhere((e) => (e['pack_id'] ?? '').toString() == packId);
    idx.insert(0, {
      'pack_id': packId,
      'pack_type': (pack['pack_type'] ?? 'study').toString(),
      'title': (pack['title'] ?? 'Offline Pack').toString(),
      'items_count': pack['items_count'] ?? 0,
      'questions_count': pack['questions_count'] ?? 0,
      'downloaded_at':
          (pack['downloaded_at'] ?? DateTime.now().toIso8601String()).toString(),
      if (route != null && route.isNotEmpty) 'route': route,
      if (keywords != null && keywords.isNotEmpty) 'keywords': keywords,
      if (endpointUrl != null && endpointUrl.isNotEmpty) 'endpoint': endpointUrl,
    });
    await prefs.setString(_indexKey, jsonEncode(idx));
  }

  static Future<bool> hasPack(String packId) async {
    if (packId.trim().isEmpty) return false;
    final prefs = await AppHttpClient.getPrefs();
    return prefs.containsKey(_storageKey(packId));
  }

  static Future<List<Map<String, dynamic>>> listSavedPacks() async {
    final prefs = await AppHttpClient.getPrefs();
    final raw = prefs.getString(_indexKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<Map<String, dynamic>?> loadPack(String packId) async {
    if (packId.trim().isEmpty) return null;
    final prefs = await AppHttpClient.getPrefs();
    final raw = prefs.getString(_storageKey(packId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = await AppHttpClient.decodeJsonAsync(
        Uint8List.fromList(utf8.encode(raw)),
      );
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> removePack(String packId) async {
    final prefs = await AppHttpClient.getPrefs();
    await prefs.remove(_storageKey(packId));
    await AppHttpClient.unpinOfflineVaultPack(packId);
    final idx = await listSavedPacks();
    idx.removeWhere((e) => (e['pack_id'] ?? '').toString() == packId);
    await prefs.setString(_indexKey, jsonEncode(idx));
  }

  static Future<Map<String, dynamic>?> downloadAndSave({
    required String packType,
    required String title,
    List<String> keywords = const <String>[],
    int nodeId = 0,
    String rootKeyword = '',
    List<String> hierarchyPath = const <String>[],
    String? route,
    String endpointUrl = '',
  }) async {
    final activeRoute = (route != null && route.trim().isNotEmpty)
        ? route.trim()
        : Get.currentRoute.trim();
    final fallbackPackId = buildPackId(
      packType: packType,
      title: title,
      keywords: keywords,
      nodeId: nodeId,
      rootKeyword: rootKeyword,
      route: activeRoute,
      endpointUrl: endpointUrl,
    );

    String resolvedEndpoint = endpointUrl.trim();
    if (resolvedEndpoint.isNotEmpty && !resolvedEndpoint.startsWith('http')) {
      resolvedEndpoint = '${AppConfig.baseUrl}$resolvedEndpoint';
    }

    // 1. Always pin recent HTTP payloads for this route + optional endpoint URL
    final pinnedCount = await AppHttpClient.pinRouteRequestsForOffline(
      fallbackPackId,
      activeRoute,
      fallbackEndpointUrl: resolvedEndpoint,
    );

    // 2. Fetch structured multi-topic bundle when using core content types
    if (packType != 'page') {
      try {
        final res = await AppHttpClient.postJson(
          Uri.parse(AppConfig.offlineSectionPack),
          body: {
            'pack_type': packType,
            'title': title,
            'keywords': keywords,
            if (nodeId > 0) 'node_id': nodeId,
            if (rootKeyword.isNotEmpty) 'root_keyword': rootKeyword,
            if (hierarchyPath.isNotEmpty) 'hierarchy_path': hierarchyPath,
          },
          timeout: const Duration(seconds: 60),
        );
        if (res.statusCode == 200) {
          final decoded = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
          if (decoded is Map && decoded['status'] == 'success') {
            final pack = Map<String, dynamic>.from(decoded);
            final serverPackId = (pack['pack_id'] ?? '').toString().trim();
            final effectiveId = serverPackId.isNotEmpty ? serverPackId : fallbackPackId;
            if (effectiveId != fallbackPackId && pinnedCount > 0) {
              await AppHttpClient.pinRouteRequestsForOffline(
                effectiveId,
                activeRoute,
                fallbackEndpointUrl: resolvedEndpoint,
              );
            }
            await savePack(
              effectiveId,
              pack,
              route: activeRoute,
              keywords: keywords,
              endpointUrl: endpointUrl.trim(),
            );
            return pack;
          }
        }
      } catch (_) {}
    }

    // 3. Generic route / future page fallback: save pinned HTTP snapshot pack
    if (pinnedCount > 0 || resolvedEndpoint.isNotEmpty) {
      final genericPack = <String, dynamic>{
        'status': 'success',
        'pack_type': packType == 'page' ? 'page' : packType,
        'pack_id': fallbackPackId,
        'title': title,
        'items_count': pinnedCount,
        'downloaded_at': DateTime.now().toIso8601String(),
        'route': activeRoute,
        if (endpointUrl.trim().isNotEmpty) 'endpoint': endpointUrl.trim(),
      };
      await savePack(
        fallbackPackId,
        genericPack,
        route: activeRoute,
        keywords: keywords,
        endpointUrl: endpointUrl.trim(),
      );
      return genericPack;
    }
    return null;
  }

  static Future<Map<String, dynamic>?> findStudyTopic(String keyword) async {
    final clean = keyword.trim().toLowerCase();
    if (clean.isEmpty) return null;
    final idx = await listSavedPacks();
    for (final meta in idx) {
      final t = (meta['pack_type'] ?? '').toString();
      if (t != 'study' && t != 'search') continue;
      final pack = await loadPack((meta['pack_id'] ?? '').toString());
      if (pack == null) continue;
      final topics = pack['topics'];
      if (topics is Map) {
        if (topics[clean] is Map) return Map<String, dynamic>.from(topics[clean]);
        for (final entry in topics.entries) {
          final k = entry.key.toString().toLowerCase();
          if (k == clean || k.contains(clean) || clean.contains(k)) {
            if (entry.value is Map) return Map<String, dynamic>.from(entry.value);
          }
        }
      }
      final summaries = pack['summaries'];
      if (summaries is Map && summaries[clean] is Map) {
        return Map<String, dynamic>.from(summaries[clean]);
      }
    }
    return null;
  }

  static Future<Map<String, dynamic>?> findSearchSummary(String keyword) async {
    final clean = keyword.trim().toLowerCase();
    if (clean.isEmpty) return null;
    final idx = await listSavedPacks();
    for (final meta in idx) {
      final pack = await loadPack((meta['pack_id'] ?? '').toString());
      if (pack == null) continue;
      final summaries = pack['summaries'];
      if (summaries is Map) {
        if (summaries[clean] is Map) return Map<String, dynamic>.from(summaries[clean]);
        for (final entry in summaries.entries) {
          if (entry.key.toString().toLowerCase().contains(clean) && entry.value is Map) {
            return Map<String, dynamic>.from(entry.value);
          }
        }
      }
      final topics = pack['topics'];
      if (topics is Map && topics[clean] is Map) {
        return Map<String, dynamic>.from(topics[clean]);
      }
    }
    return null;
  }

  static Future<List<dynamic>?> findSearchQuestions(List<String> keywords) async {
    final cleanList = keywords
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();
    if (cleanList.isEmpty) return null;
    final comboKey = (List<String>.from(cleanList)..sort()).join('|');

    final idx = await listSavedPacks();
    for (final meta in idx) {
      final t = (meta['pack_type'] ?? '').toString();
      if (t != 'search' && t != 'study') continue;
      final pack = await loadPack((meta['pack_id'] ?? '').toString());
      if (pack == null) continue;

      final qByKey = pack['questions_by_key'];
      if (qByKey is Map && qByKey[comboKey] is List) {
        return List<dynamic>.from(qByKey[comboKey]);
      }
      if (cleanList.length == 1 && qByKey is Map && qByKey[cleanList.first] is List) {
        return List<dynamic>.from(qByKey[cleanList.first]);
      }

      final topics = pack['topics'];
      if (topics is Map && topics[cleanList.last] is Map) {
        final qs = (topics[cleanList.last] as Map)['questions'];
        if (qs is List && qs.isNotEmpty) return List<dynamic>.from(qs);
      }

      // Filter bundled questions locally matching all requested keywords
      final allQs = pack['questions'];
      if (allQs is List && allQs.isNotEmpty) {
        final matched = allQs.where((q) {
          if (q is! Map) return false;
          final hay = [
            q['question'] ?? '',
            q['questionmanglish'] ?? '',
            q['answer'] ?? '',
            q['description'] ?? '',
            q['category'] ?? '',
            if (q['keywords'] is List) (q['keywords'] as List).join(' '),
          ].join(' ').toLowerCase();
          return cleanList.every((kw) => hay.contains(kw));
        }).toList();
        if (matched.isNotEmpty) return matched;
      }
    }
    return null;
  }

  static Future<List<dynamic>?> findTimeline(String keyword) async {
    final clean = keyword.trim().toLowerCase();
    final idx = await listSavedPacks();
    for (final meta in idx) {
      if ((meta['pack_type'] ?? '').toString() != 'timeline') continue;
      final pack = await loadPack((meta['pack_id'] ?? '').toString());
      if (pack == null) continue;
      final timelines = pack['timelines'];
      if (timelines is Map) {
        if (clean.isNotEmpty && timelines[clean] is Map) {
          final tl = (timelines[clean] as Map)['timeline'];
          if (tl is List) return List<dynamic>.from(tl);
        }
        for (final entry in timelines.entries) {
          final k = entry.key.toString().toLowerCase();
          if ((clean.isEmpty || k.contains(clean) || clean.contains(k)) &&
              entry.value is Map &&
              (entry.value as Map)['timeline'] is List) {
            return List<dynamic>.from((entry.value as Map)['timeline']);
          }
        }
      }
    }
    return null;
  }

  static Future<Map<String, dynamic>?> findTodayInHistory({
    String keyword = '',
    String title = '',
  }) async {
    final idx = await listSavedPacks();
    for (final meta in idx) {
      if ((meta['pack_type'] ?? '').toString() != 'today_in_history') continue;
      final pack = await loadPack((meta['pack_id'] ?? '').toString());
      if (pack == null) continue;
      final pTitle = (pack['title'] ?? '').toString().trim().toLowerCase();
      if (title.isNotEmpty && pTitle != title.trim().toLowerCase() && keyword.isEmpty) {
        continue;
      }
      if (pack['data'] is Map) {
        return Map<String, dynamic>.from(pack);
      }
    }
    return null;
  }
}

/// Reusable AppBar download button styled after LDC Syllabus Study's offline download icon.
class OfflineDownloadButton extends StatefulWidget {
  final String packType;
  final String title;
  final List<String> keywords;
  final int nodeId;
  final String rootKeyword;
  final List<String> hierarchyPath;
  final String? route;
  final String endpointUrl;
  final Color iconColor;

  const OfflineDownloadButton({
    super.key,
    required this.packType,
    required this.title,
    this.keywords = const <String>[],
    this.nodeId = 0,
    this.rootKeyword = '',
    this.hierarchyPath = const <String>[],
    this.route,
    this.endpointUrl = '',
    this.iconColor = AppTheme.primary,
  });

  @override
  State<OfflineDownloadButton> createState() => _OfflineDownloadButtonState();
}

class _OfflineDownloadButtonState extends State<OfflineDownloadButton> {
  bool _saved = false;
  bool _downloading = false;

  String get _packId => SectionOfflineStore.buildPackId(
        packType: widget.packType,
        title: widget.title,
        keywords: widget.keywords,
        nodeId: widget.nodeId,
        rootKeyword: widget.rootKeyword,
        route: widget.route ?? '',
        endpointUrl: widget.endpointUrl,
      );

  @override
  void initState() {
    super.initState();
    _checkSaved();
  }

  @override
  void didUpdateWidget(covariant OfflineDownloadButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title ||
        oldWidget.nodeId != widget.nodeId ||
        oldWidget.keywords.join(',') != widget.keywords.join(',')) {
      _checkSaved();
    }
  }

  Future<void> _checkSaved() async {
    final has = await SectionOfflineStore.hasPack(_packId);
    if (mounted) setState(() => _saved = has);
  }

  Future<void> _download() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      final pack = await SectionOfflineStore.downloadAndSave(
        packType: widget.packType,
        title: widget.title,
        keywords: widget.keywords,
        nodeId: widget.nodeId,
        rootKeyword: widget.rootKeyword,
        hierarchyPath: widget.hierarchyPath,
        route: widget.route,
        endpointUrl: widget.endpointUrl,
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        if (pack != null) _saved = true;
      });
      if (pack != null) {
        final cnt = pack['items_count'] ?? 0;
        Get.snackbar(
          'Saved Offline ✓',
          '${widget.title} ($cnt items) downloaded for offline use!',
          snackPosition: SnackPosition.BOTTOM,
        );
      } else {
        Get.snackbar(
          'Download Failed',
          'Could not download "${widget.title}" offline pack.',
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (_) {
      if (mounted) setState(() => _downloading = false);
      Get.snackbar(
        'Download Error',
        'Check your connection and try again.',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  void _onTap() {
    if (!_saved) {
      _download();
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('${widget.title} (Offline)'),
        content: const Text('This section is saved for offline reading.'),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await SectionOfflineStore.removePack(_packId);
              if (mounted) setState(() => _saved = false);
              Get.snackbar('Removed', 'Offline copy deleted.', snackPosition: SnackPosition.BOTTOM);
            },
            child: const Text('Remove', style: TextStyle(color: Color(0xFFDC2626))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primary, foregroundColor: Colors.white),
            onPressed: () {
              Navigator.of(ctx).pop();
              _download();
            },
            child: const Text('Update Now'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: _saved ? 'Saved Offline (Tap to Update/Remove)' : 'Download Offline',
      onPressed: _downloading ? null : _onTap,
      icon: _downloading
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2, color: widget.iconColor),
            )
          : Icon(
              _saved ? Icons.offline_pin_rounded : Icons.download_for_offline_outlined,
              color: _saved ? const Color(0xFF16A34A) : widget.iconColor,
            ),
    );
  }
}

/// Non-blocking study streak & XP tracker.
class StudyStreakHelper {
  StudyStreakHelper._();

  static Future<void> recordActivity(
    String action, {
    int points = 10,
    String course = '',
  }) async {
    try {
      if (!Get.isRegistered<AuthController>()) return;
      final auth = AuthController.instance;
      final uid = auth.userId.value;
      if (uid <= 0) return;

      final resolvedCourse = course.trim().isNotEmpty
          ? course.trim()
          : auth.selectedCourseName.value.trim();

      await AppHttpClient.postJson(
        Uri.parse(AppConfig.studyStreak),
        body: {
          'userid': uid,
          'action': action,
          'points': points,
          'course': resolvedCourse,
        },
        timeout: const Duration(seconds: 6),
      );
    } catch (_) {
      // Streak sync is best-effort and never blocks study UX
    }
  }
}

/// Reusable bottom sheet letting students report a question or note correction.
class ContentReportSheet {
  ContentReportSheet._();

  static const List<String> _reasons = [
    'Wrong Answer / Key',
    'Typo / Spelling Error',
    'Outdated Information',
    'Wrong Topic Mapping',
    'Other',
  ];

  static void show(
    BuildContext context, {
    required String targetType,
    required int targetId,
    String topicName = '',
    String rootKeyword = '',
  }) {
    String selectedReason = _reasons.first;
    final TextEditingController noteCtrl = TextEditingController();
    bool submitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                16,
                18,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.flag_rounded, color: Color(0xFFDC2626), size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Report Issue (${targetType == 'question' ? 'Question' : 'Study Note'})',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textDark,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  if (topicName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        topicName,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textMid,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _reasons.map((r) {
                      final active = selectedReason == r;
                      return ChoiceChip(
                        selected: active,
                        label: Text(r),
                        onSelected: (_) => setModalState(() => selectedReason = r),
                        selectedColor: const Color(0xFFFEE2E2),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: active ? const Color(0xFF991B1B) : AppTheme.textMid,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: 'Describe the correction (optional)...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      contentPadding: const EdgeInsets.all(12),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: submitting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send_rounded, size: 17),
                      label: Text(submitting ? 'Submitting...' : 'Submit Report'),
                      onPressed: submitting
                          ? null
                          : () async {
                              setModalState(() => submitting = true);
                              try {
                                final uid = Get.isRegistered<AuthController>()
                                    ? AuthController.instance.userId.value
                                    : 0;
                                final res = await AppHttpClient.postJson(
                                  Uri.parse(AppConfig.reportIssue),
                                  body: {
                                    'userid': uid,
                                    'target_type': targetType,
                                    'target_id': targetId,
                                    'topic_name': topicName,
                                    'root_keyword': rootKeyword,
                                    'reason': selectedReason,
                                    'comment': noteCtrl.text.trim(),
                                  },
                                );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (res.statusCode == 200) {
                                  Get.snackbar(
                                    'Reported',
                                    'Thank you! Our team will review this correction.',
                                    snackPosition: SnackPosition.BOTTOM,
                                  );
                                }
                              } catch (_) {
                                if (ctx.mounted) {
                                  setModalState(() => submitting = false);
                                }
                              }
                            },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
