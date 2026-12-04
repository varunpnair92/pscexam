/// Smart, parenthesis-aware parser for PSC study notes (`point`, `summary`, `description`).
/// Turns dense semicolon/colon/pipe-packed paragraphs into clean, deduplicated,
/// point-by-point structured groups and quick-recall flashcards.
library;

class SmartPointItem {
  final String label;
  final String detail;
  final String badge;
  final String rawText;

  const SmartPointItem({
    this.label = '',
    this.detail = '',
    this.badge = '',
    required this.rawText,
  });

  bool get hasStructuredParts => label.isNotEmpty && detail.isNotEmpty;
}

class SmartPointGroup {
  final String title;
  final String badge;
  final List<SmartPointItem> items;
  final SmartPointItem? singleItem;

  const SmartPointGroup({
    this.title = '',
    this.badge = '',
    this.items = const [],
    this.singleItem,
  });

  bool get isGroup => title.isNotEmpty && items.isNotEmpty;
}

class SmartNoteSection {
  final String title;
  final List<SmartPointGroup> groups;

  const SmartNoteSection({
    required this.title,
    required this.groups,
  });

  int get totalPointsCount {
    int count = 0;
    for (final g in groups) {
      count += g.isGroup ? g.items.length : 1;
    }
    return count;
  }
}

class SmartParsedStudyNote {
  final List<String> overviewPoints;
  final List<SmartPointItem> keyHighlights;
  final List<SmartNoteSection> sections;
  final List<Map<String, String>> recallCards;

  const SmartParsedStudyNote({
    required this.overviewPoints,
    required this.keyHighlights,
    required this.sections,
    required this.recallCards,
  });

  bool get isEmpty =>
      overviewPoints.isEmpty && keyHighlights.isEmpty && sections.isEmpty;
}

class SmartNoteParser {
  static final RegExp _citationRe = RegExp(
    r'\[citation:\s*[^\]]+\]|\[\d+\]',
    caseSensitive: false,
  );
  static final RegExp _leadingBulletRe = RegExp(r'^(?:[•\-\*]|\d+[\.\)])\s+');
  static final RegExp _trailingParenRe = RegExp(r'^(.+?)\s*\(([^()]+)\)\s*$');
  static final RegExp _leadingYearRe = RegExp(
    r'^((?:BCE\s*)?\d{3,4}(?:[-/]\d{2,4})?)\s+(.+)$',
    caseSensitive: false,
  );
  static final RegExp _yearLikeRe = RegExp(
    r'^(?:BCE\s*)?\d{3,4}(?:\s*[-/–]\s*(?:BCE\s*)?\d{2,4})?(?:\s+[\u0D00-\u0D7FA-Za-z0-9.]+)?$',
    caseSensitive: false,
  );

  static String cleanRaw(String? raw) {
    if (raw == null) return '';
    final cleaned = raw.replaceAll(_citationRe, '').trim();
    if (cleaned.toLowerCase() == 'null' || cleaned.toLowerCase() == 'none') {
      return '';
    }
    return cleaned;
  }

  /// Normalizes text for duplicate detection (ignores punctuation/whitespace differences).
  static String normalizeForDedup(String text) {
    return text
        .replaceAll(_citationRe, '')
        .replaceAll(RegExp(r'[#\s\.\,\;\:\-\—\|\(\)]+'), ' ')
        .trim()
        .toLowerCase();
  }

