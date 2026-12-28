import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:psc_exam/exam_keyword_filter.dart';
import 'package:psc_exam/keyword_search_controller.dart';
import 'package:psc_exam/keyword_search_page.dart';

void main() {
  group('exam_keyword_filter', () {
    test('identifies exam/pyq/paper-code keywords and exam hierarchy paths', () {
      expect(isExamMappedKeyword('EXAM'), isTrue);
      expect(isExamMappedKeyword('PYQ'), isTrue);
      expect(isExamMappedKeyword('ldc-exam'), isTrue);
      expect(isExamMappedKeyword('LGS-EXAM'), isTrue);
      expect(isExamMappedKeyword('080/2026'), isTrue);
      expect(isExamMappedKeyword('109/2024-M'), isTrue);
      expect(isExamMappedKeyword('MOCK-04'), isTrue);
      expect(isExamMappedKeyword('MODEL-01'), isTrue);
      expect(isExamMappedKeyword('LDC -> EXAM'), isTrue);
      expect(isExamMappedKeyword('PYQ -> LDC -> 2026'), isTrue);
      expect(isExamMappedKeyword('Common Preliminary Exam 2022'), isTrue);

      expect(isExamMappedKeyword('2026'), isFalse);
      expect(isExamMappedKeyword('സമകാലികം'), isFalse);
      expect(isExamMappedKeyword('LDC'), isFalse);
      expect(isExamMappedKeyword('കേരളം - നിയമനങ്ങളും പദവികളും'), isFalse);
      expect(isExamMappedKeyword('നൊബേൽ സമ്മാനം 2026'), isFalse);
      expect(isExamMappedKeyword('കായികം 2026 - പ്രധാന നേട്ടങ്ങൾ'), isFalse);
    });

    test('extractAssociatedKeywords keeps study children and drops exam terms', () {
      final raw = [
        {'id': 10, 'keyword': '080/2026', 'parent': '2026'},
        {'id': 11, 'keyword': 'ldc-exam', 'parent': 'LDC'},
        {
          'id': 36912,
          'keyword': 'കേരളം - നിയമനങ്ങളും പദവികളും',
          'point': 'മുഖ്യമന്ത്രി - വി.ഡി. സതീശൻ',
          'category': 'പൊതുവിജ്ഞാനം',
        },
        {
          'id': 36914,
          'keyword': 'നൊബേൽ സമ്മാനം 2026',
          'point': 'സമാധാനം - നവി പിള്ള',
          'category': 'പൊതുവിജ്ഞാനം',
        },
        {
          'id': 36914,
          'keyword': 'നൊബേൽ സമ്മാനം 2026',
          'point': 'duplicate',
        },
        'MOCK-12',
        'കായികം 2026 - പ്രധാന നേട്ടങ്ങൾ',
      ];

      final res = extractAssociatedKeywords(raw);
      expect(
        res.map((e) => e['keyword']).toList(),
        [
          'കേരളം - നിയമനങ്ങളും പദവികളും',
          'നൊബേൽ സമ്മാനം 2026',
          'കായികം 2026 - പ്രധാന നേട്ടങ്ങൾ',
        ],
      );
    });

    test('sanitizeSearchQuestions strips exam keyword tags from question rows', () {
      final input = [
        {
          'id': 1,
          'question': 'Sample Q',
          'keywords': ['2026', '080/2026', 'EXAM', 'PYQ', 'നൊബേൽ സമ്മാനം 2026', 'ldc-exam'],
        }
      ];
      final sanitized = sanitizeSearchQuestions(input);
      expect(sanitized[0]['keywords'], ['2026', 'നൊബേൽ സമ്മാനം 2026']);
    });
  });

  testWidgets('KeywordSearchPage displays Associated Topics for 2026 without exam children', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Get.testMode = true;
    Get.reset();

    final ctrl = Get.put(KeywordSearchController());
    ctrl.keywordsList.assignAll(['2026']);
    ctrl.associatedKeywords.assignAll(extractAssociatedKeywords([
      {'id': 7928, 'keyword': '080/2026', 'point': ''},
      {'id': 36912, 'keyword': 'കേരളം - നിയമനങ്ങളും പദവികളും', 'point': 'മുഖ്യമന്ത്രി - വി.ഡി. സതീശൻ'},
      {'id': 36914, 'keyword': 'നൊബേൽ സമ്മാനം 2026', 'point': 'സമാധാനം - നവി പിള്ള'},
    ]));

    await tester.pumpWidget(
      GetMaterialApp(
        home: KeywordSearchPage(),
      ),
    );
    await tester.pump();

    expect(find.textContaining('Associated Topics — 2026'), findsOneWidget);
    expect(find.text('കേരളം - നിയമനങ്ങളും പദവികളും'), findsOneWidget);
    expect(find.text('നൊബേൽ സമ്മാനം 2026'), findsOneWidget);
    expect(find.text('080/2026'), findsNothing);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    Get.reset();
  });
}
