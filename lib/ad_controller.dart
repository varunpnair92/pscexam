import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'admob_platform.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'ad_model.dart';
import 'auth_controller.dart';
import 'exam_model.dart';
import 'tree_service.dart';

class AdController extends GetxController {
  static AdController get instance => Get.find();

  var ads = <AdModel>[].obs;
  final RxSet<int> unlockedExamIds = <int>{}.obs;
  var _shownThisSession = false;

  // Global AdMob config fetched from /api/ad-settings/
  var admobEnabled = true.obs;
  var bannerAndroidId = 'ca-app-pub-3940256099942544/6300978111'.obs;
  var interstitialAndroidId = 'ca-app-pub-3940256099942544/1033173712'.obs;
  var bannerIosId = 'ca-app-pub-3940256099942544/2934735716'.obs;
  var interstitialIosId = 'ca-app-pub-3940256099942544/4411468910'.obs;
  var adSettingsLoaded = false.obs;

  DateTime? _lastInterstitialShownAt;
  static const Duration _interstitialCooldown = Duration(seconds: 90);

  @override
  void onInit() {
    super.onInit();
    fetchAdSettings();
    if (Get.isRegistered<AuthController>()) {
      ever(AuthController.instance.isLoggedIn, (_) {
        unlockedExamIds.clear();
        fetchAdSettings(force: true);
      });
    }
    // ⏱️ Start a 1-minute timer for the first auto-check after app launch
    Future.delayed(const Duration(minutes: 1), () {
      fetchAndShowAd();
    });
  }

  var isLoading = false;

