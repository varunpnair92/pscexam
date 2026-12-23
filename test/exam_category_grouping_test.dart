import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:psc_exam/exam_page.dart';
import 'package:psc_exam/question_model.dart';
import 'package:psc_exam/test_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

Question _makeQ(int id, String category, String text) {
  return Question(
    id: id,
    category: category,
    question: text,
    options: const ['A', 'B', 'C', 'D'],
    optionImages: const [null, null, null, null],
    answer: 'A',
    description: '',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestController controller;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Get.testMode = true;
    Get.reset();
    controller = Get.put(TestController());
  });

  tearDown(() {
    controller.timer?.cancel();
    Get.reset();
  });

  group('TestController category grouping and manual/auto navigation', () {
    test('setPreloadedQuestions groups interleaved questions continuously by category', () {
      final mixed = [
        _makeQ(1, 'Maths', 'M1'),
        _makeQ(2, 'English', 'E1'),
        _makeQ(3, 'Malayalam', 'ML1'),
        _makeQ(4, 'Maths', 'M2'),
        _makeQ(5, 'English', 'E2'),
        _makeQ(6, 'Malayalam', 'ML2'),
      ];

      controller.setPreloadedQuestions(99, 'Mixed Exam', mixed);

      expect(
        controller.questions.map((q) => '${q.category}:${q.question}').toList(),
        [
          'Maths:M1',
          'Maths:M2',
          'English:E1',
          'English:E2',
          'Malayalam:ML1',
          'Malayalam:ML2',
        ],
      );
      expect(controller.categoryMapping.keys.toList(), ['Maths', 'English', 'Malayalam']);
      expect(controller.categoryMapping['Maths'], [1, 4]);
      expect(controller.categoryMapping['English'], [2, 5]);
      expect(controller.categoryMapping['Malayalam'], [3, 6]);
    });

    test('jumpToCategory moves to category start without locking navigation', () {
      final mixed = [
        _makeQ(1, 'Maths', 'M1'),
        _makeQ(2, 'English', 'E1'),
        _makeQ(3, 'Maths', 'M2'),
        _makeQ(4, 'Malayalam', 'ML1'),
      ];
      controller.setPreloadedQuestions(100, 'Grouped', mixed);

      expect(controller.currentQuestionCategory, 'Maths');

      controller.jumpToCategory('Malayalam');
      expect(controller.selectedCategory.value, 'All');
      expect(controller.current.value, 3);
      expect(controller.currentQuestionCategory, 'Malayalam');

      // Moving backwards crosses cleanly into English without getting trapped
      controller.previous();
      expect(controller.current.value, 2);
      expect(controller.currentQuestionCategory, 'English');

      // Moving forward crosses back into Malayalam
      controller.next();
      expect(controller.current.value, 3);
      expect(controller.currentQuestionCategory, 'Malayalam');
    });

    test('loadLocalQuestions preserves category and groups continuously', () {
      controller.loadLocalQuestions([
        {'id': 10, 'category': 'English', 'question': 'E1', 'option1': 'A', 'answer': 'A'},
        {'id': 11, 'category': 'Maths', 'question': 'M1', 'option1': 'A', 'answer': 'A'},
        {'id': 12, 'category': 'English', 'question': 'E2', 'option1': 'A', 'answer': 'A'},
      ]);

      expect(controller.questions.map((q) => q.category).toList(), ['English', 'English', 'Maths']);
      expect(controller.categoryMapping.keys.toList(), ['English', 'Maths']);
    });

    testWidgets('ExamPage auto-highlights active category and lets user tap/scroll manually', (tester) async {
      final mixed = [
        _makeQ(1, 'Maths', 'Maths Q1'),
        _makeQ(2, 'English', 'English Q1'),
        _makeQ(3, 'Malayalam', 'Malayalam Q1'),
        _makeQ(4, 'GK', 'GK Q1'),
        _makeQ(5, 'Science', 'Science Q1'),
        _makeQ(6, 'History', 'History Q1'),
      ];
      controller.setPreloadedQuestions(101, 'Category Bar Test', mixed);

      await tester.pumpWidget(
        GetMaterialApp(
          home: ExamPage(),
        ),
      );
      await tester.pumpAndSettle();

      // Starts on Maths
      expect(find.textContaining('Maths Q1'), findsOneWidget);

      // Tap Malayalam pill -> jumps to Malayalam Q1 without locking swipe back
      await tester.tap(find.text('Malayalam'));
      await tester.pumpAndSettle();
      expect(controller.currentQuestionCategory, 'Malayalam');
      expect(find.textContaining('Malayalam Q1'), findsOneWidget);

      // Swipe right on PageView -> moves back across category boundary to English Q1
      await tester.fling(find.byType(PageView), const Offset(400, 0), 1000);
      await tester.pumpAndSettle();
      expect(controller.currentQuestionCategory, 'English');
      expect(find.textContaining('English Q1'), findsOneWidget);

      // Manual horizontal drag on top category bar works freely
      final catList = find.byType(ListView).first;
      await tester.drag(catList, const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(find.text('History'), findsOneWidget);

      controller.timer?.cancel();
    });
  });
}
