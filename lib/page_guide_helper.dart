import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_theme.dart';
import 'spotlight_tour.dart';

class PageGuideStep {
  final String title;
  final String detail;
  final IconData icon;

  const PageGuideStep({
    required this.title,
    required this.detail,
    this.icon = Icons.check_circle_outline_rounded,
  });
}

class PageGuideConfig {
  final String pageKey;
  final String title;
  final String subtitle;
  final String? exampleBadge;
  final List<PageGuideStep> steps;

  const PageGuideConfig({
    required this.pageKey,
    required this.title,
    required this.subtitle,
    this.exampleBadge,
    required this.steps,
  });
}

/// Central catalog of per-page "How to Use" guides shown on first visit and
/// re-openable via the `?` help icon on each screen.
class PageGuides {
  PageGuides._();

  static const PageGuideConfig keywordSearch = PageGuideConfig(
    pageKey: 'keyword_search',
    title: 'How to Use Multi-Keyword Search',
    subtitle: 'Combine multiple keywords to narrow down exact PSC topics.',
    exampleBadge: 'Example: Search "നദികൾ" → then add "കേരളം" for Kerala Rivers',
    steps: [
      PageGuideStep(
        title: '1. Search First Keyword (e.g. നദികൾ)',
        detail: 'Type "നദികൾ" and press search. It shows all questions & notes related to rivers.',
        icon: Icons.search_rounded,
      ),
      PageGuideStep(
        title: '2. Add Second Keyword to Filter (e.g. കേരളം)',
        detail: 'Search "കേരളം" next. Both keyword chips combine automatically so you get only "നദികൾ" related to "കേരളം"!',
        icon: Icons.filter_alt_rounded,
      ),
      PageGuideStep(
        title: '3. Tap Chips, Study Mode or Points',
        detail: 'Tap any individual keyword chip to focus on it alone, tap "All" to combine again, or tick "Show Point" / open Study Mode.',
        icon: Icons.auto_stories_rounded,
      ),
    ],
  );

  static const PageGuideConfig studySearch = PageGuideConfig(
    pageKey: 'study_search',
    title: 'How to Use Study Search',
    subtitle: 'Search any topic in Malayalam or English (Manglish) to study notes & MCQs.',
    exampleBadge: 'Example: Try "ശ്രീനാരായണഗുരു" or "mauryas"',
    steps: [
      PageGuideStep(
        title: '1. Search Any Topic',
        detail: 'Type a topic name in Malayalam or Manglish and tap search to load descriptions, summary points & MCQs.',
        icon: Icons.search_rounded,
      ),
      PageGuideStep(
        title: '2. Switch Reading & Quiz Views',
        detail: 'Use top bar icons for Swipe Read, Study Mode flashcards, or Graph Mind Map.',
        icon: Icons.chrome_reader_mode_rounded,
      ),
    ],
  );

  static const PageGuideConfig masterKeyword = PageGuideConfig(
    pageKey: 'master_keyword',
    title: 'How to Navigate Topic Hierarchy',
    subtitle: 'Drill down step-by-step from Main Subject to Sub-topics.',
    exampleBadge: 'Example: LDC → പൊതുവിജ്ഞാനം → കേരളം → നവോത്ഥാനം',
    steps: [
      PageGuideStep(
        title: '1. Tap Any Subject Card or Search',
        detail: 'Select a root card (or search a keyword) to open its child chapters and sub-topics.',
        icon: Icons.account_tree_rounded,
      ),
      PageGuideStep(
        title: '2. Use Breadcrumbs & Study Button',
        detail: 'Tap breadcrumbs at the top to jump back any level, or tap Study Mode to read the current topic.',
        icon: Icons.auto_stories_rounded,
      ),
    ],
  );

  static const PageGuideConfig parentNavigation = PageGuideConfig(
    pageKey: 'parent_navigation',
    title: 'How to Browse Sub-Topics',
    subtitle: 'Explore child topics grouped under the selected parent category.',
    steps: [
      PageGuideStep(
        title: '1. Pick a Child Topic Card',
        detail: 'Each card represents a focused sub-topic inside this section.',
        icon: Icons.grid_view_rounded,
      ),
      PageGuideStep(
        title: '2. Open Notes & Practice Questions',
        detail: 'Tap a card to view point-by-point study notes and related previous PSC questions.',
        icon: Icons.quiz_rounded,
      ),
    ],
  );

