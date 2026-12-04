import 'dart:convert';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'notification_model.dart';

class NotificationController extends GetxController {
  var notifications = <NotificationModel>[].obs;
  var isLoading = false.obs;

  @override
  void onInit() {
    super.onInit();
    // ⏳ Stagger loading to reduce startup peak server load
    Future.delayed(const Duration(milliseconds: 1500), () {
      fetchNotifications();
    });
  }

  Future<void> fetchNotifications() async {
    try {
      isLoading.value = true;
      final response = await AppHttpClient.get(
        Uri.parse(AppConfig.activeNotifications),
        ttl: const Duration(minutes: 5),
      );

      if (response.statusCode == 200) {
        List<dynamic> data = json.decode(response.body);
        notifications.value = data
            .map((json) => NotificationModel.fromJson(json))
            .where((n) => n.active)
            .toList();
      } else {
      }
    } catch (e) {
      // Error fetching notifications
    } finally {
      isLoading(false);
    }
  }
}
