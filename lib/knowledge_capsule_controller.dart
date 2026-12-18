import 'dart:convert';
import 'dart:math';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';

class KnowledgeCapsuleController extends GetxController {
  static bool _hasShownOnAppOpen = false;
  var isVisible = false.obs;
  var currentFact = "".obs;
  var isLoading = false.obs;

  @override
  void onInit() {
    super.onInit();
    // 🛡️ Global Toggle Check & show only once per app open (not on tab switch / reload)
    if (AppConfig.knowledgeCardActive && !_hasShownOnAppOpen) {
      _initCapsule();
    }
  }

  Future<void> _initCapsule() async {
    // 🌐 Fetch latest knowledge scroll from API on startup
    await fetchCapsuleFromApi();
  }

  Future<void> fetchCapsuleFromApi() async {
    if (_hasShownOnAppOpen) return;
    try {
      isLoading.value = true;
      final res = await AppHttpClient.get(
        Uri.parse(AppConfig.activeKnowledgeScroll),
        ttl: const Duration(minutes: 5),
      );
      
      if (res.statusCode == 200) {
        final List data = jsonDecode(utf8.decode(res.bodyBytes));
        if (data.isNotEmpty) {
          // 🎲 Filter all active facts
          final activeList = data.where((e) => e['active'] == true).toList();
          final listToUse = activeList.isNotEmpty ? activeList : data;

          // 🎲 Pick a random fact each time the app opens
          final randomFact = listToUse[Random().nextInt(listToUse.length)];
          final String content = randomFact['content'] ?? "";
          
          if (content.isNotEmpty) {
            currentFact.value = content;
            _showWithDelay();
          }
        }
      }
    } catch (_) {
      // Silently fail if offline
    } finally {
      isLoading.value = false;
    }
  }

  void _showWithDelay() {
    if (_hasShownOnAppOpen) return;
    _hasShownOnAppOpen = true;
    // Show after a small delay to let the home screen settle
    Future.delayed(const Duration(milliseconds: 800), () {
      isVisible.value = true;
    });
  }

  void dismiss() {
    _hasShownOnAppOpen = true;
    isVisible.value = false;
  }
}
