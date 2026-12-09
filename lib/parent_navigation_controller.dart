import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'parent_navigation_model.dart';
import 'study_controller.dart';

class ParentNavigationController extends GetxController {
  var nodes = <ParentNavigationNode>[].obs;
  var isLoading = false.obs;
  var parentTitle = "".obs;

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    if (args != null && args['keyword'] != null) {
      parentTitle.value = args['title'] ?? "Topics";
      fetchChildren(args['keyword']);
    }
  }

  Future<void> fetchChildren(String keyword) async {
    isLoading.value = true;
    try {
      // Use Uri.encodeComponent for safety with special characters/spaces
      final encodedKeyword = Uri.encodeComponent(keyword.trim());
      final url = "${AppConfig.baseUrl}parent-keyword-with-child-description/?keyword=$encodedKeyword";
      final res = await AppHttpClient.get(
        Uri.parse(url),
        ttl: const Duration(minutes: 15),
      );
      
      if (res.statusCode == 200) {
        final data = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
        if (data is Map && data["children"] != null) {
          final List childrenList = data["children"];
          List<ParentNavigationNode> newNodes = [];
          
          if (childrenList.isNotEmpty) {
            if (childrenList[0] is String) {
              newNodes = childrenList.map((e) => ParentNavigationNode.fromString(e.toString())).toList();
            } else {
              newNodes = childrenList.map((e) => ParentNavigationNode.fromJson(e)).toList();
            }
          }
          nodes.assignAll(newNodes);
          
          if (data["parent"] != null) {
            parentTitle.value = data["parent"].toString();
          }
        }
      }
    } catch (e) {
      print("Error fetching parent navigation children: $e");
    } finally {
      isLoading.value = false;
    }
  }

  void onNodeTap(ParentNavigationNode node) {
    final nav = (node.navigation ?? "").toLowerCase().trim();

    if (nav == 'exambattle' || nav == '/exambattle') {
      Get.toNamed('/exambattle');
      return;
    }

    if (nav == 'masterkeyword' || nav == '/masterkeyword') {
      String? kw;
      if (node.keywords != null && node.keywords!.isNotEmpty) {
        kw = node.keywords!.last.trim();
      }
      Get.toNamed('/masterkeyword', arguments: {
        if (kw != null && kw.isNotEmpty) "keyword": kw,
        "title": node.name,
      });
      return;
    }

    if (nav == 'examcreate' || nav == '/examcreate') {
      String kw = "";
      if (node.keywords != null && node.keywords!.isNotEmpty) {
        kw = node.keywords!.last.trim();
      } else {
        kw = node.name.trim();
      }
      Get.toNamed('/examcreate', arguments: {
        'endpoint': "",
        'keyword': kw,
        'title': node.name,
      });
      return;
    }

    if (nav.contains('timeline')) {
      Map<String, dynamic> args = {'title': node.name};
      if (node.keywords != null && node.keywords!.isNotEmpty) {
        String kw = node.keywords!.last.trim();
        if (kw.toLowerCase() != 'timeline' && kw.toLowerCase() != '/timeline') {
          args['keyword'] = kw;
        }
      }
      Get.toNamed('/timeline', arguments: args);
      return;
    }

    if (nav == 'searchparentnavigation' || nav == '/searchparentnavigation') {
      Get.toNamed('/searchParentNavigation', arguments: {
        "keyword": (node.keywords != null && node.keywords!.isNotEmpty) ? node.keywords!.last : node.name,
        "title": node.name,
      });
      return;
    }

    if (nav == 'parentnavigation' || nav == '/parentnavigation') {
      Get.toNamed('/parentNavigation', arguments: {
        "keyword": (node.keywords != null && node.keywords!.isNotEmpty) ? node.keywords!.last : node.name,
        "title": node.name,
      });
      return;
    }

    Map<String, dynamic> routeArgs = {
      "title": node.name,
      "keywords": node.keywords ?? [node.name],
      "id": node.id,
    };

    // Use a fresh StudyController for the leaf node
    if (Get.isRegistered<StudyController>()) {
      Get.delete<StudyController>();
    }
    Get.toNamed("/studyFull", arguments: routeArgs);
  }
}
