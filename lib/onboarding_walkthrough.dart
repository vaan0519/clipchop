import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'main.dart' show AppColors;

/// A single step of the onboarding walkthrough.
///
/// If [targetKey] is null (or its widget is not currently on screen), the step
/// is shown as a centered card without a spotlight. Steps whose target is
/// missing and that are marked [skipIfTargetMissing] are skipped automatically,
/// so the tour adapts to whatever UI is currently visible.
class WalkthroughStep {
  const WalkthroughStep({
    required this.title,
    required this.body,
    this.targetKey,
    this.icon,
    this.skipIfTargetMissing = true,
    this.spotlightPadding = 8,
    this.circular = false,
  });

  final GlobalKey? targetKey;
  final String title;
  final String body;
  final IconData? icon;
  final bool skipIfTargetMissing;
  final double spotlightPadding;
  final bool circular;
}

/// Keys that [CompositionPreview] attaches to its controls so the walkthrough
/// can spotlight them. Only the main studio preview passes these.
class CompositionPreviewWalkthroughKeys {
  final GlobalKey stage = GlobalKey(debugLabel: 'walkthrough_stage');
  final GlobalKey remix = GlobalKey(debugLabel: 'walkthrough_remix');
  final GlobalKey playback = GlobalKey(debugLabel: 'walkthrough_playback');
  final GlobalKey addLayer = GlobalKey(debugLabel: 'walkthrough_add_layer');
  final GlobalKey timelineToggle = GlobalKey(debugLabel: 'walkthrough_timeline_toggle');
}

/// Wraps [child] in a [KeyedSubtree] when [key] is non-null. Adds no render
/// object, so layout and visuals are unchanged.
Widget walkthroughTarget(GlobalKey? key, Widget child) => key == null ? child : KeyedSubtree(key: key, child: child);

class OnboardingWalkthrough {
  OnboardingWalkthrough._();

  static const String _prefsKey = 'clipchop_onboarding_walkthrough_done_v1';
  static bool _isShowing = false;

  static bool get isShowing => _isShowing;

  static Future<bool> hasCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_prefsKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, true);
    } catch (_) {}
  }

  /// Shows the walkthrough on top of the current screen. Completes when the
  /// user finishes or skips it (including via the system back button).
  static Future<void> show(BuildContext context, {required List<WalkthroughStep> steps, Color accent = const Color(0xFF8B5CF6), Color surface = const Color(0xFF111827)}) async {
    if (_isShowing || steps.isEmpty) return;
    _isShowing = true;
    try {
      await Navigator.of(context).push(PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: false,
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, __, ___) => _WalkthroughOverlay(steps: steps, accent: accent, surface: surface),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
      ));
    } finally {
      _isShowing = false;
      await markCompleted();
    }
  }
}

class _WalkthroughOverlay extends StatefulWidget {
  const _WalkthroughOverlay({required this.steps, required this.accent, required this.surface});

  final List<WalkthroughStep> steps;
  final Color accent;
  final Color surface;

  @override
  State<_WalkthroughOverlay> createState() => _WalkthroughOverlayState();
}

class _WalkthroughOverlayState extends State<_WalkthroughOverlay> with TickerProviderStateMixin {
  late final AnimationController _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  late final Ticker _tracker;