  /// Splits [text] on [delimiter] ONLY at top level (outside `()`, `[]`, `{}` and balanced quotes).
  static List<String> splitTopLevel(
    String text,
    String delimiter, {
    bool respectQuotes = false,
  }) {
    if (text.isEmpty) return const [];
    final List<String> parts = [];
    int parenDepth = 0;
    int bracketDepth = 0;
    bool inDoubleQuote = false;
    bool inSingleQuote = false;
    int start = 0;

    for (int i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch == '(') {
        parenDepth++;
      } else if (ch == ')') {
        if (parenDepth > 0) parenDepth--;
      } else if (ch == '[') {
        bracketDepth++;
      } else if (ch == ']') {
        if (bracketDepth > 0) bracketDepth--;
      } else if (respectQuotes && ch == '"') {
        inDoubleQuote = !inDoubleQuote;
      } else if (respectQuotes && ch == "'") {
        // Avoid treating internal apostrophes (e.g. India's) as quote toggles.
        final prevIsWord = i > 0 && RegExp(r'[A-Za-z0-9]').hasMatch(text[i - 1]);
        final nextIsWord =
            i + 1 < text.length && RegExp(r'[A-Za-z0-9]').hasMatch(text[i + 1]);
        if (!(prevIsWord && nextIsWord)) {
          inSingleQuote = !inSingleQuote;
        }
      }

      if (parenDepth == 0 &&
          bracketDepth == 0 &&
          !inDoubleQuote &&
          !inSingleQuote &&
          text.startsWith(delimiter, i)) {
        final piece = text.substring(start, i).trim();
        if (piece.isNotEmpty) parts.add(piece);
        start = i + delimiter.length;
        i += delimiter.length - 1;
      }
    }

