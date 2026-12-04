import 'dart:convert';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'characteristic_model.dart';
import 'auth_controller.dart';

class CharacteristicController extends GetxController {
  var isLoading = false.obs;
  var characteristicMap = <String, List<CharacteristicQuestion>>{}.obs;
  var currentKeyword = "".obs;
  
  // ─── Selection for Tree View ──────────────────────────────────
  var selectedCategory = "".obs;

  void selectCategory(String category) {
    selectedCategory.value = category;
  }

  void clearSelection() {
    selectedCategory.value = "";
  }

  Future<void> fetchCharacteristics(String keyword) async {
    if (keyword.isEmpty) return;

    // 🔥 Centralized Access Check
    final auth = AuthController.instance;
    final args = Get.arguments;
    if (args != null && !auth.canAccess(args)) {
       auth.showPremiumAlert();
       return;
    }
    
    currentKeyword.value = keyword;
    isLoading.value = true;
    characteristicMap.clear();

    try {
      final response = await AppHttpClient.get(
        Uri.parse(AppConfig.characteristicByKeyword + keyword),
        ttl: const Duration(minutes: 15),
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(response.body);
        
        Map<String, List<CharacteristicQuestion>> tempMap = {};
        
        data.forEach((key, value) {
          if (value is List) {
            tempMap[key] = value.map((q) => CharacteristicQuestion.fromJson(q)).toList();
          }
        });
        
        characteristicMap.value = tempMap;
      } else {
        Get.snackbar("Error", "Failed to fetch data: ${response.statusCode}");
      }
    } catch (e) {
      Get.snackbar("Error", "An error occurred: $e");
    } finally {
      isLoading.value = false;
    }
  }
}