  String get activeBannerUnitId {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return bannerIosId.value;
    }
    return bannerAndroidId.value;
  }

  String get activeInterstitialUnitId {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return interstitialIosId.value;
    }
    return interstitialAndroidId.value;
  }

  Future<void> fetchAdSettings({bool force = false}) async {
    try {
      final auth = AuthController.instance;
      String url = AppConfig.adSettings;
      if (auth.isLoggedIn.value && auth.userId.value > 0) {
        url += "?userid=${auth.userId.value}";
      }
      final res = await AppHttpClient.get(
        Uri.parse(url),
        forceRefresh: force,
        ttl: const Duration(minutes: 10),
        timeout: const Duration(seconds: 8),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map) {
          admobEnabled.value = data['admob_enabled'] != false;
          final ba = (data['admob_banner_android'] ?? '').toString().trim();
          final ia = (data['admob_interstitial_android'] ?? '').toString().trim();
          final bi = (data['admob_banner_ios'] ?? '').toString().trim();
          final ii = (data['admob_interstitial_ios'] ?? '').toString().trim();
          if (ba.isNotEmpty) bannerAndroidId.value = ba;
          if (ia.isNotEmpty) interstitialAndroidId.value = ia;
          if (bi.isNotEmpty) bannerIosId.value = bi;
          if (ii.isNotEmpty) interstitialIosId.value = ii;

          if (data.containsKey('user_no_ads')) {
            final serverNoAds = data['user_no_ads'] == true;
            if (auth.noAds.value != serverNoAds) {
              auth.noAds.value = serverNoAds;
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool('no_ads', serverNoAds);
            }
          }
          adSettingsLoaded.value = true;
        }
      }
    } catch (_) {
      // Keep default/cached AdMob config silently on offline launch
    }
  }

  /// Resolves `{show: bool, format: String}` for a node or current route.
  /// Strict rule: `AuthController.instance.noAds.value == true` ALWAYS disables ads.
  Map<String, dynamic> resolveNodeAdConfig({
    dynamic item,
    bool? explicitShow,
    String? explicitFormat,
    List<String> navHints = const <String>[],
    String? title,
    List<String> keywords = const <String>[],
    int nodeId = 0,
  }) {
    final auth = AuthController.instance;
    if (auth.noAds.value || !admobEnabled.value) {
      return const {'show': false, 'format': 'banner'};
    }

    if (explicitShow == false) {
      return const {'show': false, 'format': 'banner'};
    }

    if (item != null) {
      final bool show = auth.canShowAdsForNode(item);
      if (show) {
        return {'show': true, 'format': auth.resolveNodeAdFormat(item)};
      }
    }

    if (explicitShow == true) {
      final fmt = (explicitFormat ?? 'banner').toLowerCase().trim();
      return {'show': true, 'format': fmt.isEmpty ? 'banner' : fmt};
    }

    final int targetId = nodeId > 0
        ? nodeId
        : (item is Map ? (int.tryParse((item['id'] ?? 0).toString()) ?? 0) : 0);
    if (item is Map && targetId <= 0 && item.containsKey('should_show_ad')) {
      return const {'show': false, 'format': 'banner'};
    }

    if (!Get.isRegistered<TreeService>()) {
      return const {'show': false, 'format': 'banner'};
    }

    final tree = TreeService.instance.fullTree;
    if (tree.isEmpty) {
      return const {'show': false, 'format': 'banner'};
    }

    final String cleanTitle = (title ?? '').trim().toLowerCase();
    final Set<String> hintSet = navHints
        .map((e) => e.trim().toLowerCase().replaceFirst(RegExp(r'^/'), ''))
        .where((e) => e.isNotEmpty)
        .toSet();
    final Set<String> kwSet = keywords
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();

    Map<String, dynamic>? walkById(
      List nodes,
      bool ancestorShow,
      String ancestorFormat,
    ) {
      for (final raw in nodes) {
        if (raw is! Map) continue;
        final bool selfShow = auth.canShowAdsForNode(raw);
        final String selfFormat = auth.resolveNodeAdFormat(raw);
        final bool effectiveShow = selfShow || ancestorShow;
        final String effectiveFormat = selfShow ? selfFormat : ancestorFormat;
        final int nid = int.tryParse((raw['id'] ?? 0).toString()) ?? 0;

        if (nid == targetId) {
          return effectiveShow
              ? {'show': true, 'format': effectiveFormat}
              : const {'show': false, 'format': 'banner'};
        }
        if (raw['children'] is List && (raw['children'] as List).isNotEmpty) {
          final found =
              walkById(raw['children'] as List, effectiveShow, effectiveFormat);
          if (found != null) return found;
        }
      }
      return null;
    }

    if (targetId > 0) {
      return walkById(tree, false, 'banner') ??
          const {'show': false, 'format': 'banner'};
    }

    // Only dedicated home root markers can match via hintSet; generic
    // navigation values like 'studyFull' or 'syllabusstudy' must never leak ads
    // from one node onto unrelated nodes.
    final bool isHomeLookup = hintSet.contains('home') || hintSet.contains('apphome');

    Map<String, dynamic>? walkByNameOrKw(
      List nodes,
      bool ancestorShow,
      String ancestorFormat,
    ) {
      for (final raw in nodes) {
        if (raw is! Map) continue;
        final bool selfShow = auth.canShowAdsForNode(raw);
        final String selfFormat = auth.resolveNodeAdFormat(raw);
        final bool effectiveShow = selfShow || ancestorShow;
        final String effectiveFormat = selfShow ? selfFormat : ancestorFormat;

        final String name = (raw['name'] ?? '').toString().trim().toLowerCase();
        final List<String> nodeKws = (raw['keywords'] is List)
            ? (raw['keywords'] as List)
                .map((e) => e.toString().trim().toLowerCase())
                .where((e) => e.isNotEmpty)
                .toList()
            : <String>[];

        if (effectiveShow) {
          if (isHomeLookup && (name == 'home' || name == 'apphome')) {
            return {'show': true, 'format': effectiveFormat};
          }
          if (cleanTitle.isNotEmpty && name == cleanTitle) {
            return {'show': true, 'format': effectiveFormat};
          }
          if (kwSet.isNotEmpty &&
              (kwSet.contains(name) || nodeKws.any((k) => kwSet.contains(k)))) {
            return {'show': true, 'format': effectiveFormat};
          }
        }

        if (raw['children'] is List && (raw['children'] as List).isNotEmpty) {
          final found = walkByNameOrKw(
              raw['children'] as List, effectiveShow, effectiveFormat);
          if (found != null) return found;
        }
      }
      return null;
    }

    return walkByNameOrKw(tree, false, 'banner') ??
        const {'show': false, 'format': 'banner'};
  }

  /// Triggers an AdMob interstitial if enabled for the node/user and off cooldown.
  Future<bool> ensureNodeUnlocked(dynamic item) async {
    if (item is! Map) return true;
    if (item['is_ad_locked'] != true) return true;
    final auth = AuthController.instance;
    if (auth.noAds.value) return true;

    final String nodeName = (item['name'] ?? 'This Section').toString();
    final int nodeId = int.tryParse((item['id'] ?? 0).toString()) ?? 0;

    final bool? unlocked = await Get.dialog<bool>(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.lock_outline_rounded, color: Color(0xFFD97706)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Unlock $nodeName',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: const Text(
          'Watch a short ad to unlock this section across Study, Search & Exam.',
          style: TextStyle(fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1B8A4E),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              Get.dialog(
                const Center(child: CircularProgressIndicator(color: Color(0xFF1B8A4E))),
                barrierDismissible: false,
              );
              try {
                if (admobEnabled.value && activeInterstitialUnitId.isNotEmpty) {
                  await loadAndShowAdToUnlock(adUnitId: activeInterstitialUnitId);
                }
              } finally {
                if (Get.isDialogOpen == true) {
                  Get.back(); // close loading spinner
                }
              }
              if (nodeId > 0 && auth.userId.value > 0) {
                try {
                  await AppHttpClient.postJson(
                    Uri.parse(AppConfig.nodeUnlock),
                    body: {
                      'userid': auth.userId.value,
                      'node_id': nodeId,
                    },
                  );
                } catch (_) {}
              }
              item['is_ad_locked'] = false;
              if (Get.isRegistered<TreeService>()) {
                TreeService.instance.fetchTree(force: true);
              }
              Get.back(result: true);
            },
            icon: const Icon(Icons.play_circle_fill_rounded, size: 18),
            label: const Text('Watch Ad & Unlock'),
          ),
        ],
      ),
      barrierDismissible: true,
    );
    return unlocked == true;
  }

  static String _extractPlanName(dynamic raw) {
    if (raw is Map) {
      return (raw['name'] ?? '').toString().trim();
    }
    return (raw ?? '').toString().trim();
  }

  /// Pure evaluation of whether [watchAdToUnlock] requires watching an ad
  /// for the current user's subscription plan and ad-free status.
  static bool isExamAdLockRequiredForUser({
    required bool watchAdToUnlock,
    required bool watchAdForNoPlan,
    required List<dynamic> watchAdPlans,
    required bool isAdLockedFromServer,
    required String userPlanName,
    required bool userNoAds,
    required bool alreadyUnlocked,
  }) {
    if (!watchAdToUnlock || userNoAds || alreadyUnlocked) return false;
    if (isAdLockedFromServer) return true;

    final String planLower = userPlanName.trim().toLowerCase();
    final bool hasPlan = planLower.isNotEmpty &&
        planLower != 'no plan' &&
        planLower != 'user not found';
    if (!hasPlan) {
      return watchAdForNoPlan;
    }
    if (watchAdPlans.isEmpty) {
      return false;
    }
    return watchAdPlans.any(
      (p) => _extractPlanName(p).toLowerCase() == planLower,
    );
  }

  bool requiresWatchAdForExam(Exam exam) {
    final auth = AuthController.instance;
    return isExamAdLockRequiredForUser(
      watchAdToUnlock: exam.watchAdToUnlock,
      watchAdForNoPlan: exam.watchAdForNoPlan,
      watchAdPlans: exam.watchAdPlans,
      isAdLockedFromServer: exam.isAdLocked,
      userPlanName: auth.subscriptionPlanName.value,
      userNoAds: auth.noAds.value,
      alreadyUnlocked: unlockedExamIds.contains(exam.id),
    );
  }

  Future<void> _playWatchAdWithSpinner() async {
    Get.dialog(
      const Center(child: CircularProgressIndicator(color: Color(0xFF1B8A4E))),
      barrierDismissible: false,
    );
    try {
      if (!kIsWeb && admobEnabled.value && activeInterstitialUnitId.isNotEmpty) {
        await loadAndShowAdToUnlock(adUnitId: activeInterstitialUnitId);
      }
    } finally {
      if (Get.isDialogOpen == true) {
        Get.back();
      }
    }
  }

  /// Ensures [exam] is unlocked via Watch Ad if required for the user.
  /// Set [showPrompt] to false when invoked directly from a "Watch Ad" CTA.
  Future<bool> ensureExamUnlocked(Exam exam, {bool showPrompt = true}) async {
    if (!requiresWatchAdForExam(exam)) return true;

    if (!showPrompt) {
      await _playWatchAdWithSpinner();
      unlockedExamIds.add(exam.id);
      return true;
    }

    final bool? unlocked = await Get.dialog<bool>(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.play_circle_outline_rounded, color: Color(0xFFD97706)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Unlock ${exam.specialization}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: const Text(
          'Watch a short ad to unlock this exam.',
          style: TextStyle(fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1B8A4E),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              await _playWatchAdWithSpinner();
              unlockedExamIds.add(exam.id);
              Get.back(result: true);
            },
            icon: const Icon(Icons.play_circle_fill_rounded, size: 18),
            label: const Text('Watch Ad & Unlock'),
          ),
        ],
      ),
      barrierDismissible: true,
    );
    return unlocked == true;
  }

  Future<void> showWatchAdForExit() async {
    final auth = AuthController.instance;
    if (auth.noAds.value) return;
    await _playWatchAdWithSpinner();
  }

  void maybeShowInterstitialForNode(
    dynamic item, {
    bool? explicitShow,
    String? explicitFormat,
    List<String> navHints = const <String>[],
    String? title,
    List<String> keywords = const <String>[],
    int nodeId = 0,
  }) {
    if (kIsWeb) return;
    final auth = AuthController.instance;
    if (auth.noAds.value || !admobEnabled.value) return;

    final cfg = resolveNodeAdConfig(
      item: item,
      explicitShow: explicitShow,
      explicitFormat: explicitFormat,
      navHints: navHints,
      title: title,
      keywords: keywords,
      nodeId: nodeId,
    );
    if (cfg['show'] != true) return;
    final fmt = (cfg['format'] ?? 'banner').toString().toLowerCase();
    if (fmt != 'interstitial' && fmt != 'both') return;

    final now = DateTime.now();
    if (_lastInterstitialShownAt != null &&
        now.difference(_lastInterstitialShownAt!) < _interstitialCooldown) {
      return;
    }

    final unitId = activeInterstitialUnitId;
    if (unitId.isEmpty) return;
    _lastInterstitialShownAt = now;
    loadAndShowPlatformInterstitialAd(adUnitId: unitId);
  }

  /// Propagates parent node ad allowance to child maps that don't explicitly enable/override ads.
  static void propagateAdToChildren(dynamic parentItem, List children, {bool parentShouldShow = false, String? parentFormat}) {
    if (!Get.isRegistered<AdController>() || !Get.isRegistered<AuthController>()) return;
    final auth = AuthController.instance;
    if (auth.noAds.value) return;

    final cfg = AdController.instance.resolveNodeAdConfig(
      item: parentItem,
      explicitShow: parentShouldShow ? true : null,
      explicitFormat: parentFormat,
    );
    if (cfg['show'] != true) return;
    final String fmt = (cfg['format'] ?? 'banner').toString();

    for (final ch in children) {
      if (ch is Map) {
        final bool ownEnabled = (ch['ad_enabled'] == true || ch['ad_enabled'] == 1 || ch['ad_enabled'] == 'true');
        if (!ownEnabled) {
          ch['should_show_ad'] = true;
          ch['ad_format'] = fmt;
        }
      }
    }
  }

  /// Enriches navigation arguments with resolved node `shouldShowAd` and `adFormat`,
  /// inheriting parent state when needed and firing frequency-capped interstitials.
  static Map<String, dynamic> applyNodeAdArgs(
    Map<String, dynamic> args,
    dynamic item, {
    bool parentShouldShow = false,
    String? parentFormat,
    bool triggerInterstitial = true,
  }) {
    if (!Get.isRegistered<AdController>() || !Get.isRegistered<AuthController>()) {
      return args;
    }
    if (AuthController.instance.noAds.value) {
      args['shouldShowAd'] = false;
      return args;
    }

    final bool inheritedShow = parentShouldShow;
    final String? inheritedFormat = parentShouldShow ? parentFormat : null;

    final cfg = AdController.instance.resolveNodeAdConfig(
      item: item,
      explicitShow: inheritedShow ? true : null,
      explicitFormat: inheritedFormat,
      title: args['title']?.toString() ?? (item is Map ? item['name']?.toString() : null),
      nodeId: int.tryParse((args['nodeId'] ?? args['id'] ?? 0).toString()) ?? 0,
    );

    final bool show = cfg['show'] == true;
    final String fmt = (cfg['format'] ?? 'banner').toString();
    args['shouldShowAd'] = show;
    args['adFormat'] = fmt;
    if ((args['nodeId'] == null || args['nodeId'] == 0) && item is Map && item['id'] != null) {
      args['nodeId'] = int.tryParse(item['id'].toString()) ?? 0;
    }

    if (triggerInterstitial && show && (fmt == 'interstitial' || fmt == 'both')) {
      AdController.instance.maybeShowInterstitialForNode(
        item,
        explicitShow: show,
        explicitFormat: fmt,
        title: args['title']?.toString(),
        nodeId: int.tryParse((args['nodeId'] ?? 0).toString()) ?? 0,
      );
    }
    return args;
  }

  Future<void> fetchAndShowAd({bool force = false}) async {
    if (isLoading) return; // 🛑 Prevent parallel calls
    try {
      isLoading = true;
      final auth = AuthController.instance;
      if (auth.noAds.value) {
        ads.clear();
        return;
      }
      String url = AppConfig.activeAds;
      if (auth.isLoggedIn.value) {
        url += "?userid=${auth.userId.value}";
      }
      
      final res = await AppHttpClient.get(Uri.parse(url));
      if (res.statusCode == 200) {
        if (auth.noAds.value) {
          ads.clear();
          return;
        }
        final List data = jsonDecode(res.body);
        ads.value = data
            .map((e) => AdModel.fromJson(e))
            .where((a) => a.active && a.category == 'popup')
            .toList();

        if (ads.isNotEmpty && (force || !_shownThisSession)) {
          _shownThisSession = true;
          // Small delay to let the home screen render first
          await Future.delayed(const Duration(milliseconds: 800));
          if (!auth.noAds.value) {
            showAdPopup(ads.first);
          }
        }
      }
    } catch (_) {
      // Silently fail — ads are non-critical
    } finally {
      isLoading = false;
    }
  }

  void showAdPopup(AdModel ad) {
    if (AuthController.instance.noAds.value) return;
    Get.dialog(
      _AdPopupWidget(ad: ad),
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.6),
    );
  }
}

