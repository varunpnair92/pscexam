import 'package:flutter/material.dart';
import 'smart_note_parser.dart';

class SummaryItem {
  final String label;
  final String? value;
  final String rawText;

  SummaryItem({
    required this.label,
    this.value,
    required this.rawText,
  });

  bool get hasValue => value != null && value!.trim().isNotEmpty;
}

class SummaryCardModel {
  final String title;
  final List<SummaryItem> items;
  final String rawBlock;

  SummaryCardModel({
    required this.title,
    required this.items,
    this.rawBlock = '',
  });

  int get count => items.length;

  /// Clean display title (strips any leading/trailing # or extra whitespace)
  String get cleanTitle {
    String t = title.trim();
    while (t.startsWith('#')) {
      t = t.substring(1).trim();
    }
    while (t.endsWith('#')) {
      t = t.substring(0, t.length - 1).trim();
    }
    return t.isNotEmpty ? t : "Summary";
  }

  /// Short category name (e.g. "പൊതുവിജ്ഞാനം" from "പൊതുവിജ്ഞാനം (General Knowledge) - ആദ്യം / അവസാനം")
  String get shortTitle {
    String t = cleanTitle;
    if (t.contains('(')) {
      t = t.substring(0, t.indexOf('(')).trim();
    } else if (t.contains('-')) {
      t = t.substring(0, t.indexOf('-')).trim();
    }
    return t.isNotEmpty ? t : cleanTitle;
  }

  /// Copies this card's points as formatted text
  String toShareText() {
    final buffer = StringBuffer();
    buffer.writeln("# $cleanTitle");
    for (final item in items) {
      if (item.hasValue) {
        buffer.writeln("• ${item.label} - ${item.value}");
      } else {
        buffer.writeln("• ${item.rawText}");
      }
    }
    return buffer.toString().trim();
  }

  /// Returns topic-specific Icon and Color accent for card header
  IconData get icon {
    final lower = cleanTitle.toLowerCase();
    if (lower.contains('പൊതുവിജ്ഞാനം') || lower.contains('general knowledge')) {
      return Icons.lightbulb_outline_rounded;
    } else if (lower.contains('ഭൂമിശാസ്ത്രം') || lower.contains('geography')) {
      return Icons.public_rounded;
    } else if (lower.contains('ചരിത്രം') || lower.contains('history')) {
      return Icons.history_edu_rounded;
    } else if (lower.contains('രാഷ്ട്രീയം') || lower.contains('politics')) {
      return Icons.account_balance_rounded;
    } else if (lower.contains('സാഹിത്യം') || lower.contains('literature')) {
      return Icons.menu_book_rounded;
    } else if (lower.contains('സിനിമ') || lower.contains('cinema')) {
      return Icons.movie_creation_outlined;
    } else if (lower.contains('കായികം') || lower.contains('sports')) {
      return Icons.sports_soccer_rounded;
    } else if (lower.contains('വിദ്യാഭ്യാസം') || lower.contains('education')) {
      return Icons.school_rounded;
    } else if (lower.contains('കൃഷി') || lower.contains('agriculture')) {
      return Icons.eco_rounded;
    } else if (lower.contains('വ്യവസായം') || lower.contains('industry')) {
      return Icons.precision_manufacturing_rounded;
    } else if (lower.contains('ചുരുക്കം') || lower.contains('summary') || lower.contains('quick')) {
      return Icons.summarize_rounded;
    }
    return Icons.auto_stories_rounded;
  }