  static const PageGuideConfig searchParentNavigation = PageGuideConfig(
    pageKey: 'search_parent_navigation',
    title: 'How to Use Parent Topic Search',
    subtitle: 'Find any broad subject to explore all child chapters beneath it.',
    exampleBadge: 'Example: Search "കേരളം" or "ചരിത്രം"',
    steps: [
      PageGuideStep(
        title: '1. Search a Parent Category',
        detail: 'Enter a broad topic (like "കേരളം") to list all sub-topics under it.',
        icon: Icons.search_rounded,
      ),
      PageGuideStep(
        title: '2. Tap Any Sub-Topic to Study',
        detail: 'Select a child topic card to open its description, points, and MCQs.',
        icon: Icons.menu_book_rounded,
      ),
    ],
  );

  static const PageGuideConfig timeline = PageGuideConfig(
    pageKey: 'timeline',
    title: 'How to Use Historical Timeline',
    subtitle: 'Revise historical events sorted chronologically by year.',
    exampleBadge: 'Example: Try "കേരള സമരങ്ങൾ" or "സ്വാതന്ത്ര്യ സമരം"',
    steps: [
      PageGuideStep(
        title: '1. Enter Event / Movement Keyword',
        detail: 'Search a keyword or pick one of the suggested history topics.',
        icon: Icons.timeline_rounded,
      ),
      PageGuideStep(
        title: '2. Revise Year-by-Year Order',
        detail: 'Events appear in ascending year order so you can memorize dates & chronology effortlessly.',
        icon: Icons.calendar_month_rounded,
      ),
    ],
  );

  static const PageGuideConfig characteristic = PageGuideConfig(
    pageKey: 'characteristic',
    title: 'How to Use Special Facts Explorer',
    subtitle: 'Quickly revise First, Largest, Smallest & Founder facts.',
    steps: [
      PageGuideStep(
        title: '1. Select a Category Pill',
        detail: 'Filter questions by tags like ആദ്യം (First), വലുത് (Largest), or ഏറ്റവും.',
        icon: Icons.label_important_rounded,
      ),
      PageGuideStep(
        title: '2. Tap Card to Check Answer',
        detail: 'Test yourself first, then tap the card to reveal the verified answer and note.',
        icon: Icons.touch_app_rounded,
      ),
    ],
  );

  static const PageGuideConfig examCreate = PageGuideConfig(
    pageKey: 'exam_create',
    title: 'How to Create a Custom Mock Exam',
    subtitle: 'Build a timed quiz on the exact topics you want to practice.',
    exampleBadge: 'Example: Add "കേരളം" + "നദികൾ" → Choose 20 Qs → Generate',
    steps: [
      PageGuideStep(
        title: '1. Add One or More Keywords',
        detail: 'Search and add topics (like "കേരളം", "നദികൾ") to include their scoped questions.',
        icon: Icons.add_circle_outline_rounded,
      ),
      PageGuideStep(
        title: '2. Select Question Count & Start',
        detail: 'Pick 10–50 questions and tap Generate Exam to launch an instant timed test.',
        icon: Icons.rocket_launch_rounded,
      ),
    ],
  );

  static const PageGuideConfig graphView = PageGuideConfig(
    pageKey: 'graph_view',
    title: 'How to Use Mind Map (Graph View)',
    subtitle: 'Visualize how a keyword connects to related topics & facts.',
    steps: [
      PageGuideStep(
        title: '1. Search a Central Topic',
        detail: 'Enter a keyword (e.g. "കേരളം" or "ഗാന്ധിജി") to draw its connected node network.',
        icon: Icons.hub_rounded,
      ),
      PageGuideStep(
        title: '2. Tap Any Connected Node',
        detail: 'Pan/zoom the map and tap any node to inspect its characteristics & questions.',
        icon: Icons.touch_app_rounded,
      ),
    ],
  );

  static const PageGuideConfig syllabusStudy = PageGuideConfig(
    pageKey: 'syllabus_study',
    title: 'How to Use Syllabus Book',
    subtitle: 'Study structured course chapters with flashcards, mini tests & offline packs.',
    steps: [
      PageGuideStep(
        title: '1. Open Any Unit or Lesson',
        detail: 'Read structured notes, tap Cards for active-recall flashcards, or tap Quiz to practice.',
        icon: Icons.menu_book_rounded,
      ),
      PageGuideStep(
        title: '2. Build Mini Tests & Save Offline',
        detail: 'Tap "📝 Mini Test" to test 1–5 topics together, or tap the Download icon to save the whole book offline.',
        icon: Icons.download_for_offline_rounded,
      ),
    ],
  );

