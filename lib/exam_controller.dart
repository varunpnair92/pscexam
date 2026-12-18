import 'package:get/get.dart';
import 'api_client.dart';
import 'package:psc_exam/app_config.dart';
import 'dart:convert';

import 'package:psc_exam/exam_model.dart';
import 'package:psc_exam/auth_controller.dart';

class ExamController extends GetxController {
  var exams = <Exam>[].obs;
  String _lastEndpoint = '';

  @override
  void onInit() {
    //fetchExams();
    super.onInit();
  }

  // void fetchExams() async {
  //   final res = await http.get(
  //     Uri.parse(AppConfig.listExams), // 🔥 USE SHARED URL
  //   );

  //   if (res.statusCode == 200) {
  //     List data = json.decode(res.body);
  //     exams.value = data.map((e) => Exam.fromJson(e)).toList();
  //   }
  // }

  Future<void> loadFromEndpoint(String endpoint, {bool force = false}) async {
    _lastEndpoint = endpoint;
    exams.clear();

    String url = endpoint.startsWith('http')
        ? endpoint
        : (AppConfig.baseUrl.endsWith('/') || endpoint.startsWith('/')
            ? '${AppConfig.baseUrl}$endpoint'
            : '${AppConfig.baseUrl}/$endpoint');

    Uri uri = Uri.parse(url);
    if (Get.isRegistered<AuthController>()) {
      final auth = AuthController.instance;
      if (auth.isLoggedIn.value && auth.userId.value > 0 &&
          !uri.queryParameters.containsKey('userid')) {
        uri = uri.replace(
          queryParameters: {
            ...uri.queryParameters,
            'userid': auth.userId.value.toString(),
          },
        );
      }
    }

    final res = await AppHttpClient.get(
      uri,
      forceRefresh: force,
      ttl: const Duration(minutes: 1),
    );

    if (res.statusCode == 200) {
      List data = jsonDecode(utf8.decode(res.bodyBytes));
      exams.value = data.map((e) => Exam.fromJson(e)).toList();
    }
  }

  Future<void> refreshExams() async {
    if (_lastEndpoint.isNotEmpty) {
      await loadFromEndpoint(_lastEndpoint, force: true);
    }
  }
}