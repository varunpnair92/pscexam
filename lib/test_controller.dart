import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:psc_exam/auth_controller.dart';
import 'question_model.dart';
import 'app_config.dart';
import 'home_controller.dart';

enum QuestionStatus { unseen, answered, review }

class TestController extends GetxController {
  int get userId => Get.find<AuthController>().userId.value;

  //===============resume part=================
  var hasResume = false.obs;
var resumeExamId = 0.obs;
var resumeAnswered = 0.obs;
var resumeTotal = 0.obs;
var resumeTimeLeft = 0.obs;
var isBattle = false.obs; // 🔥 Exam Battle mode (no resume, only submit & exit)

  int attempt = 1;   // 🔥 NEW

  var questions = <Question>[].obs;
  var current = 0.obs;

  var answers = <int, String>{}.obs;
  var status = <int, QuestionStatus>{}.obs;

  var snapshot = <String, dynamic>{}.obs;
  var categoryMapping = <String, List<int>>{}.obs; // 🔥 NEW
  var selectedCategory = "All".obs; // 🔥 NEW
  var examTitle = "Exam".obs; // 🔥 NEW

  String get currentQuestionCategory {
    if (questions.isEmpty || current.value < 0 || current.value >= questions.length) {
      return '';
    }
    final q = questions[current.value];
    for (final entry in categoryMapping.entries) {
      if (entry.value.contains(q.id)) return entry.key;
    }
    final cat = q.category.trim();
    return cat.isNotEmpty ? cat : 'General';
  }

  /// Group questions into contiguous category blocks so categories are never interleaved.
  void _applyGroupedQuestions(
    List<Question> rawQuestions, {
    Map<String, List<int>>? rawCatMap,
  }) {
    final Map<int, String> idToCat = {};
    final List<String> preferredOrder = [];

    if (rawCatMap != null && rawCatMap.isNotEmpty) {
      rawCatMap.forEach((rawKey, ids) {
        final key = rawKey.trim().isNotEmpty ? rawKey.trim() : 'General';
        if (!preferredOrder.contains(key)) {
          preferredOrder.add(key);
        }
        for (final id in ids) {
          idToCat.putIfAbsent(id, () => key);
        }
      });
    }

    final Map<String, List<Question>> buckets = {};
    for (final q in rawQuestions) {
      final rawCat = idToCat[q.id] ?? q.category;
      final cat = rawCat.trim().isNotEmpty ? rawCat.trim() : 'General';
      if (!preferredOrder.contains(cat)) {
        preferredOrder.add(cat);
      }
      buckets.putIfAbsent(cat, () => []).add(q);
    }

    final List<Question> groupedQuestions = [];
    final Map<String, List<int>> groupedCatMap = {};
    for (final cat in preferredOrder) {
      final bucket = buckets[cat];
      if (bucket == null || bucket.isEmpty) continue;
      groupedQuestions.addAll(bucket);
      groupedCatMap[cat] = bucket.map((q) => q.id).toList();
    }

    questions.value = groupedQuestions;
    categoryMapping.value = groupedCatMap;
  }

  void jumpToCategory(String cat) {
    selectedCategory.value = "All";
    if (questions.isEmpty) return;
    if (cat == "All") {
      jumpTo(0);
      return;
    }
    final ids = categoryMapping[cat];
    int targetIdx = -1;
    if (ids != null && ids.isNotEmpty) {
      targetIdx = questions.indexWhere((q) => ids.contains(q.id));
    }
    if (targetIdx == -1) {
      targetIdx = questions.indexWhere(
        (q) => (q.category.trim().isNotEmpty ? q.category.trim() : 'General') == cat,
      );
    }
    if (targetIdx != -1) {
      jumpTo(targetIdx);
    }
  }

  bool get hasNextInExam {
    if (selectedCategory.value == "All") {
      return current.value < questions.length - 1;
    }
    final list = filteredQuestionIndices;
    final pos = list.indexOf(current.value);
    if (pos != -1 && pos < list.length - 1) return true;
    final cats = categoryMapping.keys.toList();
    final catPos = cats.indexOf(selectedCategory.value);
    return catPos != -1 && catPos < cats.length - 1;
  }