  static const PageGuideConfig weakRevision = PageGuideConfig(
    pageKey: 'weak_revision',
    title: 'How to Use Weak-Spot Revision',
    subtitle: 'Automatically collects questions you answered wrongly in past exams & polls.',
    steps: [
      PageGuideStep(
        title: '1. Review Top Weak Topics',
        detail: 'See which chapters/exams caused the most mistakes.',
        icon: Icons.psychology_rounded,
      ),
      PageGuideStep(
        title: '2. Tap Practice Now',
        detail: 'Retake your missed questions in a focused quiz until you master every one.',
        icon: Icons.play_circle_fill_rounded,
      ),
    ],
  );

  static const PageGuideConfig statementPractice = PageGuideConfig(
    pageKey: 'statement_practice',
    title: 'How to Use Statement & Chronology Quiz',
    subtitle: 'Practice latest PSC pattern statement-pair & year-matching MCQs.',
    exampleBadge: 'Example: Enter "LDC" → Tap Generate → Start Quiz',
    steps: [
      PageGuideStep(
        title: '1. Enter Your Course Root (e.g. LDC)',
        detail: 'Type your exam/course root and tap Generate to build statement & year MCQs.',
        icon: Icons.rule_folder_rounded,
      ),
      PageGuideStep(
        title: '2. Start Timed Practice',
        detail: 'Tap Start Statement Quiz to test tricky two-statement & chronology options.',
        icon: Icons.rocket_launch_rounded,
      ),
    ],
  );

  static const PageGuideConfig streakLeaderboard = PageGuideConfig(
    pageKey: 'streak_leaderboard',
    title: 'How Streaks & Leaderboard Work',
    subtitle: 'Stay consistent daily and earn XP as you learn.',
    steps: [
      PageGuideStep(
        title: '1. Study Daily to Keep Streak Alive',
        detail: 'Mark lessons completed, review flashcards, or finish quizzes each day for XP.',
        icon: Icons.local_fire_department_rounded,
      ),
      PageGuideStep(
        title: '2. Climb Your Course Rank',
        detail: 'Compare your XP and streak against top aspirants preparing for the same course.',
        icon: Icons.emoji_events_rounded,
      ),
    ],
  );

  static const PageGuideConfig offlineDownloads = PageGuideConfig(
    pageKey: 'offline_downloads',
    title: 'How Offline Packs Work',
    subtitle: 'Access downloaded syllabus books & lessons anytime without internet.',
    steps: [
      PageGuideStep(
        title: '1. Save From Syllabus Study',
        detail: 'Open any Syllabus Book (like LDC) and tap the Download icon in the top bar.',
        icon: Icons.download_for_offline_rounded,
      ),
      PageGuideStep(
        title: '2. Study Offline Anytime',
        detail: 'Tap any saved pack here to read notes & practice MCQs with zero network usage.',
        icon: Icons.offline_pin_rounded,
      ),
    ],
  );

  static const PageGuideConfig todayInHistory = PageGuideConfig(
    pageKey: 'today_in_history',
    title: 'How Today in History Works',
    subtitle: 'Revise historical events for the configured day in chronological timeline order.',
    steps: [
      PageGuideStep(
        title: '1. Tap Any Event on the Timeline',
        detail: 'Events are arranged chronologically from BC to modern years. Tap any event to expand full notes & key points.',
        icon: Icons.timeline_rounded,
      ),
      PageGuideStep(
        title: '2. Attend Instant Mock Test',
        detail: 'Tap "Attend Mock Test" at the top to test yourself on today\'s historical events.',
        icon: Icons.bolt_rounded,
      ),
    ],
  );
}

/// Inline dismissible "How to Use" card: expands automatically on a user's first visit
/// to [guide.pageKey], collapses once dismissed, and can be re-opened via [PageGuideHelper.openModal].
class PageGuideBanner extends StatefulWidget {
  final PageGuideConfig guide;
  final EdgeInsetsGeometry margin;
  final bool darkTheme;

  const PageGuideBanner({
    super.key,
    required this.guide,
    this.margin = const EdgeInsets.fromLTRB(16, 4, 16, 8),
    this.darkTheme = false,
  });

  @override
  State<PageGuideBanner> createState() => _PageGuideBannerState();
}

