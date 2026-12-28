import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:psc_exam/current_affairs_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Get.testMode = true;
    Get.reset();
  });

  tearDown(() {
    Get.reset();
  });

  group('CurrentAffairsHelpers', () {
    test('builds sorted month keys and week windows newest-first', () {
      final dates = ['2026-11-28', '2026-12-15', '2026-12-11', '2026-12-02'];
      expect(CurrentAffairsHelpers.buildMonthKeys(dates), ['2026-12', '2026-11']);
      expect(CurrentAffairsHelpers.formatMonthLabel('2026-12'), 'December 2026');
      expect(CurrentAffairsHelpers.formatDayFromIso('2026-12-15'), '15 Dec');

      final weeks = CurrentAffairsHelpers.buildWeekWindows(dates);
      // 2026-12-15 is Tuesday -> week 2026-12-14..2026-12-20
      expect(weeks.first.start, DateTime(2026, 12, 14));
      expect(weeks.first.end, DateTime(2026, 12, 20));
    });
  });

  group('CurrentAffairsPage navigation UI', () {
    final sampleItems = <Map<String, dynamic>>[
      {
        'id': 1,
        'question': 'Dec 15 Sports Question',
        'answer': 'Virat Kohli',
        'description': 'Record century in List A cricket.',
        'dates': ['2026-12-15'],
        'primary_date': '2026-12-15',
        'topics': ['കായികം'],
        'option1': 'Virat Kohli',
        'option2': 'Rohit Sharma',
        'option3': 'Gill',
        'option4': 'Rahul',
      },
      {
        'id': 2,
        'question': 'Dec 11 Kerala Question',
        'answer': 'Malappuram',
        'description': 'Saras Mela host district.',
        'dates': ['2026-12-11'],
        'primary_date': '2026-12-11',
        'topics': ['കേരളം'],
        'option1': 'Malappuram',
        'option2': 'Kochi',
        'option3': 'Thrissur',
        'option4': 'Kozhikode',
      },
      {
        'id': 3,
        'question': 'Nov 28 Awards Question',
        'answer': 'Award Winner',
        'description': 'Award details.',
        'dates': ['2026-11-28'],
        'primary_date': '2026-11-28',
        'topics': ['അവാർഡുകൾ'],
        'option1': 'Award Winner',
        'option2': 'Other',
        'option3': 'None',
        'option4': 'All',
      },
    ];

    final sampleDates = <Map<String, dynamic>>[
      {'date': '2026-12-15', 'count': 1},
      {'date': '2026-12-11', 'count': 1},
      {'date': '2026-11-28', 'count': 1},
    ];

    testWidgets('supports Month/Week switch, day pills, All pill, and News/Quiz tabs', (tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: CurrentAffairsPage(
            initialItems: sampleItems,
            initialDates: sampleDates,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Starts on latest month (December 2026) and latest day (15 Dec)
      expect(find.text('December 2026'), findsOneWidget);
      expect(find.text('1 questions'), findsOneWidget);
      expect(find.text('Dec 15 Sports Question'), findsOneWidget);
      expect(find.text('Dec 11 Kerala Question'), findsNothing);

      // Tap "All" pill -> shows all 2 questions in December 2026
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('2 questions'), findsOneWidget);
      expect(find.text('Dec 15 Sports Question'), findsOneWidget);
      expect(find.text('Dec 11 Kerala Question'), findsOneWidget);

      // Tap "11 Dec" pill -> filters strictly to 11 Dec
      await tester.tap(find.text('11 Dec'));
      await tester.pumpAndSettle();
      expect(find.text('1 questions'), findsOneWidget);
      expect(find.text('Dec 11 Kerala Question'), findsOneWidget);

      // Step to older month (November 2026)
      await tester.tap(find.byTooltip('Previous period'));
      await tester.pumpAndSettle();
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text('Nov 28 Awards Question'), findsOneWidget);

      // Switch to Week mode -> shows week range
      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2026'), findsWidgets);

      // Switch to Quiz tab -> shows Start Quiz launcher
      await tester.tap(find.text('Quiz'));
      await tester.pumpAndSettle();
      expect(find.text('Start Quiz (1 Questions)'), findsOneWidget);
    });
  });
}
