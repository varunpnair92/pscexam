import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_theme.dart';

/// A single highlighted target step inside a [SpotlightTour].
class SpotlightStep {
  final String keyName;
  final String title;
  final String description;
  final String? exampleText;
  final String tapHint;
  final double borderRadius;
  final String? primaryActionLabel;
  final VoidCallback? onTargetTap;

  const SpotlightStep({
    required this.keyName,
    required this.title,
    required this.description,
    this.exampleText,
    this.tapHint = 'Click here!',
    this.borderRadius = 16,
    this.primaryActionLabel,
    this.onTargetTap,
  });
}

/// Global registry so any page's `?` Help modal can replay its live animated
/// spotlight tour if a [SpotlightTourHost] is mounted for that `tourKey`.
class SpotlightTourRegistry {
  SpotlightTourRegistry._();

  static final Map<String, VoidCallback> _replayers = {};

  static void register(String tourKey, VoidCallback replay) {
    _replayers[tourKey] = replay;
  }

  static void unregister(String tourKey, VoidCallback replay) {
    if (_replayers[tourKey] == replay) {
      _replayers.remove(tourKey);
    }
  }

  static bool canReplay(String tourKey) => _replayers.containsKey(tourKey);

  static bool replay(String tourKey) {
    final cb = _replayers[tourKey];
    if (cb == null) return false;
    cb();
    return true;
  }
}

/// Wraps a screen with stable [GlobalKey] anchors and automatically shows an
/// animated "Click here!" spotlight tour on first visit (or when replayed).
class SpotlightTourHost extends StatefulWidget {
  final String tourKey;
  final List<String> keyNames;
  final List<SpotlightStep> Function(Map<String, GlobalKey> keys) stepsBuilder;
  final Widget Function(
    BuildContext context,
    Map<String, GlobalKey> keys,
    VoidCallback replayTour,
  ) builder;
  final Duration initialDelay;

  const SpotlightTourHost({
    super.key,
    required this.tourKey,
    required this.keyNames,
    required this.stepsBuilder,
    required this.builder,
    this.initialDelay = const Duration(milliseconds: 700),
  });

  @override
  State<SpotlightTourHost> createState() => _SpotlightTourHostState();
}

class _SpotlightTourHostState extends State<SpotlightTourHost> {
  late final Map<String, GlobalKey> _keys;
  OverlayEntry? _entry;
  Timer? _waitTimer;
  int _waitTicks = 0;

  String get _prefKey => 'spotlight_tour_seen_${widget.tourKey}';

  @override
  void initState() {
    super.initState();
    _keys = {for (final name in widget.keyNames) name: GlobalKey()};
    SpotlightTourRegistry.register(widget.tourKey, replayTour);
    _scheduleFirstVisitCheck();
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    _removeOverlay();
    SpotlightTourRegistry.unregister(widget.tourKey, replayTour);
    super.dispose();
  }

  void _removeOverlay() {
    _entry?.remove();
    _entry = null;
  }

  Future<void> _scheduleFirstVisitCheck() async {
    await Future.delayed(widget.initialDelay);
    if (!mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getBool(_prefKey) ?? false;
      if (seen || !mounted) return;
    } catch (_) {
      return;
    }
    _waitForReadyAndStart(markSeen: true);
  }

  void _waitForReadyAndStart({required bool markSeen}) {
    _waitTimer?.cancel();
    _waitTicks = 0;
    _waitTimer = Timer.periodic(const Duration(milliseconds: 400), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _waitTicks++;
      if (_waitTicks > 40) {
        timer.cancel();
        return;
      }
      final route = ModalRoute.of(context);
      final bool routeActive = route == null || route.isCurrent;
      final bool noBlockingModal =
          (Get.isDialogOpen != true) && (Get.isBottomSheetOpen != true);
      if (!routeActive || !noBlockingModal) return;

      final steps = widget.stepsBuilder(_keys);
      final bool hasAnyAnchor = steps.any(
        (s) => _keys[s.keyName]?.currentContext != null,
      );
      if (!hasAnyAnchor) return;

      timer.cancel();
      _showOverlay(steps, markSeen: markSeen);
    });
  }

  void replayTour() {
    if (!mounted) return;
    _removeOverlay();
    final steps = widget.stepsBuilder(_keys);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _showOverlay(steps, markSeen: true);
      }
    });
  }

  Future<void> _markSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, true);
    } catch (_) {}
  }

  void _showOverlay(List<SpotlightStep> rawSteps, {required bool markSeen}) {
    final validSteps = rawSteps
        .where((s) => _keys.containsKey(s.keyName))
        .toList();
    if (validSteps.isEmpty || !mounted) return;

    _removeOverlay();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _entry = OverlayEntry(
      builder: (_) => _SpotlightOverlayWidget(
        steps: validSteps,
        keys: _keys,
        onFinish: () {
          if (markSeen) _markSeen();
          _removeOverlay();
        },
        onTriggerTargetAction: (VoidCallback action) {
          if (markSeen) _markSeen();
          _removeOverlay();
          Future.microtask(action);
        },
      ),
    );
    overlay.insert(_entry!);
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _keys, replayTour);
  }
}