/// Reusable node-aware Google AdMob banner widget.
/// Renders zero space when `AuthController.noAds` is true, AdMob is globally disabled,
/// or the node's ad rules do not permit a banner for the current user's subscription plan.
class NodeAdBanner extends StatelessWidget {
  final dynamic item;
  final bool? explicitShow;
  final String? explicitFormat;
  final List<String> navHints;
  final String? title;
  final List<String> keywords;
  final int nodeId;
  final bool useCurrentRouteArgs;

  const NodeAdBanner({
    super.key,
    this.item,
    this.explicitShow,
    this.explicitFormat,
    this.navHints = const <String>[],
    this.title,
    this.keywords = const <String>[],
    this.nodeId = 0,
    this.useCurrentRouteArgs = false,
  });

  factory NodeAdBanner.forCurrentRoute({
    Key? key,
    List<String> navHints = const <String>[],
    String? title,
    List<String> keywords = const <String>[],
    int nodeId = 0,
  }) {
    return NodeAdBanner(
      key: key,
      navHints: navHints,
      title: title,
      keywords: keywords,
      nodeId: nodeId,
      useCurrentRouteArgs: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb ||
        !Get.isRegistered<AdController>() ||
        !Get.isRegistered<AuthController>()) {
      return const SizedBox.shrink();
    }

    return Obx(() {
      final auth = AuthController.instance;
      final adCtrl = AdController.instance;
      if (Get.isRegistered<TreeService>()) {
        TreeService.instance.fullTree.length;
      }
      // Touch reactive dependencies so Obx rebuilds cleanly on updates
      final bool globalEnabled = adCtrl.admobEnabled.value;
      final bool userBlockedAds = auth.noAds.value;
      final _ = auth.subscriptionPlanName.value;
      final String unitId = adCtrl.activeBannerUnitId;

      if (userBlockedAds || !globalEnabled || unitId.isEmpty) {
        return const SizedBox.shrink();
      }

      bool? argShow = explicitShow;
      String? argFmt = explicitFormat;
      int resolvedNodeId = nodeId;
      String? resolvedTitle = title;
      final List<String> resolvedKws = [...keywords];
      final List<String> resolvedNavHints = [...navHints];

      if (useCurrentRouteArgs) {
        final args = Get.arguments;
        if (args is Map) {
          if (args.containsKey('shouldShowAd') && args['shouldShowAd'] != null) {
            argShow = (args['shouldShowAd'] == true ||
                args['shouldShowAd'] == 1 ||
                args['shouldShowAd'] == 'true');
          }
          if (args['adFormat'] != null) {
            argFmt = args['adFormat'].toString();
          }
          if (resolvedNodeId <= 0) {
            resolvedNodeId =
                int.tryParse((args['nodeId'] ?? args['id'] ?? 0).toString()) ?? 0;
          }
          if ((resolvedTitle == null || resolvedTitle.isEmpty) &&
              args['title'] != null) {
            resolvedTitle = args['title'].toString();
          }
          if (args['keyword'] != null &&
              args['keyword'].toString().trim().isNotEmpty) {
            resolvedKws.add(args['keyword'].toString().trim());
          }
          if (args['keywords'] is List) {
            for (final k in (args['keywords'] as List)) {
              final s = k.toString().trim();
              if (s.isNotEmpty) resolvedKws.add(s);
            }
          }
        }
        final routeName =
            Get.currentRoute.trim().replaceFirst(RegExp(r'^/'), '');
        if (routeName.isNotEmpty && !resolvedNavHints.contains(routeName)) {
          resolvedNavHints.add(routeName);
        }
      }

      final cfg = adCtrl.resolveNodeAdConfig(
        item: item,
        explicitShow: argShow,
        explicitFormat: argFmt,
        navHints: resolvedNavHints,
        title: resolvedTitle,
        keywords: resolvedKws,
        nodeId: resolvedNodeId,
      );

      if (cfg['show'] != true) {
        return const SizedBox.shrink();
      }
      final fmt = (cfg['format'] ?? 'banner').toString().toLowerCase();
      if (fmt != 'banner' && fmt != 'both') {
        return const SizedBox.shrink();
      }

      return SafeArea(
        top: false,
        child: buildPlatformBannerAdWidget(adUnitId: unitId),
      );
    });
  }
}

