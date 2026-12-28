final RegExp _examPaperCodeRegExp = RegExp(
  r'^\d{1,4}/\d{4}(?:-[a-z0-9]+)?$',
  caseSensitive: false,
);
final RegExp _examPaperTitleRegExp = RegExp(
  r'^\d{4}\s+.*\(\d+/\d{4}',
  caseSensitive: false,
);
final RegExp _mockModelRegExp = RegExp(
  r'^(?:mock|model)[-\s_]?\d+$',
  caseSensitive: false,
);
final RegExp _suffixExamRegExp = RegExp(
  r'^[a-z0-9_-]+-exam$',
  caseSensitive: false,
);
final RegExp _yearCourseExamRegExp = RegExp(
  r'^(?:ldc|lgs|rrb)\s*[-_]?\s*20\d{2}$',
  caseSensitive: false,
);
final RegExp _prelimsMainsRegExp = RegExp(
  r'\b(?:preliminary\s+exam(?:ination)?|main\s+exam(?:ination)?|level\s+main\s+exam|prelims?\s+stage)\b',
  caseSensitive: false,
);

const Set<String> _exactExamTerms = {
  'exam',
  'exams',
  'pyq',
  'pyq ldc',
  'ldc-exam',
  'lgs-exam',
  'ldc exam',
  'lgs exam',
  'model exam',
  'mock test',
  'live exam',
  'booster exam',
  'മോഡൽ പരീക്ഷ',
};

/// Returns true when [rawTerm] names an exam/PYQ node, paper code, or exam hierarchy path
/// that must stay hidden in search results and keyword associations.
bool isExamMappedKeyword(String? rawTerm) {
  final s = (rawTerm ?? '').trim();
  if (s.isEmpty) return false;
  final low = s.toLowerCase();

  if (_exactExamTerms.contains(low)) return true;
  if (_prelimsMainsRegExp.hasMatch(s)) return true;

  if (_examPaperTitleRegExp.hasMatch(s) ||
      _examPaperCodeRegExp.hasMatch(s) ||
      _mockModelRegExp.hasMatch(s) ||
      _suffixExamRegExp.hasMatch(s) ||
      _yearCourseExamRegExp.hasMatch(s)) {
    return true;
  }

  // Catch hierarchy breadcrumbs/paths mentioning exam trees like "ldc -> exam" or "pyq -> ..."
  if (low.contains('->') || low.contains('›') || low.contains('>')) {
    final parts = low
        .split(RegExp(r'->|›|>'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty);
    for (final part in parts) {
      if (_exactExamTerms.contains(part) ||
          _suffixExamRegExp.hasMatch(part) ||
          _examPaperCodeRegExp.hasMatch(part) ||
          _mockModelRegExp.hasMatch(part)) {
        return true;
      }
    }
  }

  return false;
}

/// Filters and normalizes `children` returned by `keyword-search-summary/`
/// into non-exam associated topic maps.
List<Map<String, dynamic>> extractAssociatedKeywords(dynamic rawChildren) {
  if (rawChildren is! List) return const [];
  final List<Map<String, dynamic>> out = [];
  final Set<String> seen = {};

  for (final item in rawChildren) {
    if (item is Map) {
      final kw = (item['keyword'] ?? item['name'] ?? '').toString().trim();
      final hierarchy = (item['hierarchy'] ?? item['parent'] ?? '').toString().trim();
      if (kw.isEmpty || isExamMappedKeyword(kw) || isExamMappedKeyword(hierarchy)) {
        continue;
      }
      final key = kw.toLowerCase();
      if (!seen.add(key)) continue;
      final idVal = item['id'];
      out.add({
        'id': idVal is int ? idVal : int.tryParse(idVal?.toString() ?? ''),
        'keyword': kw,
        'point': (item['point'] ?? '').toString().trim(),
        'category': (item['category'] ?? '').toString().trim(),
        'description': (item['description'] ?? '').toString().trim(),
        'summary': (item['summary'] ?? '').toString().trim(),
        'year': (item['year'] ?? '').toString().trim(),
      });
    } else if (item != null) {
      final kw = item.toString().trim();
      if (kw.isEmpty || isExamMappedKeyword(kw)) continue;
      final key = kw.toLowerCase();
      if (!seen.add(key)) continue;
      out.add({
        'id': null,
        'keyword': kw,
        'point': '',
        'category': '',
        'description': '',
        'summary': '',
        'year': '',
      });
    }
  }
  return out;
}

/// Removes exam-mapped keyword tags from question payloads before rendering chips.
List<dynamic> sanitizeSearchQuestions(List<dynamic> rawQuestions) {
  return rawQuestions.map((q) {
    if (q is! Map) return q;
    final copy = Map<String, dynamic>.from(q);
    final rawKws = copy['keywords'];
    if (rawKws is List) {
      copy['keywords'] = rawKws
          .where((k) => k != null && !isExamMappedKeyword(k.toString()))
          .toList();
    }
    return copy;
  }).toList();
}