  List<int> get filteredQuestionIndices {
    if (selectedCategory.value == "All") {
      return List.generate(questions.length, (index) => index);
    }
    List<int> qIds = categoryMapping[selectedCategory.value] ?? [];
    List<int> indices = [];
    for (var id in qIds) {
      int idx = questions.indexWhere((q) => q.id == id);
      if (idx != -1) indices.add(idx);
    }
    indices.sort();
    return indices;
  }

  int examId = 0;
  Timer? timer; // 🔥 nullable for safety

  var remainingSeconds = 0.obs;
  var totalSeconds = 0;

  var totalTimeTaken = 0.obs;
  var categoryTimeTaken = <String, int>{}.obs;

  bool isLocalExam = false;

  var marked = <int>[].obs;

  // ================= LOAD QUESTIONS (NEW EXAM) =================

  Future<bool> loadQuestions(
    int id, {
    String? title,
    bool forceRefresh = false,
    bool isPractice = false,
  }) async {
    resetController(); // 🔥 CLEAR OLD STATE IMMEDIATELY
    examId = id;
    if (title != null) examTitle.value = title;

    try {
      final query = <String>[
        if (userId > 0) "userid=$userId",
        if (isPractice) "practice=1",
      ].join("&");
      final url = query.isNotEmpty
          ? "${AppConfig.testExam}$examId/?$query"
          : "${AppConfig.testExam}$examId/";

      final res = await AppHttpClient.get(
        Uri.parse(url),
        ttl: forceRefresh ? null : const Duration(minutes: 5),
        forceRefresh: forceRefresh,
      );

      if (res.statusCode == 200) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(
          await AppHttpClient.decodeJsonAsync(res.bodyBytes) as Map,
        );

        List<Question> loadedQuestions = [];
        if (data['questions'] != null && data['questions'] is List) {
          loadedQuestions = List<Question>.from(
            (data['questions'] as List).map((e) => Question.fromJson(e)),
          );
        }

        Map<String, List<int>>? loadedCatMap;
        if (data['category_mapping'] != null && data['category_mapping'] is Map) {
          loadedCatMap = (data['category_mapping'] as Map).map(
            (key, value) => MapEntry(key.toString(), List<int>.from(value)),
          );
        }

        _applyGroupedQuestions(loadedQuestions, rawCatMap: loadedCatMap);

        // Save total count
        final prefs = await SharedPreferences.getInstance();
        prefs.setInt("exam_${id}_total", questions.length);
        remainingSeconds.value = 0;
        startTimer();
        return questions.isNotEmpty;
      } else {
        String errMsg = "Failed to load exam data (Status: ${res.statusCode})";
        try {
          final parsed = json.decode(res.body);
          if (parsed is Map && parsed['error'] != null) {
            errMsg = parsed['error'].toString();
          }
        } catch (_) {}
        Get.snackbar("Unavailable", errMsg, snackPosition: SnackPosition.BOTTOM);
        return false;
      }
    } catch (e) {
      Get.snackbar("Error", "Check your internet connection", snackPosition: SnackPosition.BOTTOM);
      return false;
    }
  }

  // ================= SET PRELOADED QUESTIONS (GENERATED EXAM) =================

  void setPreloadedQuestions(int id, String title, List<Question> qList, {Map<String, List<int>>? catMap}) {
    resetController();
    examId = id;
    examTitle.value = title;
    _applyGroupedQuestions(qList, rawCatMap: catMap);

    selectedCategory.value = "All";

    // Save total count in preferences
    SharedPreferences.getInstance().then((prefs) {
      prefs.setInt("exam_${id}_total", questions.length);
    });

    remainingSeconds.value = 0;
    startTimer();
  }

  // ================= LOAD QUESTIONS ONLY (RESUME) =================

  Future<void> loadQuestionsOnly(int id, {String? title}) async {
    examId = id;
    if (title != null) examTitle.value = title;

    try {
      final res = await AppHttpClient.get(
        Uri.parse("${AppConfig.testExam}$examId/"),
        ttl: const Duration(minutes: 5),
      );

      if (res.statusCode == 200) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(
          await AppHttpClient.decodeJsonAsync(res.bodyBytes) as Map,
        );

        List<Question> loadedQuestions = [];
        if (data['questions'] != null && data['questions'] is List) {
          loadedQuestions = List<Question>.from(
            (data['questions'] as List).map((e) => Question.fromJson(e)),
          );
        }

        Map<String, List<int>>? loadedCatMap;
        if (data['category_mapping'] != null && data['category_mapping'] is Map) {
          loadedCatMap = (data['category_mapping'] as Map).map(
            (key, value) => MapEntry(key.toString(), List<int>.from(value)),
          );
        }

        _applyGroupedQuestions(loadedQuestions, rawCatMap: loadedCatMap);

        // Update total count
        final prefs = await SharedPreferences.getInstance();
        prefs.setInt("exam_${id}_total", questions.length);
      }
    } catch (_) {}
  }

  // ================= TIMER =================

  void startTimer() {
    // 🔥 Cancel previous timer if exists
    timer?.cancel();

    totalSeconds = questions.length * 45;

    // If resumed exam → remainingSeconds already loaded, else initialize it
    if (remainingSeconds.value == 0) {
      remainingSeconds.value = totalSeconds;
    }

    timer = Timer.periodic(Duration(seconds: 1), (t) async {
      if (remainingSeconds.value > 0) {
        remainingSeconds.value--;

        totalTimeTaken.value++;
        if (questions.isNotEmpty && current.value >= 0 && current.value < questions.length) {
          String cat = questions[current.value].category;
          categoryTimeTaken[cat] = (categoryTimeTaken[cat] ?? 0) + 1;
        }

        // ⭐ KEEP YOUR FEATURE — save every second
        saveProgress();
      } else {
        timer?.cancel();

        await submitResult();
        await clearProgress(examId);

        Get.offAllNamed('/analysis');
        Get.snackbar("Time Up", "Exam auto submitted");
      }
    });
  }

  // ================= RESULT CALCULATIONS =================

  int get total => questions.length;
  int get attempted => answers.length;
  int get notAttempted => total - attempted;

  int get correct {
    int c = 0;
    for (int i = 0; i < questions.length; i++) {
      if (answers[i] == questions[i].answer) c++;
    }
    return c;
  }

  int get wrong => attempted - correct;
  double get percentage => total == 0 ? 0 : (correct / total) * 100;

  // ================= SELECT ANSWER =================

  Future<void> selectAnswer(String ans) async {
    answers[current.value] = ans;
    status[current.value] = QuestionStatus.answered;

    saveProgress();

    // 🕒 WAIT 400 ms so user sees selection
    await Future.delayed(const Duration(milliseconds: 400));

    next();
  }

  // ================= MARK REVIEW =================

  void markReview() {
    status[current.value] = QuestionStatus.review;
    saveProgress();
  }

  // ================= NAVIGATION =================

  void next() {
    if (selectedCategory.value == "All") {
      if (current.value < questions.length - 1) {
        current.value++;
        saveProgress();
      }
      return;
    }
    final list = filteredQuestionIndices;
    final pos = list.indexOf(current.value);
    if (pos != -1 && pos < list.length - 1) {
      current.value = list[pos + 1];
      saveProgress();
    } else {
      final cats = categoryMapping.keys.toList();
      final catPos = cats.indexOf(selectedCategory.value);
      if (catPos != -1 && catPos < cats.length - 1) {
        selectedCategory.value = cats[catPos + 1];
      }
    }
  }

  void previous() {
    if (current.value > 0) {
      current.value--;
      saveProgress();
    }
  }

  void jumpTo(int index) {
    current.value = index;
    saveProgress();
  }

  // ================= PALETTE COLORS =================

  Color getColor(int index) {
    // current question
    if (current.value == index) {
      return Colors.blue;
    }

    // marked for review
    if (marked.contains(index)) {
      return Colors.orange;
    }

    // answered
    if (answers.containsKey(index)) {
      return Colors.green;
    }

    // unanswered
    return Colors.grey;
  }

  // ================= REVIEW COLOR =================

  Color getReviewColor(int index, String option) {
    var q = questions[index];
    var userAns = answers[index];

    if (option == q.answer) return Colors.green;
    if (option == userAns && userAns != q.answer) return Colors.red;

    return Colors.grey.shade200;
  }

  // ================= SNAPSHOT =================

  Map<String, dynamic> buildSnapshot() {
    Map<String, dynamic> data = {};

    for (int i = 0; i < questions.length; i++) {
      data[i.toString()] = {
        "question": questions[i].question,
        "questionImage": questions[i].questionImage,
        "options": questions[i].options,
        "optionImages": questions[i].optionImages,
        "selected": answers[i],
        "correct": questions[i].answer,
        "description": questions[i].description,
      };
    }

    return data;
  }

  // ================= SUBMIT RESULT =================

  Future<void> submitResult() async {
    final snap = buildSnapshot();

    snapshot.value = snap;

    Map<String, dynamic> timeData = {
      "Total": totalTimeTaken.value,
    };
    categoryTimeTaken.forEach((key, value) {
      timeData[key] = value;
    });

    // 🔥 Send to server only for real exam
    if (!isLocalExam) {
      final response = await AppHttpClient.postJson(
        Uri.parse("${AppConfig.baseUrl}jsoninsertapi"),
        body: {
          "userid": userId,
          "examids": examId,
          "qresponse": snap,
          "mark": correct,
          "time_taken": timeData,
        },
      );

      if (response.statusCode != 200) {
        print("API ERROR: ${response.statusCode} - ${response.body}");
        Get.snackbar("Error", "Failed to submit result to server");
      }

      final prefs = await SharedPreferences.getInstance();
      int attempts = prefs.getInt("exam_${examId}_attempts") ?? 0;
      attempts++;
      prefs.setInt("exam_${examId}_attempts", attempts);

      await clearProgress(examId);
    }

    // 🏆 If Exam Battle mode, show only marks and do not navigate to analysis or review
    if (isBattle.value) {
      timer?.cancel();
      final int userScore = correct;
      final int totalQ = questions.length;
      isBattle.value = false;

      Get.dialog(
        PopScope(
          canPop: false,
          child: Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1B8A4E).withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.military_tech_rounded,
                      color: Color(0xFF1B8A4E),
                      size: 48,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    "Battle Completed!",
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0D3320),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          "YOUR SCORE",
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                            color: Colors.grey,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          "$userScore / $totalQ",
                          style: const TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1B8A4E),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    "Marks submitted successfully. Rankings and position will be displayed in Battle Results when published.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey.shade600,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: () {
                        Get.offAllNamed('/exambattle');
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1B8A4E),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        "Go to Battle Arena",
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        barrierDismissible: false,
      );
      return;
    }

    Get.offAllNamed('/review');
  }

  // ================= FETCH RESULT =================

 Future<void> fetchResult() async {
  final response = await AppHttpClient.postJson(
    Uri.parse("${AppConfig.baseUrl}getresultapi"),
    body: {
      "userid": userId,
      "examids": examId,
      "attempt": attempt   // 🔥 ADD THIS
    },
  );

  if (response.statusCode == 200) {
    final data = json.decode(response.body);
    final qresponse = data['qresponse'];

    if (qresponse != null && qresponse is Map && qresponse.isNotEmpty) {
      snapshot.value = Map<String, dynamic>.from(qresponse);
    } else {
      snapshot.value = {};
    }

    final timeData = data['time_taken'];
    if (timeData != null && timeData is Map) {
      if (timeData['Total'] != null) {
        totalTimeTaken.value = timeData['Total'] as int;
      }
      categoryTimeTaken.clear();
      timeData.forEach((key, value) {
        if (key != 'Total' && value is int) {
          categoryTimeTaken[key] = value;
        }
      });
    }
  }
}

  // ================= SAVE PROGRESS (PER EXAM) =================

  Future<void> saveProgress() async {
    if (isLocalExam || isBattle.value) return;
    final prefs = await AppHttpClient.getPrefs();

    prefs.setInt("exam_${examId}_current", current.value);

    prefs.setString(
      "exam_${examId}_answers",
      jsonEncode(answers.map((k, v) => MapEntry(k.toString(), v))),
    );

    prefs.setString(
      "exam_${examId}_status",
      jsonEncode(status.map((k, v) => MapEntry(k.toString(), v.index))),
    );

    prefs.setInt("exam_${examId}_total", questions.length); // 🔥 SAVE TOTAL
    prefs.setInt("exam_${examId}_remainingSeconds", remainingSeconds.value);
    
    prefs.setInt("exam_${examId}_totalTimeTaken", totalTimeTaken.value);
    prefs.setString("exam_${examId}_categoryTimeTaken", jsonEncode(categoryTimeTaken));

    // 🔥 Track last exam ID & name for global resume
    final prevLastExamId = prefs.getString('last_exam_id');
    prefs.setString('last_exam_id', examId.toString());
    prefs.setString('last_exam_name', examTitle.value);

    if (prevLastExamId != examId.toString() && Get.isRegistered<HomeController>()) {
      Get.find<HomeController>().loadLocalStats();
    }
  }

  // ================= LOAD PROGRESS =================

  Future<bool> loadProgress(int id, {String? title}) async {
    if (title != null) examTitle.value = title;
    final prefs = await SharedPreferences.getInstance();

    if (!prefs.containsKey("exam_${id}_current")) return false;

    examId = id;

    current.value = prefs.getInt("exam_${id}_current") ?? 0;
    remainingSeconds.value = prefs.getInt("exam_${id}_remainingSeconds") ?? 0;
    totalTimeTaken.value = prefs.getInt("exam_${id}_totalTimeTaken") ?? 0;
    
    String? catTimeStr = prefs.getString("exam_${id}_categoryTimeTaken");
    if (catTimeStr != null) {
      Map<String, dynamic> map = jsonDecode(catTimeStr);
      categoryTimeTaken.value = map.map((k, v) => MapEntry(k, v as int));
    }

    // restore answers
    String? ansStr = prefs.getString("exam_${id}_answers");
    if (ansStr != null) {
      Map<String, dynamic> map = jsonDecode(ansStr);
      answers.value = map.map((k, v) => MapEntry(int.parse(k), v));
    }

    // restore status
    String? statStr = prefs.getString("exam_${id}_status");
    if (statStr != null) {
      Map<String, dynamic> map = jsonDecode(statStr);
      status.value = map.map(
        (k, v) => MapEntry(int.parse(k), QuestionStatus.values[v]),
      );
    }

    await loadQuestionsOnly(id);
    startTimer();

    return true;
  }

  Future<bool> hasProgressForExam(int id) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey("exam_${id}_current");
  }

  // ================= CLEAR PROGRESS =================

  Future<void> clearProgress(int id) async {
    if (isLocalExam) return;
    timer?.cancel();

    final prefs = await SharedPreferences.getInstance();

    await prefs.remove("exam_${id}_current");
    await prefs.remove("exam_${id}_answers");
    await prefs.remove("exam_${id}_status");
    await prefs.remove("exam_${id}_remainingSeconds");
    await prefs.remove("exam_${id}_totalTimeTaken");
    await prefs.remove("exam_${id}_categoryTimeTaken");

    if (Get.isRegistered<HomeController>()) {
      Get.find<HomeController>().loadLocalStats();
    }
  }

  //=================local exam=================
  void loadLocalQuestions(List qlist) {
    resetController();

    isLocalExam = true;
    examId = -1;
    answers.clear();
    status.clear();
    current.value = 0;

    final localQuestions = qlist.map<Question>((q) {
      List<String> opts = [];

      /// CASE 1: API option1 option2 option3 option4
      List apiOptions = [
        q["option1"],
        q["option2"],
        q["option3"],
        q["option4"],
      ];

      opts = apiOptions
          .where((o) {
            return o != null && o.toString().trim().isNotEmpty;
          })
          .map((o) => o.toString())
          .toList();

      /// CASE 2: API has options array
      if (opts.isEmpty && q["options"] != null && q["options"].length > 0) {
        opts = List<String>.from(q["options"]);
      }

      /// CASE 3: if still empty → start with correct answer
      if (opts.isEmpty) {
        String correct = q["answer"] ?? "";
        if (correct.isNotEmpty) {
          opts.add(correct);
        }
      }

      /// 🔥 Fill missing options
      int dummyIndex = 1;
      while (opts.length < 4) {
        opts.add("Option $dummyIndex");
        dummyIndex++;
      }

      opts.shuffle();

      return Question(
        id: q["id"] ?? qlist.indexOf(q),
        category: (q["category"] ?? "General").toString(),
        question: q["question"],
        questionImage: q["question_image"]?.toString(),
        options: opts,
        optionImages: [
          q["option1_image"]?.toString(),
          q["option2_image"]?.toString(),
          q["option3_image"]?.toString(),
          q["option4_image"]?.toString(),
        ],
        answer: q["answer"],
        description: q["description"] ?? "",
      );
    }).toList();

    _applyGroupedQuestions(localQuestions);

    remainingSeconds.value = questions.length * 45;

    startTimer();
  }

  void toggleMarkReview() {
    int qIndex = current.value;

    if (marked.contains(qIndex)) {
      marked.remove(qIndex);
    } else {
      marked.add(qIndex);
    }

    marked.refresh();
  }

  //=====================rest controller===========================
  void resetController() {
    timer?.cancel();

    questions.clear();
    answers.clear();
    status.clear();
    marked.clear();
    totalTimeTaken.value = 0;
    categoryTimeTaken.clear();

    current.value = 0;
    selectedCategory.value = "All";
    categoryMapping.clear();
  }

  
 