class _PageGuideBannerState extends State<PageGuideBanner> {
  bool _loaded = false;
  bool _expanded = false;

  String get _prefKey => 'page_guide_seen_${widget.guide.pageKey}';

  @override
  void initState() {
    super.initState();
    _checkFirstVisit();
  }

  Future<void> _checkFirstVisit() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getBool(_prefKey) ?? false;
      if (mounted) {
        setState(() {
          _expanded = !seen;
          _loaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _dismiss() async {
    setState(() => _expanded = false);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, true);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();

    if (!_expanded) {
      return Padding(
        padding: widget.margin,
        child: Align(
          alignment: Alignment.centerRight,
          child: InkWell(
            onTap: () => PageGuideHelper.openModal(context, widget.guide),
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: widget.darkTheme
                    ? Colors.white.withValues(alpha: 0.08)
                    : AppTheme.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: widget.darkTheme
                      ? Colors.white24
                      : AppTheme.primary.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.help_outline_rounded,
                    size: 14,
                    color: widget.darkTheme ? Colors.white70 : AppTheme.primary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'How to use',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: widget.darkTheme ? Colors.white70 : AppTheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final Color bg = widget.darkTheme ? const Color(0xFF1F2235) : const Color(0xFFF0FDF4);
    final Color border = widget.darkTheme
        ? const Color(0xFF7F56D9).withValues(alpha: 0.5)
        : AppTheme.primary.withValues(alpha: 0.35);
    final Color titleColor = widget.darkTheme ? Colors.white : AppTheme.textDark;
    final Color subColor = widget.darkTheme ? Colors.white70 : AppTheme.textMid;
    final Color accent = widget.darkTheme ? const Color(0xFF9E77ED) : AppTheme.primary;

    return Container(
      margin: widget.margin,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.lightbulb_rounded, size: 17, color: accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.guide.title,
                      style: TextStyle(
                        color: titleColor,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      widget.guide.subtitle,
                      style: TextStyle(color: subColor, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: _dismiss,
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Got It ✓',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ),
            ],
          ),
          if (widget.guide.exampleBadge != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: widget.darkTheme
                    ? Colors.white.withValues(alpha: 0.07)
                    : const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                widget.guide.exampleBadge!,
                style: TextStyle(
                  color: widget.darkTheme ? Colors.amber.shade200 : const Color(0xFF92400E),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          for (final step in widget.guide.steps)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(step.icon, size: 15, color: accent),
                  const SizedBox(width: 7),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: TextStyle(fontSize: 12, color: subColor, height: 1.35),
                        children: [
                          TextSpan(
                            text: '${step.title}: ',
                            style: TextStyle(fontWeight: FontWeight.w800, color: titleColor),
                          ),
                          TextSpan(text: step.detail),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Reusable Help (`?`) button and bottom-sheet modal for any page.
class PageGuideHelper {
  PageGuideHelper._();

  static Widget helpButton(
    BuildContext context,
    PageGuideConfig guide, {
    Color color = AppTheme.primary,
  }) {
    return IconButton(
      tooltip: 'How to use this page',
      icon: Icon(Icons.help_outline_rounded, color: color, size: 22),
      onPressed: () => openModal(context, guide),
    );
  }

  static void openModal(BuildContext context, PageGuideConfig guide) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.lightbulb_rounded, color: AppTheme.primary, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          guide.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textDark,
                          ),
                        ),
                        Text(
                          guide.subtitle,
                          style: const TextStyle(fontSize: 12.5, color: AppTheme.textMid),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (guide.exampleBadge != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    guide.exampleBadge!,
                    style: const TextStyle(
                      color: Color(0xFF92400E),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              for (final step in guide.steps)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(step.icon, size: 17, color: AppTheme.primary),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              step.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                                color: AppTheme.textDark,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              step.detail,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.textMid,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              if (SpotlightTourRegistry.canReplay(guide.pageKey)) ...[
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.primary,
                      side: const BorderSide(color: AppTheme.primary),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      Future.delayed(const Duration(milliseconds: 220), () {
                        SpotlightTourRegistry.replay(guide.pageKey);
                      });
                    },
                    icon: const Icon(Icons.touch_app_rounded, size: 18),
                    label: const Text(
                      'Show Animated Click Tour',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () async {
                    try {
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool('page_guide_seen_${guide.pageKey}', true);
                    } catch (_) {}
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Got It, Let\'s Start!'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