// ─── Ad Popup Widget ──────────────────────────────────────────────────────────

class _AdPopupWidget extends StatefulWidget {
  final AdModel ad;
  const _AdPopupWidget({required this.ad});

  @override
  State<_AdPopupWidget> createState() => _AdPopupWidgetState();
}

class _AdPopupWidgetState extends State<_AdPopupWidget>
    with SingleTickerProviderStateMixin {
  int _secondsLeft = 0;
  Timer? _countdownTimer;
  late AnimationController _animCtrl;
  late Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();

    // Entry animation
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _scaleAnim = CurvedAnimation(parent: _animCtrl, curve: Curves.elasticOut);
    _animCtrl.forward();

    // Auto-close countdown
    if (widget.ad.timer > 0) {
      _secondsLeft = widget.ad.timer;
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) { t.cancel(); return; }
        setState(() => _secondsLeft--);
        if (_secondsLeft <= 0) {
          t.cancel();
          if (Get.isDialogOpen ?? false) Get.back();
        }
      });
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _animCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = widget.ad;
    const green = Color(0xFF1B8A4E);

    return ScaleTransition(
      scale: _scaleAnim,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Main card
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.3),
                    blurRadius: 30,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Image (if available)
                  if (ad.imageUrl.isNotEmpty)
                    ClipRRect(
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(24),
                        topRight: Radius.circular(24),
                      ),
                      child: Image.network(
                        ad.imageUrl,
                        width: double.infinity,
                        height: 200,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),

                  // Content
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ad.title,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0D3320),
                          ),
                        ),
                        if (ad.description != null &&
                            ad.description!.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            ad.description!,
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey.shade600,
                              height: 1.4,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),

                        // Button row
                        Row(
                          children: [
                            if (ad.linkUrl != null &&
                                ad.linkUrl!.isNotEmpty) ...[
                              Expanded(
                                child: ElevatedButton(
                                  onPressed: () {
                                    if (Get.isDialogOpen ?? false) Get.back();
                                    // TODO: launch URL
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: green,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                  ),
                                  child: const Text('Learn More'),
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () {
                                  if (Get.isDialogOpen ?? false) Get.back();
                                },
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(
                                      color: Colors.grey.shade300),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 12),
                                ),
                                child: Text(
                                  _secondsLeft > 0
                                      ? 'Close ($_secondsLeft)'
                                      : 'Close',
                                  style: const TextStyle(color: Colors.grey),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // ✕ Close button (top-right)
            Positioned(
              top: -14,
              right: -14,
              child: GestureDetector(
                onTap: () {
                  if (Get.isDialogOpen ?? false) Get.back();
                },
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.close_rounded,
                      size: 18, color: Colors.grey),
                ),
              ),
            ),

            // Countdown ring (top-left corner) if auto-close is on
            if (widget.ad.timer > 0)
              Positioned(
                top: -14,
                left: -14,
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(
                    color: Color(0xFF1B8A4E),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      '$_secondsLeft',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