  int _index = 0;
  Rect? _fromRect; // spotlight rect at the start of the current transition
  Rect? _targetRect; // live rect of the current target (tracked every frame)
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tracker = createTicker((_) => _trackTarget())..start();
    final first = _nextAvailable(0, 1);
    _index = first ?? 0;
    WidgetsBinding.instance.addPostFrameCallback((_) => _goTo(_index, animateFrom: null));
  }

  @override
  void dispose() {
    _tracker.dispose();
    _move.dispose();
    _pulse.dispose();
    super.dispose();
  }

  WalkthroughStep get _step => widget.steps[_index];

  Rect? _rectFor(WalkthroughStep step) {
    final ctx = step.targetKey?.currentContext;
    if (ctx == null) return null;
    final ro = ctx.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize || ro.size.isEmpty) return null;
    final topLeft = ro.localToGlobal(Offset.zero);
    return (topLeft & ro.size).inflate(step.spotlightPadding);
  }

  bool _isAvailable(WalkthroughStep step) => step.targetKey == null || !step.skipIfTargetMissing || _rectFor(step) != null;

  /// Finds the next step index (in [direction]) whose target is available.
  int? _nextAvailable(int from, int direction) {
    for (var i = from; i >= 0 && i < widget.steps.length; i += direction) {
      if (_isAvailable(widget.steps[i])) return i;
    }
    return null;
  }

  void _trackTarget() {
    if (!mounted) return;
    final rect = _rectFor(_step);
    if (rect != _targetRect) setState(() => _targetRect = rect);
  }

  Rect? get _displayRect {
    final to = _targetRect;
    final from = _fromRect;
    if (to == null) return null;
    if (from == null) return to;
    return Rect.lerp(from, to, Curves.easeInOutCubic.transform(_move.value));
  }

  Future<void> _goTo(int index, {required Rect? animateFrom}) async {
    if (!mounted) return;
    _busy = true;
    final step = widget.steps[index];
    final ctx = step.targetKey?.currentContext;
    if (ctx != null) {
      try {
        await Scrollable.ensureVisible(ctx, alignment: 0.35, duration: const Duration(milliseconds: 350), curve: Curves.easeInOut);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _index = index;
      _fromRect = animateFrom;
      _targetRect = _rectFor(step);
    });
    _move.forward(from: 0);
    _busy = false;
  }

  void _next() {
    if (_busy) return;
    final next = _nextAvailable(_index + 1, 1);
    if (next == null) {
      _finish();
    } else {
      _goTo(next, animateFrom: _displayRect);
    }
  }

  void _back() {
    if (_busy) return;
    final prev = _nextAvailable(_index - 1, -1);
    if (prev != null) _goTo(prev, animateFrom: _displayRect);
  }

  void _finish() {
    if (mounted) Navigator.of(context).maybePop();
  }

  int get _visibleCount => widget.steps.where(_isAvailable).length;
  int get _visiblePosition => widget.steps.take(_index + 1).where(_isAvailable).length;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final isLast = _nextAvailable(_index + 1, 1) == null;
    final isFirst = _nextAvailable(_index - 1, -1) == null;

    return Material(
      type: MaterialType.transparency,
      child: AnimatedBuilder(
        animation: Listenable.merge([_move, _pulse]),
        builder: (context, _) {
          final hole = _displayRect;
          return Stack(
            children: [
              // Dimmed backdrop with spotlight cut-out. Absorbs taps on the app;
              // tapping inside the spotlight advances the tour.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) {
                    if (hole != null && hole.contains(details.globalPosition)) _next();
                  },
                  child: CustomPaint(
                    painter: _SpotlightPainter(hole: hole, circular: _step.circular, pulse: _pulse.value, accent: widget.accent),
                  ),
                ),
              ),
              _buildCard(context, size, media.padding, hole, isFirst, isLast),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCard(BuildContext context, Size size, EdgeInsets safe, Rect? hole, bool isFirst, bool isLast) {
    const margin = 16.0;
    const gap = 14.0;
    final cardWidth = math.min(size.width - margin * 2, 360.0);
    final step = _step;

    final card = TweenAnimationBuilder<double>(
      key: ValueKey(_index),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * 12), child: child)),
      child: Container(
        width: cardWidth,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
        decoration: BoxDecoration(
          color: widget.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: widget.accent.withValues(alpha: 0.45)),
          boxShadow: [BoxShadow(color: AppColors.shadow(0.5), blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (step.icon != null) ...[
                  Container(
                    width: 30, height: 30,
                    decoration: BoxDecoration(color: widget.accent.withValues(alpha: 0.15), shape: BoxShape.circle),
                    child: Icon(step.icon, color: widget.accent, size: 17),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(child: Text(step.title, style: TextStyle(color: AppColors.text, fontSize: 16, fontWeight: FontWeight.w900))),
                Text('$_visiblePosition / $_visibleCount', style: TextStyle(color: AppColors.text.withValues(alpha: 0.5), fontSize: 11, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 10),
            Text(step.body, style: TextStyle(color: AppColors.text.withValues(alpha: 0.82), fontSize: 13, height: 1.4)),
            const SizedBox(height: 12),
            _buildDots(),
            const SizedBox(height: 6),
            Row(
              children: [
                if (!isLast)
                  TextButton(
                    onPressed: _finish,
                    style: TextButton.styleFrom(foregroundColor: AppColors.text.withValues(alpha: 0.6), padding: const EdgeInsets.symmetric(horizontal: 8)),
                    child: const Text('Skip tour'),
                  ),
                const Spacer(),
                if (!isFirst)
                  TextButton(
                    onPressed: _back,
                    style: TextButton.styleFrom(foregroundColor: AppColors.text, padding: const EdgeInsets.symmetric(horizontal: 12)),
                    child: const Text('Back'),
                  ),
                const SizedBox(width: 4),
                ElevatedButton(
                  onPressed: _next,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  child: Text(isLast ? "Let's go" : 'Next'),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (hole == null) {
      return Center(child: card);
    }

    final left = (hole.center.dx - cardWidth / 2).clamp(margin, math.max(margin, size.width - cardWidth - margin)).toDouble();
    final spaceBelow = size.height - safe.bottom - hole.bottom;
    final spaceAbove = hole.top - safe.top;
    const neededSpace = 230.0;

    if (spaceBelow >= neededSpace) {
      return Positioned(left: left, top: hole.bottom + gap, child: card);
    }
    if (spaceAbove >= neededSpace) {
      return Positioned(left: left, bottom: size.height - hole.top + gap, child: card);
    }
    // Large target (e.g. the preview): float the card over the bottom of the screen.
    return Positioned(left: left, bottom: safe.bottom + margin, child: card);
  }

  Widget _buildDots() {
    final total = _visibleCount;
    final current = _visiblePosition - 1;
    return Row(
      children: [
        for (var i = 0; i < total; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            margin: const EdgeInsets.only(right: 5),
            width: i == current ? 18 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == current ? widget.accent : AppColors.text.withValues(alpha: i < current ? 0.5 : 0.2),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  _SpotlightPainter({required this.hole, required this.circular, required this.pulse, required this.accent});

  final Rect? hole;
  final bool circular;
  final double pulse;
  final Color accent;

  RRect _shape(Rect r) {
    if (circular) {
      final d = math.max(r.width, r.height);
      final sq = Rect.fromCenter(center: r.center, width: d, height: d);
      return RRect.fromRectAndRadius(sq, Radius.circular(d / 2));
    }
    return RRect.fromRectAndRadius(r, const Radius.circular(14));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final backdrop = Paint()..color = Colors.black.withValues(alpha: AppColors.isDark ? 0.72 : 0.55);
    final full = Path()..addRect(Offset.zero & size);
    final h = hole;
    if (h == null) {
      canvas.drawPath(full, backdrop);
      return;
    }
    final shape = _shape(h);
    canvas.drawPath(Path.combine(PathOperation.difference, full, Path()..addRRect(shape)), backdrop);

    // Solid accent ring around the spotlight.
    canvas.drawRRect(shape, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = accent);

    // Expanding, fading pulse ring to draw the eye.
    final grow = 4 + pulse * 14;
    canvas.drawRRect(shape.inflate(grow), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = accent.withValues(alpha: (1 - pulse) * 0.6));
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) => old.hole != hole || old.pulse != pulse || old.circular != circular || old.accent != accent;
}
