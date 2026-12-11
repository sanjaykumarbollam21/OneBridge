import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';

/// 1. BeruEmberSpinner — 270 deg circular arc with fading tail.
class BeruEmberSpinner extends StatefulWidget {
  final double size;
  const BeruEmberSpinner({super.key, this.size = 24});

  @override
  State<BeruEmberSpinner> createState() => _BeruEmberSpinnerState();
}

class _BeruEmberSpinnerState extends State<BeruEmberSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced && _ctrl.isAnimating) _ctrl.stop();
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) => CustomPaint(
          painter: _ArcPainter(
            angle: reduced ? 0.0 : _ctrl.value * 2 * math.pi,
            sweep: 1.5 * math.pi,
            color: palette.accent,
          ),
        ),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  final double angle;
  final double sweep;
  final Color color;
  _ArcPainter({required this.angle, required this.sweep, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(Offset.zero & size, angle, sweep, false, paint);
  }

  @override
  bool shouldRepaint(covariant _ArcPainter oldDelegate) =>
      oldDelegate.angle != angle ||
      oldDelegate.sweep != sweep ||
      oldDelegate.color != color;
}

/// 2. BeruOrbitDots — 3 warm orbiting dots.
class BeruOrbitDots extends StatefulWidget {
  final double size;
  const BeruOrbitDots({super.key, this.size = 28});

  @override
  State<BeruOrbitDots> createState() => _BeruOrbitDotsState();
}

class _BeruOrbitDotsState extends State<BeruOrbitDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1400))
      ..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _dot(palette.textPrimary),
          const SizedBox(width: 4),
          _dot(palette.accent),
          const SizedBox(width: 4),
          _dot(palette.saddle),
        ],
      );
    }
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) => CustomPaint(
          painter: _OrbitPainter(t: _ctrl.value, palette: palette),
        ),
      ),
    );
  }

  Widget _dot(Color c) => Container(
      width: 5,
      height: 5,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle));
}

class _OrbitPainter extends CustomPainter {
  final double t;
  final BeruPalette palette;
  _OrbitPainter({required this.t, required this.palette});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.35;
    final colors = [palette.textPrimary, palette.accent, palette.saddle];
    for (int i = 0; i < 3; i++) {
      final a = t * 2 * math.pi + i * (2 * math.pi / 3);
      canvas.drawCircle(Offset(c.dx + r * math.cos(a), c.dy + r * math.sin(a)),
          3.2, Paint()..color = colors[i]);
    }
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter oldDelegate) => oldDelegate.t != t;
}

/// 3. BeruWaveBars — 5 vertical sinusoidal bars.
class BeruWaveBars extends StatefulWidget {
  final double height;
  const BeruWaveBars({super.key, this.height = 24});

  @override
  State<BeruWaveBars> createState() => _BeruWaveBarsState();
}

class _BeruWaveBarsState extends State<BeruWaveBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1000))
      ..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final factors = reduced
            ? [0.4, 0.7, 1.0, 0.7, 0.4]
            : List.generate(
                5,
                (i) =>
                    0.35 +
                    0.65 *
                        (0.5 +
                            0.5 *
                                math.sin(_ctrl.value * 2 * math.pi + i * 0.9)));
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: factors
              .map(
                (f) => Container(
                  width: 3,
                  height: math.max(4.0, widget.height * f),
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  decoration: BoxDecoration(
                    color: palette.accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

/// 4. BeruSkeleton — Surface to Elevated shimmer placeholder.
class BeruSkeleton extends StatefulWidget {
  final double height;
  final double? width;
  final double borderRadius;

  const BeruSkeleton(
      {super.key, this.height = 68, this.width, this.borderRadius = 14});

  @override
  State<BeruSkeleton> createState() => _BeruSkeletonState();
}

class _BeruSkeletonState extends State<BeruSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1400))
      ..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      return Container(
        height: widget.height,
        width: widget.width,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) => Container(
        height: widget.height,
        width: widget.width,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          gradient: LinearGradient(
            begin: Alignment(-1.0 + 2.0 * _ctrl.value, 0),
            end: Alignment(1.0 + 2.0 * _ctrl.value, 0),
            colors: [palette.surface, palette.elevated, palette.surface],
          ),
        ),
      ),
    );
  }
}

/// 5. BeruProgressRing — Determinate circular arc with percentage text.
class BeruProgressRing extends StatelessWidget {
  final double progress;
  final double size;

  const BeruProgressRing({super.key, required this.progress, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final clamped = progress.clamp(0.0, 1.0);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value: clamped,
            strokeWidth: 3.5,
            backgroundColor: palette.border,
            valueColor: AlwaysStoppedAnimation(palette.sage),
          ),
          Text(
            '${(clamped * 100).round()}%',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: palette.textPrimary),
          ),
        ],
      ),
    );
  }
}

/// 6. BeruCountdownRing — Shrinking countdown arc with centered cancel icon or seconds.
class BeruCountdownRing extends StatelessWidget {
  final double progress; // 1.0 -> 0.0
  final int remainingSeconds;
  final VoidCallback? onCancel;

  const BeruCountdownRing({
    super.key,
    required this.progress,
    required this.remainingSeconds,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      onTap: onCancel,
      child: SizedBox(
        width: 42,
        height: 42,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (!reduced)
              CircularProgressIndicator(
                value: progress.clamp(0.0, 1.0),
                strokeWidth: 3.0,
                backgroundColor: palette.border,
                valueColor: AlwaysStoppedAnimation(palette.amber),
              ),
            Text(
              '${remainingSeconds}s',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: palette.amber),
            ),
          ],
        ),
      ),
    );
  }
}

/// 7. BeruPullRefresh — Indeterminate warm linear shimmer bar.
class BeruPullRefresh extends StatefulWidget {
  const BeruPullRefresh({super.key});

  @override
  State<BeruPullRefresh> createState() => _BeruPullRefreshState();
}

class _BeruPullRefreshState extends State<BeruPullRefresh>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1200))
      ..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      return Container(height: 3, color: palette.amber);
    }
    return SizedBox(
      height: 3,
      child: LinearProgressIndicator(
        backgroundColor: palette.elevated,
        valueColor: AlwaysStoppedAnimation(palette.accent),
      ),
    );
  }
}