class _SpotlightOverlayWidget extends StatefulWidget {
  final List<SpotlightStep> steps;
  final Map<String, GlobalKey> keys;
  final VoidCallback onFinish;
  final void Function(VoidCallback action) onTriggerTargetAction;

  const _SpotlightOverlayWidget({
    required this.steps,
    required this.keys,
    required this.onFinish,
    required this.onTriggerTargetAction,
  });

  @override
  State<_SpotlightOverlayWidget> createState() =>
      _SpotlightOverlayWidgetState();
}

class _SpotlightOverlayWidgetState extends State<_SpotlightOverlayWidget>
    with SingleTickerProviderStateMixin {
  int _index = 0;
  Rect? _targetRect;
  late final AnimationController _anim;
  late final Animation<double> _pulse;
  late final Animation<double> _handOffset;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    )..repeat();
    _pulse = CurvedAnimation(parent: _anim, curve: Curves.easeOut);
    _handOffset = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: -10, end: 2)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 2, end: -10)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 55,
      ),
    ]).animate(_anim);

    WidgetsBinding.instance.addPostFrameCallback((_) => _focusStep(_index));
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  Future<void> _focusStep(int newIndex) async {
    if (!mounted) return;
    if (newIndex < 0 || newIndex >= widget.steps.length) {
      widget.onFinish();
      return;
    }

    // Advance past any conditional step whose target is currently unmounted.
    int resolved = newIndex;
    while (resolved < widget.steps.length) {
      final ctx = widget.keys[widget.steps[resolved].keyName]?.currentContext;
      if (ctx != null) break;
      resolved++;
    }
    if (resolved >= widget.steps.length) {
      widget.onFinish();
      return;
    }

    setState(() {
      _index = resolved;
      _targetRect = null;
    });

    final targetCtx =
        widget.keys[widget.steps[resolved].keyName]?.currentContext;
    if (targetCtx != null) {
      try {
        await Scrollable.ensureVisible(
          targetCtx,
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeOutCubic,
          alignment: 0.25,
        );
      } catch (_) {}
    }

    await Future.delayed(const Duration(milliseconds: 80));
    if (!mounted) return;
    _measureCurrentTarget();
  }

  void _measureCurrentTarget() {
    final step = widget.steps[_index];
    final targetCtx = widget.keys[step.keyName]?.currentContext;
    if (targetCtx == null) {
      if (_index + 1 < widget.steps.length) {
        _focusStep(_index + 1);
      } else {
        widget.onFinish();
      }
      return;
    }
    final renderObject = targetCtx.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final topLeft = renderObject.localToGlobal(Offset.zero);
    final rect = topLeft & renderObject.size;
    if (mounted) {
      setState(() {
        _targetRect = rect.inflate(5);
      });
    }
  }

  void _nextStep() {
    if (_index + 1 < widget.steps.length) {
      _focusStep(_index + 1);
    } else {
      widget.onFinish();
    }
  }

  void _prevStep() {
    if (_index > 0) {
      int target = _index - 1;
      while (target > 0 &&
          widget.keys[widget.steps[target].keyName]?.currentContext == null) {
        target--;
      }
      _focusStep(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final step = widget.steps[_index];
    final Rect rect = _targetRect ??
        Rect.fromCenter(
          center: Offset(size.width / 2, size.height * 0.3),
          width: 140,
          height: 56,
        );

    final bool showBelow =
        (size.height - pad.bottom - rect.bottom) >= 245 ||
            rect.top < (pad.top + 210);

    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          // 1. Dark backdrop with animated spotlight cutout & glow ring
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _nextStep,
              child: AnimatedBuilder(
                animation: _pulse,
                builder: (_, _) => CustomPaint(
                  painter: _SpotlightPainter(
                    rect: rect,
                    radius: step.borderRadius,
                    pulseProgress: _pulse.value,
                  ),
                ),
              ),
            ),
          ),

          // 2. Direct tap target on the spotlight cutout
          Positioned.fromRect(
            rect: rect,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (step.onTargetTap != null) {
                  widget.onTriggerTargetAction(step.onTargetTap!);
                } else {
                  _nextStep();
                }
              },
              child: const SizedBox.expand(),
            ),
          ),

          // 3. Animated bouncing pointer hand + "Click here!" pill
          Positioned(
            left: (rect.center.dx - 52).clamp(12.0, size.width - 140),
            top: showBelow
                ? (rect.bottom - 10).clamp(pad.top + 8, size.height - 90)
                : (rect.top - 52).clamp(pad.top + 8, size.height - 90),
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _anim,
                builder: (_, _) => Transform.translate(
                  offset: Offset(0, _handOffset.value),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFD700),
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFFFD700)
                                  .withValues(alpha: 0.65),
                              blurRadius: 12,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: Icon(
                          showBelow
                              ? Icons.touch_app_rounded
                              : Icons.ads_click_rounded,
                          color: const Color(0xFF0D3320),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFD700),
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.28),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Text(
                          step.tapHint,
                          style: const TextStyle(
                            color: Color(0xFF0D3320),
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 4. Floating explanation card (auto-placed above or below cutout)
          Positioned(
            left: 16,
            right: 16,
            top: showBelow
                ? (rect.bottom + 42).clamp(pad.top + 16, size.height - 235)
                : null,
            bottom: showBelow
                ? null
                : (size.height - rect.top + 56)
                    .clamp(pad.bottom + 16, size.height - 235),
            child: Material(
              color: Colors.transparent,
              child: Container(
                constraints: BoxConstraints(maxHeight: size.height * 0.42),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppTheme.primary.withValues(alpha: 0.35),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'Step ${_index + 1} of ${widget.steps.length}',
                              style: const TextStyle(
                                color: AppTheme.primary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: widget.onFinish,
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.grey.shade600,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Skip Tour',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        step.title,
                        style: const TextStyle(
                          color: AppTheme.textDark,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        step.description,
                        style: const TextStyle(
                          color: AppTheme.textMid,
                          fontSize: 13,
                          height: 1.38,
                        ),
                      ),
                      if (step.exampleText != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            step.exampleText!,
                            style: const TextStyle(
                              color: Color(0xFF92400E),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          if (_index > 0)
                            OutlinedButton(
                              onPressed: _prevStep,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.primary,
                                side: BorderSide(
                                  color: AppTheme.primary.withValues(alpha: 0.4),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                              ),
                              child: const Text(
                                'Back',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          const Spacer(),
                          if (step.onTargetTap != null &&
                              step.primaryActionLabel != null)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: OutlinedButton.icon(
                                onPressed: () => widget
                                    .onTriggerTargetAction(step.onTargetTap!),
                                icon: const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 15,
                                ),
                                label: Text(step.primaryActionLabel!),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppTheme.primary,
                                  side: const BorderSide(color: AppTheme.primary),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                              ),
                            ),
                          ElevatedButton(
                            onPressed: _nextStep,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primary,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 9,
                              ),
                            ),
                            child: Text(
                              _index + 1 < widget.steps.length
                                  ? 'Next →'
                                  : 'Got It ✓',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  final Rect rect;
  final double radius;
  final double pulseProgress;

  _SpotlightPainter({
    required this.rect,
    required this.radius,
    required this.pulseProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final hole = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    final combined = Path.combine(PathOperation.difference, full, hole);

    canvas.drawPath(
      combined,
      Paint()..color = Colors.black.withValues(alpha: 0.74),
    );

    // Bright static glow border around the cutout
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..color = const Color(0xFFFFD700),
    );

    // Animated expanding pulse halo
    final double expand = 4 + (pulseProgress * 16);
    final double alpha = (1.0 - pulseProgress).clamp(0.0, 1.0) * 0.75;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.inflate(expand),
        Radius.circular(radius + expand * 0.4),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = const Color(0xFF52C97A).withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter oldDelegate) {
    return oldDelegate.rect != rect ||
        oldDelegate.pulseProgress != pulseProgress ||
        oldDelegate.radius != radius;
  }
}
