import 'package:flutter_test/flutter_test.dart';
import 'package:psc_exam/smart_note_parser.dart';
import 'package:psc_exam/summary_card_model.dart';

void main() {
  group('SmartNoteParser', () {
    test('Decomposes messy Delhi Sultanate & Vijayanagara note into clean groups and sub-points', () {
      const point =
          "തറൈൻ യുദ്ധങ്ങൾ (1191 പൃഥ്വിരാജ് ചൗഹാൻ വിജയിച്ചു; 1192 മുഹമ്മദ് ഘോറി വിജയിച്ചു); "
          "അടിമ വംശം (1206-1290): ഖുത്ബുദ്ദീൻ ഐബക് ('ലാഖ് ബക്ഷ്', ഖുത്ബ് മിനാർ ആരംഭിച്ചു), "
          "ഇൽത്തുമിഷ് (ഖുത്ബ് മിനാർ പൂർത്തിയാക്കി, 'തങ്ക' & 'ജിത്തൽ' നാണയങ്ങൾ), "
          "റസിയ സുൽത്താൻ (ആദ്യ വനിതാ ഭരണാധികാരി), ബാൽബൻ ('ചോരയും ഇരുമ്പും'); "
          "ഖിൽജി (1290-1320): അലാവുദ്ദീൻ ഖിൽജി (കമ്പോള നിയന്ത്രണം, മാലിക് കഫൂർ); "
          "തുഗ്ലക്ക് (1320-1414): മുഹമ്മദ് ബിൻ തുഗ്ലക്ക് ('ബുദ്ധിമാനായ വിഡ്ഢി', ഇബ്നു ബത്തൂത്ത), "
          "ഫിറോസ് ഷാ തുഗ്ലക്ക് (ജലസേചന കനാലുകൾ, രാഗദർപ്പൺ), 1398 തിമൂർ ആക്രമണം; "
          "സയ്യിദ് (1414-1451) & ലോധി (1451-1526): സിക്കന്ദർ ലോധി (ആഗ്ര നഗരം), അവസാന സുൽത്താൻ ഇബ്രാഹിം ലോധി; "
          "വിജയനഗരം (1336): ഹരിഹരൻ, ബുക്കൻ (വിദ്യാരണ്യൻ, ഹമ്പി), "
          "കൃഷ്ണദേവരായർ (അമുക്തമാല്യദ, 'അഷ്ടദിഗ്ഗജങ്ങൾ'), 1565 തളിക്കോട്ട യുദ്ധം";

      const desc =
          "ഡൽഹി സുൽത്താനത്തിൽ അടിമ, ഖിൽജി, തുഗ്ലക്ക്, സയ്യിദ്, ലോധി വംശങ്ങൾ ഭരിച്ചു (1206-1526). "
          "1336-ൽ ഹരിഹരനും ബുക്കനും വിജയനഗര സാമ്രാജ്യം സ്ഥാപിച്ചു; 1565-ലെ തളിക്കോട്ട യുദ്ധം അതിന്റെ തകർച്ചയ്ക്ക് കാരണമായി.";

      const summary = "# ഡൽഹി സുൽത്താനത്ത് & വിജയനഗര സാമ്രാജ്യം #\n$point";

      final parsed = SmartNoteParser.parseSyllabusStudyData(
        topicTitle: "ഡൽഹി സുൽത്താനത്ത് & വിജയനഗര സാമ്രാജ്യം",
        description: desc,
        summary: summary,
        point: point,
      );

      // Should not duplicate `point` in keyHighlights since it matches `summary`
      expect(parsed.keyHighlights, isEmpty);
      expect(parsed.overviewPoints.length, equals(2));
      expect(parsed.sections.length, equals(1));

      final groups = parsed.sections.first.groups;
      expect(groups.length, equals(6));

      // Group 1: Tarain battles split on inner ';'
      expect(groups[0].isGroup, isTrue);
      expect(groups[0].title, equals('തറൈൻ യുദ്ധങ്ങൾ'));
      expect(groups[0].items.length, equals(2));
      expect(groups[0].items[0].badge, equals('1191'));
      expect(groups[0].items[1].badge, equals('1192'));

      // Group 2: Slave Dynasty with period badge & 4 rulers
      expect(groups[1].isGroup, isTrue);
      expect(groups[1].title, equals('അടിമ വംശം'));
      expect(groups[1].badge, equals('1206-1290'));
      expect(groups[1].items.length, equals(4));
      expect(groups[1].items[0].label, equals('ഖുത്ബുദ്ദീൻ ഐബക്'));
      expect(groups[1].items[0].detail, contains('ലാഖ് ബക്ഷ്'));
      expect(groups[1].items[1].label, equals('ഇൽത്തുമിഷ്'));

      // Group 4: Tughlaq has 3 items including 1398 Timur invasion
      expect(groups[3].title, equals('തുഗ്ലക്ക്'));
      expect(groups[3].badge, equals('1320-1414'));
      expect(groups[3].items.length, equals(3));
      expect(groups[3].items[2].badge, equals('1398'));

      // Auto-generated recall cards should be populated even when API point_by_point is empty
      expect(parsed.recallCards.length, greaterThanOrEqualTo(5));
    });

    test('Deduplicates repeated # Category # blocks and repeated overview lines', () {
      const dupSummary = '''
# ഫ്രഞ്ചുകാർ മയ്യഴിയിൽ എത്തിയതും വിട്ടുപോയതും #
1725-ൽ മയ്യഴിയിൽ എത്തി; 1954-ൽ കേരളത്തിൽ നിന്ന് അവസാനം പോയി
# ഫ്രഞ്ചുകാർ മയ്യഴിയിൽ എത്തിയതും വിട്ടുപോയതും #
1725-ൽ മയ്യഴിയിൽ എത്തി; 1954-ൽ കേരളത്തിൽ നിന്ന് അവസാനം പോയി
''';
      const dupDesc = '''
ഫ്രഞ്ചുകാർ 1725-ൽ മയ്യഴിയിൽ എത്തി; 1954-ൽ കേരളത്തിൽ നിന്ന് ഏറ്റവും അവസാനം പോയ യൂറോപ്യൻ ശക്തിയാണ്.
ഫ്രഞ്ചുകാർ 1725-ൽ മയ്യഴിയിൽ എത്തി; 1954-ൽ കേരളത്തിൽ നിന്ന് ഏറ്റവും അവസാനം പോയ യൂറോപ്യൻ ശക്തിയാണ്.
''';

      final parsed = SmartNoteParser.parseSyllabusStudyData(
        topicTitle: 'ഫ്രഞ്ചുകാർ മയ്യഴിയിൽ എത്തിയതും വിട്ടുപോയതും',
        description: dupDesc,
        summary: dupSummary,
      );

      expect(parsed.overviewPoints.length, equals(1));
      expect(parsed.sections.length, equals(1));
      expect(parsed.sections.first.groups.length, equals(2));

      final cards = SummaryCardModel.parse(dupSummary);
      expect(cards.length, equals(1));
      expect(cards.first.items.length, equals(2));
    });

    test('Splits pipe-delimited summary items cleanly in SummaryCardModel', () {
      const sum = '''
# ശ്രീനാരായണഗുരു #
ശാരദാക്ഷേത്രം - 1912 | അദ്വൈതാശ്രമം - 1913
''';
      final cards = SummaryCardModel.parse(sum);
      expect(cards.length, equals(1));
      expect(cards.first.items.length, equals(2));
      expect(cards.first.items[0].label, equals('ശാരദാക്ഷേത്രം'));
      expect(cards.first.items[0].value, equals('1912'));
      expect(cards.first.items[1].label, equals('അദ്വൈതാശ്രമം'));
      expect(cards.first.items[1].value, equals('1913'));
    });

    test('Keeps unique short point as keyHighlights when distinct from summary', () {
      final parsed = SmartNoteParser.parseSyllabusStudyData(
        topicTitle: 'ശ്രീനാരായണഗുരു',
        description: '1856-ൽ ചെമ്പഴന്തിയിൽ ജനിച്ചു.',
        summary: '# ശ്രീനാരായണഗുരു #\nശാരദാക്ഷേത്രം - 1912 | അദ്വൈതാശ്രമം - 1913',
        point: 'അരുവിപ്പുറം പ്രതിഷ്ഠ (1888), എസ്.എൻ.ഡി.പി. യോഗം (1903 മെയ് 15)',
      );

      expect(parsed.keyHighlights.length, equals(2));
      expect(parsed.keyHighlights[0].label, equals('അരുവിപ്പുറം പ്രതിഷ്ഠ'));
      expect(parsed.keyHighlights[0].badge, equals('1888'));
    });

    test('Filters out leaked Harappan/unrelated ancestor questions on leaf topic', () {
      const summary =
          "# ഡൽഹി സുൽത്താനത്ത് & വിജയനഗര സാമ്രാജ്യം #\n"
          "അടിമ വംശം (1206-1290): ഖുത്ബുദ്ദീൻ ഐബക് ('ലാഖ് ബക്ഷ്'), ഇൽത്തുമിഷ്; "
          "വിജയനഗരം (1336): കൃഷ്ണദേവരായർ (ഹമ്പി)";
      final parsed = SmartNoteParser.parseSyllabusStudyData(
        topicTitle: 'ഡൽഹി സുൽത്താനത്ത് & വിജയനഗര സാമ്രാജ്യം',
        description: '',
        summary: summary,
      );

      final fakePool = <dynamic>[
        {
          'id': 855,
          'master_keyword': 'രാഷ്ട്രീയ ചരിത്രം (പ്രാചീനവും മധ്യകാലവുമായ ഇന്ത്യ)',
          'question': 'താഴെ പറയുന്നവയിൽ ഹാരപ്പൻ സംസ്കാരവുമായി ബന്ധപ്പെട്ട് തെറ്റായ പ്രസ്താവന ഏത്?',
          'answer': 'ഹാരപ്പൻ സംസ്കാരം ഒരു ഇരുമ്പ് യുഗ സംസ്കാരം ആയിരുന്നു',
        },
        {
          'id': 856,
          'master_keyword': 'രാഷ്ട്രീയ ചരിത്രം (പ്രാചീനവും മധ്യകാലവുമായ ഇന്ത്യ)',
          'question': "'ലാഖ് ബക്ഷ്' എന്നറിയപ്പെട്ടിരുന്ന ഡൽഹി സുൽത്താൻ ആര്?",
          'answer': 'കുത്ബുദ്ദീൻ ഐബക്',
        },
        {
          'id': 857,
          'master_keyword': 'രാഷ്ട്രീയ ചരിത്രം (പ്രാചീനവും മധ്യകാലവുമായ ഇന്ത്യ)',
          'question': "ചരിത്രപ്രസിദ്ധമായ 'ഹമ്പി' ഏത് സംസ്ഥാനത്താണ്?",
          'answer': 'കർണാടക (വിജയനഗര സാമ്രാജ്യം)',
        },
        for (int i = 0; i < 40; i++)
          {
            'id': 1000 + i,
            'master_keyword': 'സ്വാതന്ത്ര്യ സമരവും മഹാത്മാഗാന്ധിയും',
            'question': 'ഗാന്ധിജി പങ്കെടുത്ത സമ്മേളനം $i?',
            'answer': 'ബെൽഗാം',
          },
      ];

      final filtered = SmartNoteParser.filterLeakedLeafQuestions(
        topicTitle: 'ഡൽഹി സുൽത്താനത്ത് & വിജയനഗര സാമ്രാജ്യം',
        parsedNote: parsed,
        questions: fakePool,
        isLeaf: true,
      );

      expect(filtered.length, equals(2));
      expect(filtered.map((q) => q['id']), equals([856, 857]));
    });
  });
}
