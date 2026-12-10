import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'app_theme.dart';
import 'page_guide_helper.dart';
import 'read_mode_page.dart';
import 'spotlight_tour.dart';
import 'study_mode_page.dart';
import 'syllabus_offline_store.dart';

class TodayInHistoryPage extends StatefulWidget {
  const TodayInHistoryPage({super.key});

  @override
  State<TodayInHistoryPage> createState() => _TodayInHistoryPageState();
}

class _TodayInHistoryPageState extends State<TodayInHistoryPage> {
  bool _loading = true;
  bool _loadingMock = false;
  String _error = '';
  String _activeTitle = 'Today in History';
  String _activeKeyword = '';
  List<String> _passedKeywords = [];
  int? _activeKid;
  int _mockCount = 0;
  List<Map<String, dynamic>> _events = [];
  int? _expandedIndex;
  bool _offlineEnabled = false;
  int _nodeId = 0;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    bool explicitOffline = false;
    if (args is Map) {
      explicitOffline = args['offlineDownload'] == true;
      _nodeId = int.tryParse((args['nodeId'] ?? args['id'] ?? 0).toString()) ?? 0;
      final t = (args['title'] ?? '').toString().trim();
      final k = (args['keyword'] ?? '').toString().trim();
      if (t.isNotEmpty) _activeTitle = t;
      if (args['keywords'] is List) {
        _passedKeywords = (args['keywords'] as List)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      _activeKeyword = k.isNotEmpty
          ? k
          : (_passedKeywords.isNotEmpty ? _passedKeywords.last : t);
      _activeKid = int.tryParse((args['kid'] ?? '').toString());
    }
    _offlineEnabled = SectionOfflineStore.isNodeOfflineEnabled(
      explicitFlag: explicitOffline,
      navHints: const ['todayinhistory', 'today_in_history'],
      title: _activeTitle,
      keywords: _passedKeywords.isNotEmpty
          ? _passedKeywords
          : (_activeKeyword.isNotEmpty ? [_activeKeyword] : const <String>[]),
    );
    _fetchData();
  }

  Future<void> _fetchData({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final qp = <String, String>{};
      if (_activeKid != null && _activeKid! > 0) {
        qp['kid'] = _activeKid.toString();
      }
      if (_activeKeyword.isNotEmpty) {
        qp['keyword'] = _activeKeyword;
      }
      if (_passedKeywords.isNotEmpty) {
        qp['keywords'] = _passedKeywords.join(',');
      }
      if (_activeTitle.isNotEmpty) {
        qp['title'] = _activeTitle;
      }
      if (forceRefresh) {
        qp['refresh'] = '1';
      }
      final uri = Uri.parse(AppConfig.todayInHistory).replace(
        queryParameters: qp.isEmpty ? null : qp,
      );
      final res = await AppHttpClient.get(
        uri,
        ttl: const Duration(minutes: 10),
        timeout: const Duration(seconds: 15),
        forceRefresh: forceRefresh,
      );
      if (res.statusCode == 200) {
        final decoded = await AppHttpClient.decodeJsonAsync(res.bodyBytes);
        if (decoded is Map<String, dynamic>) {
          final rawEvents = decoded['events'] is List ? decoded['events'] as List : [];
          setState(() {
            final srvTitle = (decoded['title'] ?? '').toString().trim();
            final srvKw = (decoded['keyword'] ?? '').toString().trim();
            if (srvKw.isNotEmpty) _activeKeyword = srvKw;
            if (srvTitle.isNotEmpty) {
              _activeTitle = srvTitle;
            } else if (srvKw.isNotEmpty) {
              _activeTitle = srvKw;
            }
            _mockCount = int.tryParse((decoded['mock_questions_count'] ?? 0).toString()) ?? 0;
            _events = rawEvents
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            _loading = false;
          });
          return;
        }
      }
      final offlinePack = await SectionOfflineStore.findTodayInHistory(
        keyword: _activeKeyword,
        title: _activeTitle,
      );
      if (offlinePack != null && offlinePack['data'] is Map) {
        final decoded = Map<String, dynamic>.from(offlinePack['data'] as Map);
        final rawEvents = decoded['events'] is List ? decoded['events'] as List : [];
        setState(() {
          _mockCount = int.tryParse((decoded['mock_questions_count'] ?? 0).toString()) ?? 0;
          _events = rawEvents.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          _loading = false;
        });
        return;
      }
      setState(() {
        _error = 'Could not load Today in History (${res.statusCode}).';
        _loading = false;
      });
    } catch (e) {
      final offlinePack = await SectionOfflineStore.findTodayInHistory(
        keyword: _activeKeyword,
        title: _activeTitle,
      );
      if (offlinePack != null && offlinePack['data'] is Map) {
        final decoded = Map<String, dynamic>.from(offlinePack['data'] as Map);
        final rawEvents = decoded['events'] is List ? decoded['events'] as List : [];
        setState(() {
          _mockCount = int.tryParse((decoded['mock_questions_count'] ?? 0).toString()) ?? 0;
          _events = rawEvents.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          _loading = false;
        });
        return;
      }
      setState(() {
        _error = 'Network error loading Today in History.';
        _loading = false;
      });
    }
  }

