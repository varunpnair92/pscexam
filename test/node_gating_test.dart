import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:psc_exam/ad_controller.dart';
import 'package:psc_exam/auth_controller.dart';
import 'package:psc_exam/syllabus_offline_store.dart';
import 'package:psc_exam/tree_service.dart';

class _StubAuthController extends GetxController implements AuthController {
  @override
  final RxBool noAds = false.obs;

  @override
  final RxString subscriptionPlanName = 'free'.obs;

  @override
  final RxBool isLoggedIn = false.obs;

  @override
  final RxInt userId = 1.obs;

  @override
  bool canShowAdsForNode(dynamic item) {
    if (noAds.value || item == null) return false;
    if (item is Map) {
      if (item['should_show_ad'] == true ||
          item['should_show_ad'] == 1 ||
          item['should_show_ad'] == 'true') {
        return true;
      }
      if (item.containsKey('should_show_ad') && item['should_show_ad'] == false) {
        return false;
      }
      return item['ad_enabled'] == true ||
          item['ad_enabled'] == 1 ||
          item['ad_enabled'] == 'true';
    }
    return false;
  }

  @override
  String resolveNodeAdFormat(dynamic item) {
    if (item is Map && item['ad_format'] != null) {
      final f = item['ad_format'].toString().trim().toLowerCase();
      if (f.isNotEmpty) return f;
    }
    return 'banner';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late TreeService treeService;
  late AdController adCtrl;

  setUp(() {
    Get.testMode = true;
    Get.reset();
    Get.put<AuthController>(_StubAuthController());
    treeService = Get.put(TreeService());
    adCtrl = Get.put(AdController());
    adCtrl.admobEnabled.value = true;

    treeService.fullTree.assignAll([
      {
        'id': 1,
        'name': 'LDC',
        'navigation': 'studyFull',
        'offline_download': false,
        'ad_enabled': false,
        'should_show_ad': false,
        'children': [
          {
            'id': 6,
            'name': 'STUDY',
            'navigation': 'studyFull',
            'offline_download': true,
            'ad_enabled': false,
            'should_show_ad': false,
            'children': [
              {
                'id': 7,
                'name': 'കല',
                'navigation': 'studyFull',
                'offline_download': false,
                'ad_enabled': false,
                'should_show_ad': false,
                'children': [],
              },
            ],
          },
          {
            'id': 33,
            'name': 'attempts',
            'navigation': 'studyFull',
            'offline_download': false,
            'ad_enabled': false,
            'should_show_ad': false,
            'children': [
              {
                'id': 34,
                'name': 'കുമാരനാശാൻ',
                'navigation': 'studyFull',
                'offline_download': false,
                'ad_enabled': false,
                'should_show_ad': false,
                'children': [],
              },
            ],
          },
          {
            'id': 54,
            'name': 'booster',
            'navigation': 'studyFull',
            'offline_download': false,
            'ad_enabled': false,
            'should_show_ad': false,
            'children': [
              {
                'id': 67,
                'name': 'LDC',
                'navigation': 'syllabusstudy',
                'offline_download': false,
                'ad_enabled': true,
                'ad_format': 'interstitial',
                'should_show_ad': true,
                'children': [],
              },
            ],
          },
          {
            'id': 68,
            'name': 'ExamBattle',
            'navigation': 'studyFull',
            'offline_download': false,
            'ad_enabled': true,
            'ad_format': 'interstitial',
            'should_show_ad': true,
            'children': [],
          },
        ],
      },
    ]);
  });

  tearDown(() {
    Get.reset();
  });

  group('Node-scoped offline_download gating', () {
    test('enables offline_download only for enabled node & its children, not same-nav siblings', () {
      expect(
        SectionOfflineStore.isNodeOfflineEnabled(
          item: {'id': 6, 'name': 'STUDY', 'offline_download': true},
        ),
        isTrue,
      );
      expect(
        SectionOfflineStore.isNodeOfflineEnabled(
          item: {'id': 7, 'name': 'കല', 'offline_download': false},
        ),
        isTrue,
      );
      expect(
        SectionOfflineStore.isNodeOfflineEnabled(
          item: {'id': 34, 'name': 'കുമാരനാശാൻ', 'navigation': 'studyFull', 'offline_download': false},
          navHints: const ['studyFull', 'STUDY'],
          title: 'കുമാരനാശാൻ',
        ),
        isFalse,
      );
      expect(
        SectionOfflineStore.isNodeOfflineEnabled(
          item: {'id': 67, 'name': 'LDC', 'navigation': 'syllabusstudy', 'offline_download': false},
          navHints: const ['syllabusstudy'],
          title: 'LDC',
        ),
        isFalse,
      );
      expect(
        SectionOfflineStore.isNodeOfflineEnabled(
          explicitFlag: false,
          navHints: const ['studyFull'],
        ),
        isFalse,
      );
    });
  });

  group('Node-scoped advertisement gating', () {
    test('shows ads only for ad_enabled nodes, not unrelated studyFull/syllabusstudy nodes', () {
      final examBattleCfg = adCtrl.resolveNodeAdConfig(
        item: {'id': 68, 'name': 'ExamBattle', 'ad_enabled': true, 'should_show_ad': true, 'ad_format': 'interstitial'},
        nodeId: 68,
      );
      expect(examBattleCfg['show'], isTrue);
      expect(examBattleCfg['format'], 'interstitial');

      final ldcCfg = adCtrl.resolveNodeAdConfig(
        item: {'id': 67, 'name': 'LDC', 'ad_enabled': true, 'should_show_ad': true, 'ad_format': 'interstitial'},
        nodeId: 67,
      );
      expect(ldcCfg['show'], isTrue);

      final studyCfg = adCtrl.resolveNodeAdConfig(
        item: {'id': 6, 'name': 'STUDY', 'ad_enabled': false, 'should_show_ad': false},
        navHints: const ['STUDY', 'studyFull'],
        title: 'STUDY',
        nodeId: 6,
      );
      expect(studyCfg['show'], isFalse);

      final kumaranCfg = adCtrl.resolveNodeAdConfig(
        item: {'id': 34, 'name': 'കുമാരനാശാൻ', 'ad_enabled': false, 'should_show_ad': false},
        navHints: const ['studyFull'],
        title: 'കുമാരനാശാൻ',
        nodeId: 34,
      );
      expect(kumaranCfg['show'], isFalse);

      final explicitOff = adCtrl.resolveNodeAdConfig(
        explicitShow: false,
        navHints: const ['studyFull', 'syllabusstudy'],
      );
      expect(explicitOff['show'], isFalse);
    });
  });
}
