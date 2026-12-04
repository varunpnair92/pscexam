import 'package:get/get.dart';
import 'api_client.dart';
import 'package:psc_exam/app_config.dart';
import 'dart:convert';

import 'package:psc_exam/exam_model.dart';

class ExamController extends GetxController {
  var exams = <Exam>[].obs;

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

  Future<void> loadFromEndpoint(String endpoint) async {
    exams.clear();

    String url = endpoint.startsWith('http')
        ? endpoint
        : (AppConfig.baseUrl.endsWith('/') || endpoint.startsWith('/')
            ? '${AppConfig.baseUrl}$endpoint'
            : '${AppConfig.baseUrl}/$endpoint');

    final res = await AppHttpClient.get(
      Uri.parse(url),
      ttl: const Duration(minutes: 5),
    );

    if (res.statusCode == 200) {
      List data = jsonDecode(utf8.decode(res.bodyBytes));
      exams.value = data.map((e) => Exam.fromJson(e)).toList();
    }
  }
}