    final tail = text.substring(start).trim();
    if (tail.isNotEmpty) parts.add(tail);
    return parts;
  }

  /// Finds the first index of [target] at top level (outside `()`, `[]`).
  static int indexOfTopLevel(String text, String target) {
    int parenDepth = 0;
    int bracketDepth = 0;
    for (int i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch == '(') {
        parenDepth++;
      } else if (ch == ')') {
        if (parenDepth > 0) parenDepth--;
      } else if (ch == '[') {
        bracketDepth++;
      } else if (ch == ']') {
        if (bracketDepth > 0) bracketDepth--;
      } else if (parenDepth == 0 &&
          bracketDepth == 0 &&
          text.startsWith(target, i)) {
        return i;
      }
    }
    return -1;
  }

  /// Breaks a raw block line into discrete top-level point strings (`|` and `;`).
  static List<String> splitDenseLineIntoPoints(String rawLine) {
    final clean = cleanRaw(rawLine).replaceFirst(_leadingBulletRe, '').trim();
    if (clean.isEmpty) return const [];

    final List<String> results = [];
    for (final pipeChunk in splitTopLevel(clean, '|')) {
      final semiChunks = splitTopLevel(pipeChunk, ';');
      for (final chunk in semiChunks) {
        final trimmed = chunk.trim();
        if (trimmed.isNotEmpty) {
          results.add(trimmed);
        }
      }
    }
    return results.isNotEmpty ? results : [clean];
  }

  /// Parses one dense chunk into either a [SmartPointGroup] (heading + sub-points)
  /// or a single [SmartPointItem].
  static SmartPointGroup parsePointChunk(String rawChunk) {
    final chunk = cleanRaw(rawChunk).replaceFirst(_leadingBulletRe, '').trim();
    if (chunk.isEmpty) {
      return const SmartPointGroup(singleItem: SmartPointItem(rawText: ''));
    }

    // 1. Check top-level colon `Heading (opt): sub1, sub2, ...`
    final int colonIdx = _findTopLevelDelimiter(chunk, ':');
    if (colonIdx > 0) {
      final left = chunk.substring(0, colonIdx).trim();
      final right = chunk.substring(colonIdx + 1).trim();
      if (left.isNotEmpty &&
          right.isNotEmpty &&
          !left.toLowerCase().startsWith('http')) {
        final commaItems = splitTopLevel(right, ',', respectQuotes: true);
        final bool hasSubEntities = commaItems.length >= 2 &&
            (commaItems.any((e) =>
                    e.contains('(') || e.contains(' - ') || e.contains(':')) ||
                right.length > 55 ||
                commaItems.length >= 3);

        if (hasSubEntities) {
          final (title, badge) = _extractTitleAndBadge(left);
          final parsedItems = commaItems.map(_parseSingleItem).toList();
          return SmartPointGroup(
            title: title,
            badge: badge,
            items: parsedItems,
          );
        }

        // Otherwise treat as a crisp single Key -> Value point
        final (label, badge) = _extractTitleAndBadge(left);
        return SmartPointGroup(
          singleItem: SmartPointItem(
            label: label,
            detail: right,
            badge: badge,
            rawText: chunk,
          ),
        );
      }
    }

    // 2. Check `Heading (item1; item2; ...)` where inner parens contain `;` or `|`
    final parenMatch = _trailingParenRe.firstMatch(chunk);
    if (parenMatch != null) {
      final head = parenMatch.group(1)!.trim();
      final inner = parenMatch.group(2)!.trim();
      if (inner.contains(';') || inner.contains('|')) {
        final innerParts = splitDenseLineIntoPoints(inner);
        if (innerParts.length >= 2) {
          final (title, badge) = _extractTitleAndBadge(head);
          return SmartPointGroup(
            title: title,
            badge: badge,
            items: innerParts.map(_parseSingleItem).toList(),
          );
        }
      }
    }

    // 3. Fallback: parse as a single structured item
    return SmartPointGroup(singleItem: _parseSingleItem(chunk));
  }

  static int _findTopLevelDelimiter(String text, String ch) {
    int parenDepth = 0;
    int bracketDepth = 0;
    for (int i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '(') {
        parenDepth++;
      } else if (c == ')') {
        if (parenDepth > 0) parenDepth--;
      } else if (c == '[') {
        bracketDepth++;
      } else if (c == ']') {
        if (bracketDepth > 0) bracketDepth--;
      } else if (parenDepth == 0 && bracketDepth == 0 && c == ch) {
        // Require space after `:` (or be before digits/words clearly separating key:val)
        if (i + 1 < text.length && text[i + 1] == ' ') {
          return i;
        }
      }
    }
    return -1;
  }

  static (String, String) _extractTitleAndBadge(String raw) {
    final trimmed = raw.trim();
    final m = _trailingParenRe.firstMatch(trimmed);
    if (m != null) {
      final head = m.group(1)!.trim();
      final inner = m.group(2)!.trim();
      if (_yearLikeRe.hasMatch(inner) || inner.length <= 18) {
        return (head, inner);
      }
    }
    return (trimmed, '');
  }

  static SmartPointItem _parseSingleItem(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return const SmartPointItem(rawText: '');

    // Check explicit ` - ` or ` — ` or ` : `
    for (final sep in const [' - ', ' — ', ' : ']) {
      final idx = indexOfTopLevel(clean, sep);
      if (idx > 0) {
        final k = clean.substring(0, idx).trim();
        final v = clean.substring(idx + sep.length).trim();
        if (k.isNotEmpty && v.isNotEmpty && k.length < 60) {
          final (label, badge) = _extractTitleAndBadge(k);
          return SmartPointItem(
            label: label,
            detail: v,
            badge: badge,
            rawText: clean,
          );
        }
      }
    }

    // Check top-level `: `
    final colonIdx = _findTopLevelDelimiter(clean, ':');
    if (colonIdx > 0) {
      final k = clean.substring(0, colonIdx).trim();
      final v = clean.substring(colonIdx + 1).trim();
      if (k.isNotEmpty && v.isNotEmpty && k.length < 60 && !k.startsWith('http')) {
        final (label, badge) = _extractTitleAndBadge(k);
        return SmartPointItem(
          label: label,
          detail: v,
          badge: badge,
          rawText: clean,
        );
      }
    }

    // Check `Subject (period: details)` or `Subject (details)`
    final parenMatch = _trailingParenRe.firstMatch(clean);
    if (parenMatch != null) {
      final head = parenMatch.group(1)!.trim();
      final inner = parenMatch.group(2)!.trim();

      // e.g. `1684 (പണ്ടകശാല അനുമതി)`
      if (_yearLikeRe.hasMatch(head) && head.length <= 18) {
        return SmartPointItem(
          badge: head,
          detail: inner,
          rawText: clean,
        );
      }

      // e.g. `പോർച്ചുഗീസുകാർ (1498-1663: കൊച്ചി, കോഴിക്കോട്, കണ്ണൂർ)`
      final innerColon = inner.indexOf(': ');
      if (innerColon > 0) {
        final innerLeft = inner.substring(0, innerColon).trim();
        final innerRight = inner.substring(innerColon + 2).trim();
        if (_yearLikeRe.hasMatch(innerLeft) || innerLeft.length <= 18) {
          return SmartPointItem(
            label: head,
            badge: innerLeft,
            detail: innerRight,
            rawText: clean,
          );
        }
      }

      // e.g. `ആറ്റിങ്ങൽ കലാപം (1721 ഏപ്രിൽ 15)` -> keep label + badge
      if (_yearLikeRe.hasMatch(inner)) {
        final yearMatch = _leadingYearRe.firstMatch(head);
        if (yearMatch != null) {
          return SmartPointItem(
            badge: '${yearMatch.group(1)} • $inner',
            detail: yearMatch.group(2)!.trim(),
            rawText: clean,
          );
        }
        return SmartPointItem(
          label: head,
          badge: inner,
          rawText: clean,
        );
      }

      // e.g. `ഖുത്ബുദ്ദീൻ ഐബക് ('ലാഖ് ബക്ഷ്', ഖുത്ബ് മിനാർ ആരംഭിച്ചു)`
      // Also check if head starts with a year like `1773 റെഗുലേറ്റിംഗ് ആക്ട്`
      final yearLead = _leadingYearRe.firstMatch(head);
      if (yearLead != null) {
        return SmartPointItem(
          badge: yearLead.group(1)!,
          label: yearLead.group(2)!.trim(),
          detail: inner,
          rawText: clean,
        );
      }

      return SmartPointItem(
        label: head,
        detail: inner,
        rawText: clean,
      );
    }

    // Check leading timeline year e.g. `1398 തിമൂർ ആക്രമണം`
    final yearLead = _leadingYearRe.firstMatch(clean);
    if (yearLead != null) {
      return SmartPointItem(
        badge: yearLead.group(1)!,
        detail: yearLead.group(2)!.trim(),
        rawText: clean,
      );
    }

    return SmartPointItem(detail: clean, rawText: clean);
  }

  /// Parses full Syllabus topic payload (`description`, `summary`, `summaryLines`,
  /// `point`, `pointByPoint`) into deduplicated, structured sections + flashcards.
  static SmartParsedStudyNote parseSyllabusStudyData({
    required String topicTitle,
    required String description,
    required String summary,
    List<String> summaryLines = const [],
    String point = '',
    List<dynamic> apiPointByPoint = const [],
  }) {
    final String cleanDesc = cleanRaw(description);
    final String cleanSum = cleanRaw(summary);
    final String cleanPt = cleanRaw(point);

    // 1. Parse Summary sections (handling `# Header #` and `#\nHeader\n...\n#`)
    final List<SmartNoteSection> sections = _parseSections(
      rawSummary: cleanSum,
      summaryLines: summaryLines,
      fallbackTitle: topicTitle,
    );

    // Also parse `# Header #` blocks inside description if summary had none or extra blocks exist
    final Set<String> sectionTitleSeen =
        sections.map((s) => normalizeForDedup(s.title)).toSet();
    final StringBuffer plainDescBuf = StringBuffer();
    if (cleanDesc.contains('#')) {
      final descSections = _parseSections(
        rawSummary: cleanDesc,
        fallbackTitle: topicTitle,
      );
      for (final ds in descSections) {
        final normTitle = normalizeForDedup(ds.title);
        if (!sectionTitleSeen.contains(normTitle)) {
          sectionTitleSeen.add(normTitle);
          sections.add(ds);
        }
      }
    } else if (cleanDesc.isNotEmpty) {
      plainDescBuf.write(cleanDesc);
    }

    // 2. Deduplicate overview sentences from plain description
    final List<String> overviewPoints = [];
    final Set<String> seenOverview = {};
    final Set<String> sectionBodyNorms = {};
    for (final s in sections) {
      for (final g in s.groups) {
        if (g.singleItem != null) {
          sectionBodyNorms.add(normalizeForDedup(g.singleItem!.rawText));
        }
        for (final it in g.items) {
          sectionBodyNorms.add(normalizeForDedup(it.rawText));
        }
      }
    }

    final plainDesc = plainDescBuf.toString().trim();
    if (plainDesc.isNotEmpty) {
      for (final rawLine in plainDesc.split('\n')) {
        final line = rawLine.trim().replaceFirst(_leadingBulletRe, '').trim();
        if (line.isEmpty) continue;
        // Split sentences cleanly
        for (final sentence in _splitSentences(line)) {
          final cleanSentence = sentence.replaceFirst(_leadingBulletRe, '').trim();
          if (cleanSentence.isEmpty ||
              RegExp(r'^\d+[\.\)]?$').hasMatch(cleanSentence)) {
            continue;
          }
          final norm = normalizeForDedup(cleanSentence);
          if (norm.isEmpty || seenOverview.contains(norm)) continue;
          // Skip if exact same sentence already appears as the only summary line
          if (sectionBodyNorms.contains(norm)) continue;
          seenOverview.add(norm);
          overviewPoints.add(cleanSentence);
        }
      }
    }

    // 3. Key Highlights from `point` (skip if redundant with summary)
    final List<SmartPointItem> keyHighlights = [];
    if (cleanPt.isNotEmpty) {
      final normPt = normalizeForDedup(cleanPt);
      final String combinedSummaryNorm =
          normalizeForDedup(cleanSum.isNotEmpty ? cleanSum : summaryLines.join(' '));
      final bool isRedundant = combinedSummaryNorm.isNotEmpty &&
          (combinedSummaryNorm.contains(normPt) ||
              normPt.contains(combinedSummaryNorm));

      if (!isRedundant) {
        // Break `point` into clean highlight bullets/chips
        final List<String> ptChunks = cleanPt.contains(';') || cleanPt.contains('|')
            ? splitDenseLineIntoPoints(cleanPt)
            : (cleanPt.contains(',') &&
                    splitTopLevel(cleanPt, ',', respectQuotes: true).length >= 2)
                ? splitTopLevel(cleanPt, ',', respectQuotes: true)
                : [cleanPt];

        for (final c in ptChunks) {
          final parsed = _parseSingleItem(c);
          if (parsed.rawText.isNotEmpty) {
            keyHighlights.add(parsed);
          }
        }
      }
    }

    // 4. Build Recall Flashcards (prefer API `point_by_point`, fallback to parsed items)
    final List<Map<String, String>> recallCards = [];
    final Set<String> seenCardKeys = {};

    for (final raw in apiPointByPoint) {
      if (raw is Map) {
        final k = (raw['keyword'] ?? raw['name'] ?? '').toString().trim();
        final p = (raw['point'] ?? '').toString().trim();
        if (k.isNotEmpty && p.isNotEmpty) {
          final normK = normalizeForDedup(k);
          if (!seenCardKeys.contains(normK)) {
            seenCardKeys.add(normK);
            recallCards.add({'keyword': k, 'point': p});
          }
        }
      }
    }

    if (recallCards.isEmpty) {
      for (final sec in sections) {
        for (final g in sec.groups) {
          if (g.isGroup) {
            for (final it in g.items) {
              if (it.label.isNotEmpty && it.detail.isNotEmpty) {
                final k = g.badge.isNotEmpty
                    ? '${it.label} (${g.title})'
                    : it.label;
                final normK = normalizeForDedup(k);
                if (!seenCardKeys.contains(normK)) {
                  seenCardKeys.add(normK);
                  recallCards.add({'keyword': k, 'point': it.detail});
                }
              }
            }
          } else if (g.singleItem != null) {
            final it = g.singleItem!;
            if (it.label.isNotEmpty && it.detail.isNotEmpty) {
              final normK = normalizeForDedup(it.label);
              if (!seenCardKeys.contains(normK)) {
                seenCardKeys.add(normK);
                recallCards.add({
                  'keyword': it.badge.isNotEmpty ? '${it.label} (${it.badge})' : it.label,
                  'point': it.detail,
                });
              }
            } else if (it.badge.isNotEmpty && it.detail.isNotEmpty) {
              final normK = normalizeForDedup(it.badge);
              if (!seenCardKeys.contains(normK)) {
                seenCardKeys.add(normK);
                recallCards.add({'keyword': it.badge, 'point': it.detail});
              }
            }
          }
        }
      }
    }

    return SmartParsedStudyNote(
      overviewPoints: overviewPoints,
      keyHighlights: keyHighlights,
      sections: sections,
      recallCards: recallCards,
    );
  }

  static List<SmartNoteSection> _parseSections({
    required String rawSummary,
    List<String> summaryLines = const [],
    required String fallbackTitle,
  }) {
    final List<String> allLines = [];
    if (rawSummary.isNotEmpty) {
      allLines.addAll(
        rawSummary.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty),
      );
    } else if (summaryLines.isNotEmpty) {
      allLines.addAll(
        summaryLines.map((l) => l.trim()).where((l) => l.isNotEmpty),
      );
    }
    if (allLines.isEmpty) return const [];

    final bool hasHashHeaders = allLines.any((l) => l.startsWith('#'));
    final Map<String, List<String>> sectionLinesMap = {};
    final Map<String, String> sectionTitleMap = {};
    final List<String> sectionOrder = [];

    void addLineToSection(String title, String bodyLine) {
      final normTitle = normalizeForDedup(title);
      if (!sectionLinesMap.containsKey(normTitle)) {
        sectionLinesMap[normTitle] = [];
        sectionTitleMap[normTitle] = title;
        sectionOrder.add(normTitle);
      }
      sectionLinesMap[normTitle]!.add(bodyLine);
    }

    if (hasHashHeaders) {
      String? currentTitle;
      bool expectHeading = false;

      for (final line in allLines) {
        if (line.startsWith('#')) {
          String stripped = line;
          while (stripped.startsWith('#')) {
            stripped = stripped.substring(1).trim();
          }
          while (stripped.endsWith('#')) {
            stripped = stripped.substring(0, stripped.length - 1).trim();
          }
          if (stripped.isEmpty) {
            expectHeading = true;
            currentTitle = null;
          } else {
            currentTitle = stripped;
            expectHeading = false;
            final normT = normalizeForDedup(currentTitle);
            if (!sectionLinesMap.containsKey(normT)) {
              sectionLinesMap[normT] = [];
              sectionTitleMap[normT] = currentTitle;
              sectionOrder.add(normT);
            }
          }
          continue;
        }

        if (expectHeading) {
          currentTitle = line;
          expectHeading = false;
          final normT = normalizeForDedup(currentTitle);
          if (!sectionLinesMap.containsKey(normT)) {
            sectionLinesMap[normT] = [];
            sectionTitleMap[normT] = currentTitle;
            sectionOrder.add(normT);
          }
        } else {
          final targetTitle = currentTitle ??
              (fallbackTitle.trim().isNotEmpty ? fallbackTitle.trim() : 'Summary');
          addLineToSection(targetTitle, line);
        }
      }
    } else {
      final targetTitle =
          fallbackTitle.trim().isNotEmpty ? fallbackTitle.trim() : 'Key Points';
      for (final line in allLines) {
        addLineToSection(targetTitle, line);
      }
    }

    final List<SmartNoteSection> sections = [];
    for (final normTitle in sectionOrder) {
      final title = sectionTitleMap[normTitle] ?? fallbackTitle;
      final rawLines = sectionLinesMap[normTitle] ?? const [];
      final List<SmartPointGroup> groups = [];
      final Set<String> seenPointNorms = {};

      for (final line in rawLines) {
        for (final ptStr in splitDenseLineIntoPoints(line)) {
          final normPt = normalizeForDedup(ptStr);
          if (normPt.isEmpty || seenPointNorms.contains(normPt)) continue;
          seenPointNorms.add(normPt);
          final parsed = parsePointChunk(ptStr);
          if (parsed.isGroup ||
              (parsed.singleItem != null &&
                  parsed.singleItem!.rawText.isNotEmpty)) {
            groups.add(parsed);
          }
        }
      }

      if (groups.isNotEmpty) {
        sections.add(SmartNoteSection(title: title, groups: groups));
      }
    }

    return sections;
  }

  static List<String> _splitSentences(String text) {
    String protected = text
        .replaceAll('ഡോ.', 'ഡോ__DOT__')
        .replaceAll('ശ്രീ.', 'ശ്രീ__DOT__')
        .replaceAll('പ്രൊഫ.', 'പ്രൊഫ__DOT__')
        .replaceAll('മി.', 'മി__DOT__')
        .replaceAll('Dr.', 'Dr__DOT__')
        .replaceAll('Mr.', 'Mr__DOT__')
        .replaceAll('Mrs.', 'Mrs__DOT__')
        .replaceAll('Prof.', 'Prof__DOT__')
        .replaceAllMapped(
          RegExp(r'([\u0D00-\u0D7F]{1,3})\.\s*'),
          (m) => '${m.group(1)}__MALDOT__ ',
        )
        .replaceAllMapped(
          RegExp(r'\b([A-Za-z])\.\s*'),
          (m) => '${m.group(1)}__ENGDOT__ ',
        )
        .replaceAllMapped(
          RegExp(r'(?:^|(?<=\s))(\d+)\.\s+'),
          (m) => '${m.group(1)}__NUMDOT__ ',
        );

    final pieces = protected.split(RegExp(r'(?<=[\.\?!])\s+'));
    final List<String> out = [];
    for (final s in pieces) {
      final restored = s
          .replaceAll('ഡോ__DOT__', 'ഡോ.')
          .replaceAll('ശ്രീ__DOT__', 'ശ്രീ.')
          .replaceAll('പ്രൊഫ__DOT__', 'പ്രൊഫ.')
          .replaceAll('മി__DOT__', 'മി.')
          .replaceAll('Dr__DOT__', 'Dr.')
          .replaceAll('Mr__DOT__', 'Mr.')
          .replaceAll('Mrs__DOT__', 'Mrs.')
          .replaceAll('Prof__DOT__', 'Prof.')
          .replaceAll('__MALDOT__', '.')
          .replaceAll('__ENGDOT__', '.')
          .replaceAll('__NUMDOT__', '.')
          .trim();
      if (restored.isNotEmpty) out.add(restored);
    }
    return out.isNotEmpty ? out : [text.trim()];
  }

  static const Set<String> _genericTopicStopWords = {
    'കേരള',
    'കേരളത്തിലെ',
    'ഇന്ത്യ',
    'ഇന്ത്യൻ',
    'പ്രധാന',
    'ചരിത്ര',
    'ചരിത്രം',
    'പട്ടിക',
    'സാമ്രാജ്യം',
    'രാജവംശം',
    'കാലം',
    'കാലഘട്ടം',
    'പ്രസ്ഥാനം',
    'പ്രസ്ഥാനങ്ങൾ',
    'നിയമം',
    'നിയമങ്ങൾ',
    'പരിഷ്കാരം',
    'പരിഷ്കാരങ്ങൾ',
    'ഭരണാധികാരി',
    'സ്ഥാപകൻ',
    'സ്ഥാപകർ',
    'വംശം',
    'യുദ്ധം',
    'യുദ്ധങ്ങൾ',
    'സമ്മേളനം',
    'സമ്മേളനങ്ങൾ',
    'പ്രത്യേകതകൾ',
    'അവസാനം',
    'ആദ്യം',
  };

  static final RegExp _tokenSplitRe = RegExp(r'[\s():&\-,/;\.\|•]+');
  static final List<String> _malSuffixes = [
    'ുകളുടെ',
    'ിന്റെ',
    'യുടെ',
    'ന്റെ',
    'ത്തിലും',
    'ങ്ങളും',
    'ങ്ങൾ',
    'ത്തിലെ',
    'വും',
    'യും',
    'ിലെ',
    'കൾ',
    'ത്ത',
    'ം',
  ];

  static String _stemToken(String raw) {
    var w = raw.trim().toLowerCase();
    for (final suf in _malSuffixes) {
      if (w.length > suf.length + 3 && w.endsWith(suf)) {
        w = w.substring(0, w.length - suf.length);
        break;
      }
    }
    if (w.endsWith('സാമ്രാജ്യം') && w.length > 12) {
      w = w.substring(0, w.length - 'സാമ്രാജ്യം'.length);
    }
    return w;
  }

  static Set<String> _extractTokens(String text) {
    final Set<String> tokens = {};
    for (final part in text.split(_tokenSplitRe)) {
      final clean = part.replaceAll(RegExp(r'''['"?!]'''), '').trim();
      if (clean.length < 4 || RegExp(r'^\d+$').hasMatch(clean)) continue;
      if (_genericTopicStopWords.contains(clean.toLowerCase())) continue;
      final stem = _stemToken(clean);
      if (stem.length >= 4 && !_genericTopicStopWords.contains(stem)) {
        tokens.add(stem);
      }
    }
    return tokens;
  }

  /// Safeguard against loose backend trigram fallback (e.g. `trigram_threshold: 0.05` / `0.25`)
  /// leaking unrelated ancestor questions (such as Harappan inside Delhi Sultanate) into a leaf topic.
  static List<dynamic> filterLeakedLeafQuestions({
    required String topicTitle,
    required SmartParsedStudyNote parsedNote,
    required List<dynamic> questions,
    required bool isLeaf,
  }) {
    if (!isLeaf || questions.length <= 35) return questions;

    final titleTokens = _extractTokens(topicTitle);
    if (titleTokens.isEmpty) return questions;

    // If >= 30% of questions already have a master_keyword matching the topic title, keep all.
    int directMkMatches = 0;
    for (final q in questions) {
      if (q is! Map) continue;
      final mk = (q['master_keyword'] ?? '').toString().toLowerCase();
      if (titleTokens.any((t) => mk.contains(t))) {
        directMkMatches++;
      }
    }
    if (directMkMatches >= (questions.length * 0.3)) {
      return questions;
    }

    // Build specific entity tokens from topic title + structured group titles & item labels.
    final Set<String> matchTokens = {...titleTokens};
    for (final sec in parsedNote.sections) {
      for (final g in sec.groups) {
        if (g.title.isNotEmpty) {
          matchTokens.addAll(_extractTokens(g.title));
        }
        for (final it in g.items) {
          if (it.label.isNotEmpty) {
            matchTokens.addAll(_extractTokens(it.label));
          }
        }
        if (g.singleItem != null && g.singleItem!.label.isNotEmpty) {
          matchTokens.addAll(_extractTokens(g.singleItem!.label));
        }
      }
    }

    final List<dynamic> filtered = [];
    for (final q in questions) {
      if (q is! Map) continue;
      final hay =
          '${q['question'] ?? ''} ${q['answer'] ?? ''} ${q['description'] ?? ''} ${q['master_keyword'] ?? ''}'
              .toLowerCase();
      if (matchTokens.any((t) => hay.contains(t))) {
        filtered.add(q);
      }
    }

    if (filtered.isNotEmpty && filtered.length < (questions.length * 0.7)) {
      return filtered;
    }
    return questions;
  }
}