  Color get accentColor {
    final lower = cleanTitle.toLowerCase();
    if (lower.contains('പൊതുവിജ്ഞാനം') || lower.contains('general knowledge')) {
      return const Color(0xFF1B8A4E); // Green
    } else if (lower.contains('ഭൂമിശാസ്ത്രം') || lower.contains('geography')) {
      return const Color(0xFF0284C7); // Sky / Blue
    } else if (lower.contains('ചരിത്രം') || lower.contains('history')) {
      return const Color(0xFFB45309); // Amber / Bronze
    } else if (lower.contains('രാഷ്ട്രീയം') || lower.contains('politics')) {
      return const Color(0xFF6366F1); // Indigo
    } else if (lower.contains('സാഹിത്യം') || lower.contains('literature')) {
      return const Color(0xFF8B5CF6); // Purple
    } else if (lower.contains('സിനിമ') || lower.contains('cinema')) {
      return const Color(0xFFE11D48); // Rose
    } else if (lower.contains('കായികം') || lower.contains('sports')) {
      return const Color(0xFFEA580C); // Orange
    } else if (lower.contains('വിദ്യാഭ്യാസം') || lower.contains('education')) {
      return const Color(0xFF0D9488); // Teal
    } else if (lower.contains('കൃഷി') || lower.contains('agriculture')) {
      return const Color(0xFF15803D); // Emerald
    } else if (lower.contains('വ്യവസായം') || lower.contains('industry')) {
      return const Color(0xFF475569); // Slate
    } else if (lower.contains('ചുരുക്കം') || lower.contains('summary') || lower.contains('quick')) {
      return const Color(0xFF0F766E); // Deep Teal
    }
    return const Color(0xFF1B8A4E);
  }

  /// Parses card models from raw summary text or summary_lines list.
  /// Supports both `# Heading #\nline1\nline2` and `#\nHeading\nline1\n#` delimiter styles.
  static List<SummaryCardModel> parse(String? rawSummary, {List<dynamic>? rawLines}) {
    final List<String> allLines = [];
    if (rawSummary != null && rawSummary.contains('#')) {
      allLines.addAll(
        rawSummary.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty),
      );
    } else if (rawLines != null &&
        rawLines.isNotEmpty &&
        rawLines.any((e) => e.toString().contains('#'))) {
      allLines.addAll(
        rawLines.map((e) => e.toString().trim()).where((l) => l.isNotEmpty),
      );
    }

    if (allLines.isEmpty) return [];

    final List<SummaryCardModel> cards = [];
    String? currentTitle;
    List<String> currentBody = [];
    bool expectHeading = false;

    void flushCurrent() {
      if (currentTitle == null && currentBody.isEmpty) return;
      final List<String> blockLines = [
        if (currentTitle != null && currentTitle!.trim().isNotEmpty) currentTitle!.trim(),
        ...currentBody,
      ];
      _addBlockFromLines(cards, blockLines);
      currentTitle = null;
      currentBody = [];
    }

    for (final line in allLines) {
      if (line.startsWith('#')) {
        // Strip leading and trailing '#' to distinguish standalone '#' from '# Title #'
        String stripped = line;
        while (stripped.startsWith('#')) {
          stripped = stripped.substring(1).trim();
        }
        while (stripped.endsWith('#')) {
          stripped = stripped.substring(0, stripped.length - 1).trim();
        }

        if (stripped.isEmpty) {
          // Bare '#' delimiter: ends the active section and expects next line to be heading
          flushCurrent();
          expectHeading = true;
        } else {
          // '# Heading #' or '# Heading': starts a new delimited section immediately
          flushCurrent();
          currentTitle = stripped;
          expectHeading = false;
        }
        continue;
      }

      if (expectHeading) {
        currentTitle = line;
        expectHeading = false;
      } else {
        if (currentTitle == null) {
          currentTitle = line;
        } else {
          currentBody.add(line);
        }
      }
    }

    flushCurrent();

