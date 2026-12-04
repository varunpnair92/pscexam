import 'dart:convert';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'image_slider_model.dart';

class ImageSliderController extends GetxController {
  var isLoading = true.obs;
  var sliderImages = <ImageSliderModel>[].obs;

  @override
  void onInit() {
    super.onInit();
    fetchSliderImages();
  }

  Future<void> fetchSliderImages() async {
    try {
      isLoading(true);
      final response = await AppHttpClient.postJson(
        Uri.parse(AppConfig.ImageSlide),
        body: {'category': 'slide'},
        cacheTtl: const Duration(minutes: 10),
      );
      
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        sliderImages.value = data
            .map((e) => ImageSliderModel.fromJson(e))
            .where((item) => item.active && item.category == 'slide')
            .toList();
      } else {
      }
    } catch (e) {
      // Error fetching slider images
    } finally {
      isLoading(false);
    }
  }
}
