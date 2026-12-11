import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'home_controller.dart';

/// Borderless home node strip placed directly below Flash News.
/// Renders each node with no border, ONLY its node name, a distinct textured
/// multi-stop color palette, and a continuous subtle shimmer/glow effect so
/// users spot it right away.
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
    [Color(0xFF4338CA), Color(0xFF7C3AED)], // Indigo -> Violet
    [Color(0xFF0F766E), Color(0xFF0EA5E9)], // Teal -> Sky Blue
    [Color(0xFFBE185D), Color(0xFFF97316)], // Berry -> Coral Orange
    [Color(0xFF1D4ED8), Color(0xFF06B6D4)], // Royal Blue -> Cyan
    [Color(0xFF6D28D9), Color(0xFFEC4899)], // Deep Purple -> Pink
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

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final nodes = ctrl.borderlessNodes;
      if (nodes.isEmpty) return const SizedBox.shrink();

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: nodes.length == 1
            ? _buildBorderlessPill(nodes.first, 0, fullWidth: true)
            : Wrap(
                spacing: 8,
                runSpacing: 8,
                children: List.generate(nodes.length, (idx) {
                  return _buildBorderlessPill(nodes[idx], idx, fullWidth: false);
                }),
              ),
      );
    });
  }

  Widget _buildBorderlessPill(
    Map<String, dynamic> node,
    int index, {
    required bool fullWidth,
  }) {
    final String name = (node['name'] ?? '').toString().trim();
    if (name.isEmpty) return const SizedBox.shrink();
    final List<Color> colors = _palettes[index % _palettes.length];

    return GestureDetector(
      onTap: () => ctrl.navigateAttemptCategory(node),
      child: AnimatedBuilder(
        animation: _effectCtrl,
        builder: (context, child) {
          final double t = _effectCtrl.value;
          final double pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi);
          return Container(
            width: fullWidth ? double.infinity : null,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: colors.first.withValues(alpha: 0.22 + 0.14 * pulse),
                  blurRadius: 10 + 6 * pulse,
                  spreadRadius: 0.5 * pulse,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: CustomPaint(
                painter: _BorderlessTexturePainter(
                  colors: colors,
                  patternIndex: index,
                  sheenProgress: t,
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: fullWidth ? 18 : 16,
                    vertical: 11,
                  ),
                  child: Text(
                    name,
                    textAlign: fullWidth ? TextAlign.center : TextAlign.left,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BorderlessTexturePainter extends CustomPainter {
  final List<Color> colors;
  final int patternIndex;
  final double sheenProgress;

  _BorderlessTexturePainter({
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

    // Subtle geometric texture distinct per index
    final Paint texPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.11)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final int variant = patternIndex % 3;
    if (variant == 0) {
      // Diagonal micro-stripes texture
      for (double x = -size.height; x < size.width + size.height; x += 12) {
        canvas.drawLine(
          Offset(x, size.height),
          Offset(x + size.height, 0),
          texPaint,
        );
      }
    } else if (variant == 1) {
      // Polka-dot mesh texture
      final Paint dotPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.13)
        ..style = PaintingStyle.fill;
      for (double x = 8; x < size.width; x += 14) {
        for (double y = 6; y < size.height; y += 12) {
          canvas.drawCircle(Offset(x, y), 1.5, dotPaint);
        }
      }
    } else {
      // Cross-hatch / diamond texture
      for (double x = -size.height; x < size.width + size.height; x += 16) {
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

    // Smooth animated shimmer sheen to easily catch user attention
    final double startX = -size.width * 0.4 + (size.width * 1.8) * sheenProgress;
    final Rect sheenRect = Rect.fromLTWH(startX, 0, size.width * 0.35, size.height);
    final Paint sheenPaint = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.24),
          Colors.white.withValues(alpha: 0.0),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(sheenRect);
    canvas.drawRect(sheenRect, sheenPaint);
  }

  @override
  bool shouldRepaint(covariant _BorderlessTexturePainter oldDelegate) {
    return oldDelegate.sheenProgress != sheenProgress ||
        oldDelegate.patternIndex != patternIndex;
  }
}