    // Merge/deduplicate identical category cards (e.g. duplicate # Title # blocks from API)
    final Map<String, SummaryCardModel> mergedByTitle = {};
    final List<String> titleOrder = [];
    for (final c in cards) {
      final normTitle = SmartNoteParser.normalizeForDedup(c.cleanTitle);
      if (!mergedByTitle.containsKey(normTitle)) {
        mergedByTitle[normTitle] = c;
        titleOrder.add(normTitle);
      } else {
        final existing = mergedByTitle[normTitle]!;
        final seenItems = existing.items
            .map((it) => SmartNoteParser.normalizeForDedup(it.rawText))
            .toSet();
        final combinedItems = [...existing.items];
        for (final it in c.items) {
          final normIt = SmartNoteParser.normalizeForDedup(it.rawText);
          if (normIt.isNotEmpty && !seenItems.contains(normIt)) {
            seenItems.add(normIt);
            combinedItems.add(it);
          }
        }
        mergedByTitle[normTitle] = SummaryCardModel(
          title: existing.title,
          items: combinedItems,
          rawBlock: existing.rawBlock,
        );
      }
    }

    return [for (final k in titleOrder) mergedByTitle[k]!];
  }

  static void _addBlockFromLines(List<SummaryCardModel> cards, List<String> lines) {
    if (lines.isEmpty) return;
    final title = lines.first;
    final List<SummaryItem> items = [];
    final Set<String> seenItemNorms = {};

    void addRawPoint(String rawPoint) {
      final norm = SmartNoteParser.normalizeForDedup(rawPoint);
      if (norm.isEmpty || seenItemNorms.contains(norm)) return;
      seenItemNorms.add(norm);

      final parsed = SmartNoteParser.parsePointChunk(rawPoint);
      if (parsed.isGroup) {
        final header = parsed.badge.isNotEmpty
            ? '${parsed.title} (${parsed.badge})'
            : parsed.title;
        final bullets = parsed.items.map((it) {
          if (it.hasStructuredParts) {
            return it.badge.isNotEmpty
                ? '${it.label} (${it.badge}) — ${it.detail}'
                : '${it.label} — ${it.detail}';
          }
          return it.badge.isNotEmpty && it.detail.isNotEmpty
              ? '${it.badge}: ${it.detail}'
              : it.rawText;
        }).join('\n• ');
        items.add(SummaryItem(
          label: header,
          value: '• $bullets',
          rawText: rawPoint,
        ));
        return;
      }

      final single = parsed.singleItem;
      if (single != null && single.hasStructuredParts) {
        final label = single.badge.isNotEmpty
            ? '${single.label} (${single.badge})'
            : single.label;
        items.add(SummaryItem(
          label: label,
          value: single.detail,
          rawText: rawPoint,
        ));
      } else if (single != null &&
          single.badge.isNotEmpty &&
          single.detail.isNotEmpty) {
        items.add(SummaryItem(
          label: single.badge,
          value: single.detail,
          rawText: rawPoint,
        ));
      } else if (rawPoint.contains(' - ')) {
        final idx = rawPoint.indexOf(' - ');
        items.add(SummaryItem(
          label: rawPoint.substring(0, idx).trim(),
          value: rawPoint.substring(idx + 3).trim(),
          rawText: rawPoint,
        ));
      } else if (rawPoint.contains(' : ')) {
        final idx = rawPoint.indexOf(' : ');
        items.add(SummaryItem(
          label: rawPoint.substring(0, idx).trim(),
          value: rawPoint.substring(idx + 3).trim(),
          rawText: rawPoint,
        ));
      } else {
        items.add(SummaryItem(
          label: rawPoint,
          value: null,
          rawText: rawPoint,
        ));
      }
    }

    for (int i = 1; i < lines.length; i++) {
      for (final pt in SmartNoteParser.splitDenseLineIntoPoints(lines[i])) {
        addRawPoint(pt);
      }
    }

    if (lines.length == 1 && lines.first.contains(' - ')) {
      final idx = lines.first.indexOf(' - ');
      items.add(SummaryItem(
        label: lines.first.substring(0, idx).trim(),
        value: lines.first.substring(idx + 3).trim(),
        rawText: lines.first,
      ));
      cards.add(SummaryCardModel(title: "വിവരം (Info)", items: items, rawBlock: lines.join('\n')));
    } else {
      cards.add(SummaryCardModel(title: title, items: items, rawBlock: lines.join('\n')));
    }
  }
}