// ================= ATTEMPT COUNT =================

Future<int> getAttemptCount(int examId) async {

  final prefs = await SharedPreferences.getInstance();

  return prefs.getInt("exam_${examId}_attempts") ?? 0;

}

// ================= GET PROGRESS SUMMARY USING EXAM ID =================

  Future<Map<String, dynamic>> getProgressSummary(int examId) async {
    final prefs = await SharedPreferences.getInstance();
    
    int total = prefs.getInt("exam_${examId}_total") ?? 0;
    String? ansStr = prefs.getString("exam_${examId}_answers");

    if (ansStr == null) {
      return {
        "answered": 0,
        "total": total,
        "finished": false
      };
    }

    Map<String, dynamic> map = jsonDecode(ansStr);
    int answered = map.length;

    int remaining = prefs.getInt("exam_${examId}_remainingSeconds") ?? 0;
    bool finished = remaining == 0 && answered > 0;

    return {
      "answered": answered,
      "total": total,
      "finished": finished
    };
  }


//======================check resume availability for exam id========================
Future<void> checkResume() async {
  final prefs = await SharedPreferences.getInstance();
  hasResume.value = false;

  // 1. Get last tracked exam ID
  String lastIdStr = prefs.getString('last_exam_id') ?? '';
  if (lastIdStr.isEmpty) return;

  int id = int.tryParse(lastIdStr) ?? 0;
  if (id <= 0) return;

  // 2. Verify if progress exists for this ID
  if (prefs.containsKey("exam_${id}_current")) {
    resumeExamId.value = id;

    // 3. Extract answers count
    String? ansStr = prefs.getString("exam_${id}_answers");
    if (ansStr != null) {
      Map<String, dynamic> map = jsonDecode(ansStr);
      resumeAnswered.value = map.length;
    } else {
      resumeAnswered.value = 0;
    }

    // 4. Extract total questions
    resumeTotal.value = prefs.getInt("exam_${id}_total") ?? 50;

    // 5. Extract time left
    resumeTimeLeft.value = prefs.getInt("exam_${id}_remainingSeconds") ?? 0;

    hasResume.value = true;
  }
}

}
