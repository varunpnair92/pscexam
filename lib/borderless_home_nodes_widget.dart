import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'home_controller.dart';
import 'ui_utils.dart';

/// Borderless horizontally scrollable round-icon strip placed directly below
/// Flash News. Has no outer block/card/border, displays ONLY the node name,
/// and gives each item a distinct textured circular badge with a cool icon
/// and subtle animated sheen/glow so users immediately notice it.
class BorderlessHomeNodesSection extends StatefulWidget {
  const BorderlessHomeNodesSection({super.key});

  @override
  State<BorderlessHomeNodesSection> createState() =>
      _BorderlessHomeNodesSectionState();
}

class _BorderlessHomeNodesSectionState extends State<BorderlessHomeNodesSection>
    with SingleTickerProviderStateMixin {
  final HomeController ctrl = Get.find<HomeController>();
  late final AnimationController _effectCtrl;

  static const List<List<Color>> _palettes = [
    [Color(0xFF4F46E5), Color(0xFF9333EA)], // Indigo -> Violet
    [Color(0xFF0D9488), Color(0xFF0284C7)], // Teal -> Ocean Blue
    [Color(0xFFE11D48), Color(0xFFF97316)], // Rose -> Coral Orange
    [Color(0xFF2563EB), Color(0xFF06B6D4)], // Royal Blue -> Cyan
    [Color(0xFF7C3AED), Color(0xFFEC4899)], // Purple -> Magenta
  ];

  @override
  void initState() {
    super.initState();
    _effectCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat();
  }

  @override
  void dispose() {
    _effectCtrl.dispose();
    super.dispose();
  }

  IconData _pickCoolIcon(Map<String, dynamic> node) {
    final String nav = (node['navigation'] ?? '').toString().toLowerCase();
    final String name = (node['name'] ?? '').toString().toLowerCase();
    if (nav.contains('knowledgeflashcard') ||
        nav.contains('flashcard') ||
        name.contains('flashcard')) {
      return Icons.bolt_rounded;
    }
    if (nav.contains('knowledgecapsule') || name.contains('capsule')) {
      return Icons.auto_awesome_rounded;
    }
    if (nav.contains('exambattle') || name.contains('battle')) {
      return Icons.military_tech_rounded;
    }
    if (nav.contains('examcreate')) {
      return Icons.quiz_rounded;
    }
    if (nav.contains('timeline')) {
      return Icons.timeline_rounded;
    }
    if (nav.contains('todayinhistory') || nav.contains('today_in_history')) {
      return Icons.today_rounded;
    }
    if (nav.contains('quickcheck')) {
      return Icons.poll_rounded;
    }
    if (nav.contains('summary') || nav.contains('studymode')) {
      return Icons.auto_stories_rounded;
    }
    final IconData mapped = UIUtils.getIconForName(name);
    return mapped == Icons.folder_rounded ? Icons.flash_on_rounded : mapped;
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final nodes = ctrl.borderlessNodes;
      if (nodes.isEmpty) return const SizedBox.shrink();

      return Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 2),
        child: SizedBox(
          height: 92,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            itemCount: nodes.length,
            itemBuilder: (context, index) {
              return _buildRoundBorderlessItem(nodes[index], index);
            },
          ),
        ),
      );
    });
  }

  Widget _buildRoundBorderlessItem(Map<String, dynamic> node, int index) {
    final String name = (node['name'] ?? '').toString().trim();
    if (name.isEmpty) return const SizedBox.shrink();
    final List<Color> colors = _palettes[index % _palettes.length];
    final IconData icon = _pickCoolIcon(node);

    return GestureDetector(
      onTap: () => ctrl.navigateAttemptCategory(node),
      child: SizedBox(
        width: 78,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedBuilder(
              animation: _effectCtrl,
              builder: (context, child) {
                final double t = _effectCtrl.value;
                final double pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi);
                return Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: colors.first.withValues(alpha: 0.25 + 0.16 * pulse),
                        blurRadius: 10 + 6 * pulse,
                        spreadRadius: 1.0 * pulse,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: CustomPaint(
                      painter: _RoundTexturePainter(
                        colors: colors,
                        patternIndex: index,
                        sheenProgress: t,
                      ),
                      child: Center(
                        child: Icon(
                          icon,
                          size: 26,
                          color: Colors.white,
                          shadows: const [
                            Shadow(
                              color: Colors.black26,
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: 72,
              child: Text(
                name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                  color: Color(0xFF0D3320),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundTexturePainter extends CustomPainter {
  final List<Color> colors;
  final int patternIndex;
  final double sheenProgress;

  _RoundTexturePainter({
    required this.colors,
    required this.patternIndex,
    required this.sheenProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    final Paint bgPaint = Paint()
      ..shader = LinearGradient(
        colors: colors,
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    // Distinct geometric texture inside circle
    final Paint texPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final int variant = patternIndex % 4;
    if (variant == 0) {
      // Diagonal micro-stripes
      for (double x = -size.height; x < size.width + size.height; x += 9) {
        canvas.drawLine(
          Offset(x, size.height),
          Offset(x + size.height, 0),
          texPaint,
        );
      }
    } else if (variant == 1) {
      // Polka dot mesh
      final Paint dotPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.16)
        ..style = PaintingStyle.fill;
      for (double x = 6; x < size.width; x += 11) {
        for (double y = 6; y < size.height; y += 11) {
          canvas.drawCircle(Offset(x, y), 1.4, dotPaint);
        }
      }
    } else if (variant == 2) {
      // Concentric ripple arcs
      final Offset center = Offset(size.width * 0.8, size.height * 0.2);
      for (double r = 12; r <= 72; r += 12) {
        canvas.drawCircle(center, r, texPaint);
      }
    } else {
      // Cross-hatch diamond mesh
      for (double x = -size.height; x < size.width + size.height; x += 12) {
        canvas.drawLine(
          Offset(x, 0),
          Offset(x + size.height, size.height),
          texPaint,
        );
        canvas.drawLine(
          Offset(x, size.height),
          Offset(x + size.height, 0),
          texPaint,
        );
      }
    }

    // Smooth diagonal light-sheen sweep
    final double startX = -size.width * 0.5 + (size.width * 2.0) * sheenProgress;
    final Rect sheenRect = Rect.fromLTWH(startX, 0, size.width * 0.42, size.height);
    final Paint sheenPaint = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.28),
          Colors.white.withValues(alpha: 0.0),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(sheenRect);
    canvas.drawRect(sheenRect, sheenPaint);
  }

  @override
  bool shouldRepaint(covariant _RoundTexturePainter oldDelegate) {
    return oldDelegate.sheenProgress != sheenProgress ||
        oldDelegate.patternIndex != patternIndex;
  }
}