  Future<void> _startMockTest() async {
    if (_loadingMock) return;
    setState(() => _loadingMock = true);
    try {
      final qp = <String, String>{'limit': '20'};
      if (_activeKid != null && _activeKid! > 0) {
        qp['kid'] = _activeKid.toString();
      }
      if (_activeKeyword.isNotEmpty) {
        qp['keyword'] = _activeKeyword;
      }
      if (_passedKeywords.isNotEmpty) {
        qp['keywords'] = _passedKeywords.join(',');
      }
      if (_activeTitle.isNotEmpty) {
        qp['title'] = _activeTitle;
      }
      final uri = Uri.parse(AppConfig.todayInHistoryMockTest).replace(queryParameters: qp);
      final res = await AppHttpClient.get(
        uri,
        timeout: const Duration(seconds: 18),
        forceRefresh: true,
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic> && decoded['questions'] is List) {
          final qs = List<Map<String, dynamic>>.from(
            (decoded['questions'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)),
          );
          if (qs.isNotEmpty) {
            StudyStreakHelper.recordActivity(
              'today_history_mock',
              points: 15,
              course: _activeKeyword,
            );
            setState(() => _loadingMock = false);
            Get.toNamed('/studyExam', arguments: qs);
            return;
          }
        }
      }
      Get.snackbar('Mock Test', 'No mock questions available for this day yet.');
    } catch (_) {
      Get.snackbar('Error', 'Unable to start mock test right now.');
    } finally {
      if (mounted) setState(() => _loadingMock = false);
    }
  }

  void _openEventStudyMode(Map<String, dynamic> ev) {
    final kw = (ev['keyword'] ?? '').toString().trim();
    if (kw.isEmpty) return;
    StudyModeHelper.open(
      keyword: kw,
      description: (ev['description'] ?? '').toString(),
      summary: (ev['summary'] ?? '').toString(),
      point: (ev['point'] ?? '').toString(),
    );
  }

  void _openEventReadMode(Map<String, dynamic> ev) {
    final kw = (ev['keyword'] ?? '').toString().trim();
    if (kw.isEmpty) return;
    ReadModeHelper.open(
      keyword: kw,
      title: kw,
      description: (ev['description'] ?? '').toString(),
      summary: (ev['summary'] ?? '').toString(),
      point: (ev['point'] ?? '').toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SpotlightTourHost(
      tourKey: 'today_in_history',
      keyNames: const ['mockBtn', 'firstNode', 'helpBtn'],
      stepsBuilder: (_) => const [
        SpotlightStep(
          keyName: 'firstNode',
          title: '1. Tap Any Historical Event',
          description:
              'Events are shown in chronological timeline order. Tap an event to read key points or open Study Mode.',
          tapHint: 'Tap Event!',
          borderRadius: 16,
        ),
        SpotlightStep(
          keyName: 'mockBtn',
          title: '2. Attend Mock Test',
          description:
              'Tap Attend Mock Test to practice questions based on all historical events of this day.',
          tapHint: 'Start Mock!',
          borderRadius: 14,
        ),
        SpotlightStep(
          keyName: 'helpBtn',
          title: '3. Help & Replay',
          description: 'Tap ? anytime to view instructions or replay this tour.',
          tapHint: 'Help',
          borderRadius: 20,
        ),
      ],
      builder: (context, tourKeys, _) => Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Column(
            children: [
              AppTheme.buildPremiumAppBar(
                title: _activeKeyword.isNotEmpty
                    ? 'Today in History • $_activeKeyword'
                    : _activeTitle,
                onBack: () => Get.back(),
                actions: [
                  if (_offlineEnabled)
                    OfflineDownloadButton(
                      packType: 'today_in_history',
                      title: _activeKeyword.isNotEmpty ? _activeKeyword : _activeTitle,
                      keywords: _passedKeywords.isNotEmpty
                          ? _passedKeywords
                          : (_activeKeyword.isNotEmpty ? [_activeKeyword] : const <String>[]),
                      nodeId: _nodeId,
                      route: '/todayinhistory',
                    ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: AppTheme.primary),
                    tooltip: 'Refresh',
                    onPressed: () => _fetchData(forceRefresh: true),
                  ),
                  KeyedSubtree(
                    key: tourKeys['helpBtn'],
                    child: PageGuideHelper.helpButton(
                      context,
                      PageGuides.todayInHistory,
                    ),
                  ),
                ],
              ),
              const PageGuideBanner(guide: PageGuides.todayInHistory),
              Expanded(
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator(color: AppTheme.primary),
                      )
                    : _error.isNotEmpty
                        ? _buildErrorState()
                        : _events.isEmpty
                            ? _buildEmptyState()
                            : RefreshIndicator(
                                    color: AppTheme.primary,
                                    onRefresh: () => _fetchData(forceRefresh: true),
                                    child: ListView(
                                      physics: const AlwaysScrollableScrollPhysics(
                                        parent: BouncingScrollPhysics(),
                                      ),
                                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
                                      children: [
                                        _buildHeaderBanner(tourKeys['mockBtn']),
                                        const SizedBox(height: 18),
                                        Text(
                                          'Major Historical Events${_activeKeyword.isNotEmpty ? ' on $_activeKeyword' : ''}',
                                          style: const TextStyle(
                                            color: AppTheme.textDark,
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        ...List.generate(_events.length, (i) {
                                          final ev = _events[i];
                                          final isLast = i == _events.length - 1;
                                          return _buildTimelineRow(
                                            index: i,
                                            event: ev,
                                            isLast: isLast,
                                            key: i == 0 ? tourKeys['firstNode'] : null,
                                          );
                                        }),
                                      ],
                                    ),
                                  ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderBanner(GlobalKey? mockBtnKey) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F3D24), Color(0xFF1B8A4E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withValues(alpha: 0.22),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.calendar_today_rounded, size: 13, color: Colors.white),
                    const SizedBox(width: 6),
                    Text(
                      _activeTitle,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFD700).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${_events.length} Events',
                  style: const TextStyle(
                    color: Color(0xFFFFF3B0),
                    fontWeight: FontWeight.w800,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'ചരിത്രത്തിലെ ഇന്ന് • Daily History Revision',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Read chronological milestones below and attend an instant mock test.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            key: mockBtnKey,
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: _loadingMock ? null : _startMockTest,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFD700),
                foregroundColor: const Color(0xFF0D3320),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
              icon: _loadingMock
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF0D3320),
                      ),
                    )
                  : const Icon(Icons.bolt_rounded, size: 20),
              label: Text(
                _loadingMock
                    ? 'Preparing Mock Test...'
                    : 'Attend Mock Test${_mockCount > 0 ? ' ($_mockCount+ Qs)' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimelineRow({
    required int index,
    required Map<String, dynamic> event,
    required bool isLast,
    Key? key,
  }) {
    final String title = (event['keyword'] ?? '').toString().trim();
    final String year = (event['year'] ?? '').toString().trim();
    final String desc = (event['description'] ?? '').toString().trim();
    final String point = (event['point'] ?? '').toString().trim();
    final bool isExpanded = _expandedIndex == index;
    final List<String> pointLines = point
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    return IntrinsicHeight(
      key: key,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left vertical rail matching hollow-circle + dashed line aesthetic
          SizedBox(
            width: 28,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isExpanded ? AppTheme.primary : Colors.white,
                    border: Border.all(
                      color: isExpanded
                          ? AppTheme.primary
                          : const Color(0xFF64748B),
                      width: 2,
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: CustomPaint(
                      painter: _DottedLinePainter(
                        color: const Color(0xFFCBD5E1),
                      ),
                      child: const SizedBox(width: 2),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Right event content
          Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  _expandedIndex = isExpanded ? null : index;
                });
              },
              child: Container(
                margin: EdgeInsets.only(bottom: isLast ? 4 : 18),
                padding: isExpanded
                    ? const EdgeInsets.all(14)
                    : const EdgeInsets.fromLTRB(4, 0, 4, 4),
                decoration: isExpanded
                    ? BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppTheme.primary.withValues(alpha: 0.3),
                        ),
                      )
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              color: AppTheme.textDark,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              height: 1.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          isExpanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: Colors.grey.shade500,
                        ),
                      ],
                    ),
                    if (year.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        year,
                        style: const TextStyle(
                          color: AppTheme.primary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                    if (desc.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        desc,
                        maxLines: isExpanded ? null : 3,
                        overflow:
                            isExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF475569),
                          fontSize: 13.5,
                          height: 1.48,
                        ),
                      ),
                    ],
                    if (isExpanded && pointLines.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppTheme.primary.withValues(alpha: 0.18),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Key Points',
                              style: TextStyle(
                                color: AppTheme.primary,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 5),
                            for (final pl in pointLines)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  '• $pl',
                                  style: const TextStyle(
                                    color: AppTheme.textDark,
                                    fontSize: 12.5,
                                    height: 1.38,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (isExpanded) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _openEventStudyMode(event),
                            icon: const Icon(Icons.auto_stories_rounded, size: 15),
                            label: const Text('Study Mode'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.primary,
                              side: BorderSide(
                                color: AppTheme.primary.withValues(alpha: 0.4),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () => _openEventReadMode(event),
                            icon: const Icon(Icons.chrome_reader_mode_rounded, size: 15),
                            label: const Text('Swipe Read'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.textDark,
                              side: BorderSide(color: Colors.grey.shade300),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.history_edu_rounded, size: 60, color: Colors.grey.shade400),
            const SizedBox(height: 14),
            const Text(
              'No Events Found Yet',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppTheme.textDark,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Make sure the node keyword (e.g. ഡിസംബർ 7) has child events & notes in the database.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.wifi_off_rounded, size: 52, color: Colors.redAccent),
            const SizedBox(height: 12),
            Text(_error, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () => _fetchData(forceRefresh: true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DottedLinePainter extends CustomPainter {
  final Color color;

  _DottedLinePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    const double dashHeight = 4;
    const double dashSpace = 4;
    double y = 4;
    final double x = size.width / 2;
    while (y < size.height - 4) {
      canvas.drawLine(Offset(x, y), Offset(x, y + dashHeight), paint);
      y += dashHeight + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DottedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}
