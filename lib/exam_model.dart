class Exam {
  final int id;
  final String category;
  final String specialization;
  final bool locked;
  final int totalQuestions;
  final String accessType; // 🔥 ADD THIS
  final String? instructions;
  final String? description;
  final List<dynamic> plans; // 💎 Subscription Plans
  final String type;
  final DateTime? startTime;
  final bool resultPublished;
  final bool watchAdToUnlock;
  final bool watchAdOnExit;
  final bool watchAdForNoPlan;
  final List<dynamic> watchAdPlans;
  final bool isAdLocked;

  Exam({
    required this.id,
    required this.category,
    required this.specialization,
    required this.locked,
    required this.totalQuestions,
    required this.accessType, // 🔥 ADD THIS
    this.instructions,
    this.description,
    this.plans = const [],
    this.type = "mock",
    this.startTime,
    this.resultPublished = false,
    this.watchAdToUnlock = false,
    this.watchAdOnExit = false,
    this.watchAdForNoPlan = false,
    this.watchAdPlans = const [],
    this.isAdLocked = false,
  });

  static bool _parseBool(dynamic val) {
    return val == true || val == "true" || val == 1;
  }

  static List<dynamic> _parseList(dynamic val) {
    if (val is List) return List<dynamic>.from(val);
    return const [];
  }

  factory Exam.fromJson(Map<String, dynamic> json) {
    // Calculate total from qid list or questions if available
    int total = 0;
    if (json['qid'] != null && json['qid'] is List) {
      total = (json['qid'] as List).length;
    } else if (json['questions'] != null && json['questions'] is List) {
      total = (json['questions'] as List).length;
    } else if (json['question_count'] != null) {
      total = int.tryParse(json['question_count'].toString()) ?? 0;
    }

    String categoryStr = (json['category'] ?? "Exam").toString();
    String spec = (json['specialization'] ?? "").toString().trim();
    if (spec.isEmpty) {
      spec = categoryStr.isNotEmpty ? categoryStr : "Exam";
    }

    DateTime? parsedStartTime;
    if (json['start_time'] != null && json['start_time'].toString().isNotEmpty) {
      try {
        parsedStartTime = DateTime.parse(json['start_time'].toString());
      } catch (_) {}
    } else if (json['startTime'] != null && json['startTime'].toString().isNotEmpty) {
      try {
        parsedStartTime = DateTime.parse(json['startTime'].toString());
      } catch (_) {}
    }

    return Exam(
      id: int.tryParse((json['id'] ?? json['exam_id'] ?? 0).toString()) ?? 0,
      category: categoryStr,
      specialization: spec,
      locked: _parseBool(json['locked']) || _parseBool(json['is_locked']),
      totalQuestions: total,
      accessType: (json['access_type'] ?? json['accessType'] ?? "free").toString().toLowerCase(),
      instructions: json['instructions']?.toString(),
      description: json['description']?.toString(),
      plans: _parseList(json['plans']),
      type: (json['type'] ?? 'mock').toString(),
      startTime: parsedStartTime,
      resultPublished: _parseBool(json['result_published']),
      watchAdToUnlock: _parseBool(json['watch_ad_to_unlock']),
      watchAdOnExit: _parseBool(json['watch_ad_on_exit']),
      watchAdForNoPlan: _parseBool(json['watch_ad_for_no_plan']),
      watchAdPlans: _parseList(json['watch_ad_plans']),
      isAdLocked: _parseBool(json['is_ad_locked']),
    );
  }

  factory Exam.fromDetailJson(
    Map<String, dynamic> data, {
    required int examId,
    dynamic fallbackItem,
    String fallbackTitle = "Exam",
  }) {
    final fallbackMap = fallbackItem is Map ? fallbackItem : const {};
    final parsed = Exam.fromJson({
      ...data,
      'id': examId,
      'category': data['category'] ?? fallbackMap['category'] ?? 'Exam',
      'specialization': data['specialization'] ?? fallbackTitle,
      'locked': _parseBool(data['admin_locked']) || _parseBool(fallbackMap['locked']),
      'access_type': data['access_type'] ?? fallbackMap['access_type'] ?? 'free',
      'plans': _parseList(data['plans']).isNotEmpty ? data['plans'] : (fallbackMap['plans'] ?? const []),
      'watch_ad_to_unlock': _parseBool(data['watch_ad_to_unlock']) || _parseBool(fallbackMap['watch_ad_to_unlock']),
      'watch_ad_on_exit': _parseBool(data['watch_ad_on_exit']) || _parseBool(fallbackMap['watch_ad_on_exit']),
      'watch_ad_for_no_plan': _parseBool(data['watch_ad_for_no_plan']) || _parseBool(fallbackMap['watch_ad_for_no_plan']),
      'watch_ad_plans': _parseList(data['watch_ad_plans']).isNotEmpty
          ? data['watch_ad_plans']
          : (fallbackMap['watch_ad_plans'] ?? const []),
      'is_ad_locked': _parseBool(data['is_ad_locked']) || _parseBool(fallbackMap['is_ad_locked']),
    });
    if (parsed.totalQuestions > 0) return parsed;
    return Exam(
      id: parsed.id,
      category: parsed.category,
      specialization: parsed.specialization,
      locked: parsed.locked,
      totalQuestions: int.tryParse(fallbackMap['total_questions']?.toString() ?? "50") ?? 50,
      accessType: parsed.accessType,
      instructions: parsed.instructions,
      description: parsed.description,
      plans: parsed.plans,
      type: parsed.type,
      startTime: parsed.startTime,
      resultPublished: parsed.resultPublished,
      watchAdToUnlock: parsed.watchAdToUnlock,
      watchAdOnExit: parsed.watchAdOnExit,
      watchAdForNoPlan: parsed.watchAdForNoPlan,
      watchAdPlans: parsed.watchAdPlans,
      isAdLocked: parsed.isAdLocked,
    );
  }
}