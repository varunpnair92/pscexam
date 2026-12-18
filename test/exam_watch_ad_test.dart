import 'package:flutter_test/flutter_test.dart';
import 'package:psc_exam/ad_controller.dart';
import 'package:psc_exam/exam_model.dart';

void main() {
  group('Exam Watch-Ad parsing and plan gating', () {
    test('Exam.fromJson parses LDC MOCK 12 watch_ad fields correctly', () {
      final exam = Exam.fromJson({
        'id': 25,
        'category': 'MOCK',
        'specialization': 'LDC MOCK 12',
        'type': 'mock',
        'qid': [1, 2, 3],
        'active': true,
        'locked': false,
        'is_locked': false,
        'access_type': 'free',
        'plans': [],
        'watch_ad_to_unlock': true,
        'watch_ad_on_exit': false,
        'watch_ad_for_no_plan': false,
        'watch_ad_plans': ['Free'],
        'is_ad_locked': true,
      });

      expect(exam.id, 25);
      expect(exam.specialization, 'LDC MOCK 12');
      expect(exam.watchAdToUnlock, isTrue);
      expect(exam.watchAdOnExit, isFalse);
      expect(exam.watchAdForNoPlan, isFalse);
      expect(exam.watchAdPlans, ['Free']);
      expect(exam.isAdLocked, isTrue);
      expect(exam.totalQuestions, 3);
    });

    test('Exam.fromDetailJson merges watch_ad fields from detail & fallback', () {
      final exam = Exam.fromDetailJson(
        {
          'exam_id': 25,
          'category': 'MOCK',
          'specialization': 'LDC MOCK 12',
          'questions': [
            {'id': 1},
            {'id': 2},
          ],
          'watch_ad_to_unlock': true,
          'watch_ad_on_exit': true,
          'watch_ad_plans': ['Free'],
        },
        examId: 25,
        fallbackItem: {'access_type': 'free'},
      );

      expect(exam.watchAdToUnlock, isTrue);
      expect(exam.watchAdOnExit, isTrue);
      expect(exam.watchAdPlans, ['Free']);
      expect(exam.totalQuestions, 2);
    });

    test('isExamAdLockRequiredForUser matches plans, No Plan, no_ads, and unlocked', () {
      expect(
        AdController.isExamAdLockRequiredForUser(
          watchAdToUnlock: true,
          watchAdForNoPlan: false,
          watchAdPlans: const ['Free'],
          isAdLockedFromServer: false,
          userPlanName: 'free',
          userNoAds: false,
          alreadyUnlocked: false,
        ),
        isTrue,
      );

      expect(
        AdController.isExamAdLockRequiredForUser(
          watchAdToUnlock: true,
          watchAdForNoPlan: false,
          watchAdPlans: const ['Free'],
          isAdLockedFromServer: false,
          userPlanName: 'Silver',
          userNoAds: false,
          alreadyUnlocked: false,
        ),
        isFalse,
      );

      expect(
        AdController.isExamAdLockRequiredForUser(
          watchAdToUnlock: true,
          watchAdForNoPlan: false,
          watchAdPlans: const ['Free'],
          isAdLockedFromServer: false,
          userPlanName: 'No Plan',
          userNoAds: false,
          alreadyUnlocked: false,
        ),
        isFalse,
      );

      expect(
        AdController.isExamAdLockRequiredForUser(
          watchAdToUnlock: true,
          watchAdForNoPlan: true,
          watchAdPlans: const ['Free'],
          isAdLockedFromServer: false,
          userPlanName: 'No Plan',
          userNoAds: false,
          alreadyUnlocked: false,
        ),
        isTrue,
      );

      expect(
        AdController.isExamAdLockRequiredForUser(
          watchAdToUnlock: true,
          watchAdForNoPlan: true,
          watchAdPlans: const ['Free'],
          isAdLockedFromServer: true,
          userPlanName: 'free',
          userNoAds: true,
          alreadyUnlocked: false,
        ),
        isFalse,
      );

      expect(
        AdController.isExamAdLockRequiredForUser(
          watchAdToUnlock: true,
          watchAdForNoPlan: false,
          watchAdPlans: const ['Free'],
          isAdLockedFromServer: true,
          userPlanName: 'free',
          userNoAds: false,
          alreadyUnlocked: true,
        ),
        isFalse,
      );
    });
  });
}
