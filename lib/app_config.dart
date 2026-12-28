class AppConfig {

  // 🔥 Base API URL
  static const String baseUrl = "http://13.61.176.252:5544/api/";

  // ================= TOGGLES =================
  static const bool showNextPreviousOnlyInWeb = true;
  static const bool knowledgeCardActive = true; // 🆕 Toggle for Knowledge Capsule

  // ================= EXAMS =================
  //static const String listExams = "${baseUrl}listexams/";
  static const String testExam = "${baseUrl}testexam/";

  // ================= HIERARCHY =================
  // NEW DATABASE TREE API
  static const String nodeall = "${baseUrl}nodeall/";

  // (OLD METHOD – can remove if unused)
  static const String hierarchy = "${baseUrl}hirarchykey";

  // ================= MASTER KEYWORD HIERARCHY =================
  static const String masterKeyword = "${baseUrl}masterkeyword/";

  // ================= QUESTIONS =================
  static const String keywordQuestions =
      "${baseUrl}qbkeywordmultiplecombinedsimilar";

  // ================= KEYWORD DESCRIPTION =================
  static const String keywordDesc =
      "${baseUrl}kbkeyword/";

//==========image slid e============================
static const String ImageSlide =
      "${baseUrl}get-images-by-category/";

// ================= USER EXAM STATS =================
static const String userExamStats = "${baseUrl}user-exam-stats/";

// ================= USER DETAILS =================
static const String getUserDetails = "${baseUrl}get_userdetails_by_username/";

// ================= COURSE MANAGEMENT =================
static const String courses = "${baseUrl}courses/";
static const String updateCourse = "${baseUrl}update-course/";

// ================= QUALIFICATION MANAGEMENT =================
static const String qualifications = "${baseUrl}qualifications/";
static const String updateQualification = "${baseUrl}update-qualification/";

// ================= NOTIFICATIONS =================
  static const String activeNotifications = "${baseUrl}active-notifications/";
  static const String saveFcmToken = "${baseUrl}save_fcm_token/";

  // ================= ADVERTISEMENTS =================
  static const String activeAds = "${baseUrl}active-advertisements/";

// ================= CHARACTERISTICS =================
  static const String characteristicByKeyword = "${baseUrl}qbkeywordcharacteristic/";

  // ================= MULTIPLE COMBINED KEYWORD SEARCH =================
  static const String keywordMultipleCombinedSimilarWithKeyword = "${baseUrl}qbkeywordmultiplecombinedsimilar-with-keyword";
  static const String findSimilarQuestions = "${baseUrl}find-similar-questions/";
  static const String repeatedQuestions = "${baseUrl}repeated-questions/";
  static const String confusingFacts = "${baseUrl}confusing-facts/";
  static const String pyqQuestions = "${baseUrl}pyq-questions/";
  static const String currentAffairs = "${baseUrl}current-affairs/";

  // ================= KNOWLEDGE CAPSULE =================
  static const String activeKnowledgeScroll = "${baseUrl}active-knowledge-scroll/";

  // ================= KEYWORD FULL DETAILS =================
  static const String keywordFullDetails = "${baseUrl}keyword-full-details/";

  // ================= KEYWORD SUMMARY =================
  static const String keywordSearchSummary = "${baseUrl}keyword-search-summary/";

  // ================= MASTER KEYWORD POINTS =================
  static const String masterKeywordPoints = "${baseUrl}master-keyword-points/";
  static const String parentKeywordPoints = "${baseUrl}parent-keyword-points/";

  // ================= KEYWORD SUMMARY KNOWLEDGE CAPSULE & FLASHCARD =================
  static const String keywordSummaryKnowledgeCapsule = "${baseUrl}keyword-summary-knowledge-capsule/";
  static const String keywordSummaryKnowledgeFlashcard = "${baseUrl}keyword-summary-knowledge-flashcard/";

  // ================= KEYWORD TIMELINE =================
  static const String keywordTimeline = "${baseUrl}keywordtimeline/";

  // ================= CREATE EXAM BY KEYWORD =================
  static const String createExamByKeyword = "${baseUrl}create-exam-by-keyword/";

  // ================= EXAM BATTLE =================
  static const String battleExams = "${baseUrl}battle-exams/";
  static const String publishExamResult = "${baseUrl}publish-exam-result/";

  // ================= FEATURE DEMO NODES =================
  static const String demoNodes = "${baseUrl}demo-nodes/";

  // ================= QUICK CHECK =================
  static const String quickCheckExam = "${baseUrl}quickcheck-exam/";
  static const String quickCheckVote = "${baseUrl}quickcheck-vote/";

  // ================= SYLLABUS STUDY (BOOK VIEW) =================
  static const String syllabusStudy = "${baseUrl}syllabus-study/";
  static const String syllabusStudyTopic = "${baseUrl}syllabus-study/topic/";
  static const String syllabusMiniTest = "${baseUrl}syllabus-study/mini-test/";
  static const String syllabusOfflinePack = "${baseUrl}syllabus-study/offline-pack/";
  static const String offlineSectionPack = "${baseUrl}offline-section-pack/";

  // ================= REVISION, STREAKS, STATEMENT QUIZ & REPORTING =================
  static const String weakTopicsRevision = "${baseUrl}revision/weak-topics/";
  static const String studyStreak = "${baseUrl}study-streak/";
  static const String statementPractice = "${baseUrl}study/statement-practice/";
  static const String reportIssue = "${baseUrl}report-issue/";

  // ================= TODAY IN HISTORY =================
  static const String todayInHistory = "${baseUrl}today-in-history/";
  static const String todayInHistoryMockTest = "${baseUrl}today-in-history/mock-test/";

  // ================= MULTI-DEVICE SESSION =================
  static const String deviceSessionLogin = "${baseUrl}device-session/login/";
  static const String deviceSessionVerify = "${baseUrl}device-session/verify/";
  static const String deviceSessionLogout = "${baseUrl}device-session/logout/";

  // ================= GOOGLE ADMOB & AD CONTROLS =================
  static const String adSettings = "${baseUrl}ad-settings/";
  static const String nodeUnlock = "${baseUrl}node-unlock/";
}