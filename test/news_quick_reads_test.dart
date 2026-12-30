import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:psc_exam/news_controller.dart';
import 'package:psc_exam/news_feeder_page.dart';
import 'package:psc_exam/news_model.dart';
import 'package:psc_exam/news_ticker_widget.dart';

void main() {
  testWidgets('NewsFeederPage filters day-wise & opens Quick Reads with Pause/Stop controls', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Get.testMode = true;
    Get.reset();

    String fmtDay(DateTime dt) =>
        '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    final todayDt = DateTime.now();
    final yesterdayDt = todayDt.subtract(const Duration(days: 1));
    final todayStr = fmtDay(todayDt);
    final yesterdayStr = fmtDay(yesterdayDt);

    final ctrl = Get.put(NewsController());
    ctrl.newsList.assignAll([
      NewsItem(
        id: 1,
        title: 'PSC Notice',
        content: 'LDC rank list published today',
        active: true,
        date: todayDt,
        isApi: false,
        source: 'Flash News',
        day: todayStr,
      ),
      NewsItem(
        id: 10000001,
        title: 'Manorama Online',
        content: 'കേരള വാർത്തകൾ\nപ്രധാന പ്രഖ്യാപനങ്ങൾ ഇന്ന് പുറത്തിറങ്ങി.',
        active: true,
        date: todayDt.subtract(const Duration(hours: 1)),
        isApi: true,
        source: 'Manorama Online',
        day: todayStr,
      ),
      NewsItem(
        id: 10000002,
        title: 'Mathrubhumi',
        content: 'ഇന്നലത്തെ വാർത്ത\nഇന്ത്യൻ ബഹിരാകാശ ദൗത്യം വിജയകരം.',
        active: true,
        date: yesterdayDt,
        isApi: true,
        source: 'Mathrubhumi',
        day: yesterdayStr,
      ),
    ]);

    await tester.pumpWidget(GetMaterialApp(home: NewsFeederPage()));
    await tester.pump();

    expect(find.textContaining('All (3)'), findsOneWidget);
    expect(find.textContaining('Flash News (1)'), findsOneWidget);
    expect(find.textContaining('News from API (2)'), findsOneWidget);

    // Filter to API News only
    await tester.tap(find.textContaining('News from API (2)'));
    await tester.pump();
    expect(find.textContaining('LDC rank list published today'), findsNothing);
    expect(find.textContaining('കേരള വാർത്തകൾ'), findsOneWidget);

    // Filter day-wise by Yesterday
    await tester.tap(find.text('Yesterday'));
    await tester.pump();
    expect(find.textContaining('ഇന്നലത്തെ വാർത്ത'), findsOneWidget);
    expect(find.textContaining('കേരള വാർത്തകൾ'), findsNothing);

    // Reset day filter to All Days & tap card to open Quick Reads
    await tester.tap(find.text('All Days'));
    await tester.pump();
    await tester.tap(find.textContaining('കേരള വാർത്തകൾ'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('Quick Reads • 1 / 2'), findsOneWidget);
    expect(find.text('Auto-Playing'), findsOneWidget);
    expect(find.text('Pause'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);

    // Pause playback
    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);

    // Stop playback
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(find.text('Stopped'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);

    // Navigate Next story
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Quick Reads • 2 / 2'), findsOneWidget);

    // Close Quick Reads
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    Get.reset();
  });

  testWidgets('NewsTickerWidget shows single-line heading and pause toggle', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    Get.testMode = true;
    Get.reset();
    final controller = Get.put(NewsController());
    controller.newsList.assignAll([
      NewsItem(
        id: 101,
        title: 'MANORAMA ONLINE',
        content: 'കേരള വാർത്തകൾ\nപ്രധാന പ്രഖ്യാപനങ്ങൾ ഇവിടെ വായിക്കാം.',
        active: true,
        date: DateTime(2026, 12, 30),
      ),
    ]);

    await tester.pumpWidget(
      const GetMaterialApp(
        home: Scaffold(
          body: NewsTickerWidget(),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('MANORAMA ONLINE'), findsOneWidget);
    expect(find.textContaining('കേരള വാർത്തകൾ'), findsOneWidget);
    expect(find.textContaining('പ്രധാന പ്രഖ്യാപനങ്ങൾ'), findsNothing);

    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    Get.reset();
  });
}
