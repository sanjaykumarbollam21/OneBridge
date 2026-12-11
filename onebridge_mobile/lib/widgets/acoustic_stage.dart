import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';
import 'package:onebridge_mobile/widgets/onebridge_orb.dart';

/// Refined 3D "Warm Ceramic Acoustic Dish" stage supporting [BeruOrb].
///
/// Renders a 32-degree foreshortened architectural ceramic/travertine plinth,
/// directional studio key lighting, grounded contact shadow that breathes with
/// orb levitation, and state-driven perspective acoustic contours while keeping
/// the central zone clean and unobstructed.
class AcousticStage extends StatefulWidget {
  final BeruOrbState state;
  final double amplitude;
  final Widget child;
  final double width;
  final double height;

  const AcousticStage({
    super.key,
    required this.state,
    required this.child,
    this.amplitude = 0.0,
    this.width = 316.0,
    this.height = 224.0,
  });

  @override
  State<AcousticStage> createState() => _AcousticStageState();
}

class _AcousticStageState extends State<AcousticStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _levitationY(double t, bool reducedMotion) {
    if (reducedMotion || widget.state == BeruOrbState.disabled) {
      return 4.0;
    }
    final phase = t * 2.0 * math.pi;
    switch (widget.state) {
      case BeruOrbState.listening:
        return -3.0 +
            1.6 * math.sin(phase * 2.0) -
            widget.amplitude.clamp(0.0, 1.0) * 2.5;
      case BeruOrbState.speaking:
        return -2.0 + 2.2 * math.sin(phase * 2.5);
      case BeruOrbState.thinking:
      case BeruOrbState.transcribing:
        return 1.0 + 1.0 * math.sin(phase * 1.5);
      case BeruOrbState.confirming:
      case BeruOrbState.executing:
        return -1.5;
      case BeruOrbState.error:
        return 2.5;
      case BeruOrbState.idle:
        return -1.0 + 2.5 * math.sin(phase);
      case BeruOrbState.disabled:
        return 4.0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    if (reducedMotion && _controller.isAnimating) {
      _controller.stop();
    } else if (!reducedMotion &&
        !_controller.isAnimating &&
        widget.state != BeruOrbState.disabled) {
      _controller.repeat();
    }

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = reducedMotion ? 0.0 : _controller.value;
          final liftY = _levitationY(t, reducedMotion);
          // Normalize lift height to [0, 1] so the contact shadow narrows as orb rises.
          final elevationNorm = ((-liftY + 4.5) / 10.0).clamp(0.0, 1.0);

          return Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _AcousticStagePainter(
                      state: widget.state,
                      t: t,
                      amplitude: widget.amplitude.clamp(0.0, 1.0),
                      elevationNorm: elevationNorm,
                      palette: palette,
                      reducedMotion: reducedMotion,
                    ),
                  ),
                ),
              ),
              Transform.translate(
                offset: Offset(0, -10.0 + liftY),
                child: child,
              ),
            ],
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _AcousticStagePainter extends CustomPainter {
  final BeruOrbState state;
  final double t;
  final double amplitude;
  final double elevationNorm;
  final BeruPalette palette;
  final bool reducedMotion;

  _AcousticStagePainter({
    required this.state,
    required this.t,
    required this.amplitude,
    required this.elevationNorm,
    required this.palette,
    required this.reducedMotion,
  });

  Color _stateAccent() {
    switch (state) {
      case BeruOrbState.listening:
      case BeruOrbState.speaking:
        return palette.amber;
      case BeruOrbState.confirming:
        return palette.amber;
      case BeruOrbState.executing:
        return palette.sage;
      case BeruOrbState.error:
        return palette.terracotta;
      case BeruOrbState.transcribing:
      case BeruOrbState.thinking:
        return palette.textPrimary;
      case BeruOrbState.disabled:
        return palette.textMuted;
      case BeruOrbState.idle:
        return palette.accent;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    // Place the foreshortened plinth floor beneath the levitating orb center.
    final dishCenter = Offset(cx, size.height * 0.67);
    final outerRx = math.min(size.width * 0.45, 146.0);
    final outerRy = outerRx * 0.36; // ~32-degree studio camera foreshortening
    final accent = _stateAccent();
    final isDark = palette.isDark;
    final activeFade = state == BeruOrbState.disabled ? 0.52 : 1.0;

    // 1. Overhead studio key-light wash aligned with orb specular (-0.35, -0.5)
    final washAlpha = (state == BeruOrbState.listening ||
            state == BeruOrbState.speaking)
        ? (isDark ? 0.24 : 0.16)
        : (isDark ? 0.13 : 0.10);
    final washCenter = Offset(cx, size.height * 0.42);
    final washRadius = math.max(size.width, size.height) * 0.52;
    canvas.drawCircle(
      washCenter,
      washRadius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.18, -0.25),
          colors: [
            accent.withValues(alpha: washAlpha * activeFade),
            accent.withValues(alpha: washAlpha * 0.25 * activeFade),
            accent.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(Rect.fromCircle(center: washCenter, radius: washRadius)),
    );

    // 2. Soft floor ambient shadow beneath the outer plinth
    final plinthDropRect = Rect.fromCenter(
      center: dishCenter.translate(0, outerRy * 0.24),
      width: outerRx * 2.12,
      height: outerRy * 2.08,
    );
    canvas.drawOval(
      plinthDropRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            (isDark ? const Color(0xFF060402) : const Color(0xFF442C1C))
                .withValues(alpha: (isDark ? 0.56 : 0.13) * activeFade),
            Colors.transparent,
          ],
        ).createShader(plinthDropRect),
    );

    // 3. Stepped 3D Ceramic Plinth Terrace (Outer Step)
    final outerRect = Rect.fromCenter(
      center: dishCenter,
      width: outerRx * 2,
      height: outerRy * 2,
    );
    final outerStepPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [
                const Color(0xFF332923),
                const Color(0xFF231D19),
                const Color(0xFF171310),
              ]
            : [
                const Color(0xFFFFFEFB),
                const Color(0xFFF6EFE6),
                const Color(0xFFE7DBD0),
              ],
      ).createShader(outerRect);
    canvas.drawOval(outerRect, outerStepPaint);

    // Top-left studio bevel highlight & warm lower-right rim bounce
    final rimAlpha = (state == BeruOrbState.listening ||
            state == BeruOrbState.speaking ||
            state == BeruOrbState.confirming)
        ? 0.42
        : 0.24;
    canvas.drawOval(
      outerRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            (isDark ? accent : Colors.white)
                .withValues(alpha: (isDark ? rimAlpha : 0.90) * activeFade),
            accent.withValues(alpha: rimAlpha * 0.45 * activeFade),
            (isDark ? const Color(0xFF120D0A) : const Color(0xFFD6C7B9))
                .withValues(alpha: 0.55 * activeFade),
          ],
        ).createShader(outerRect),
    );

    // 4. Inner Honed Ceramic Well (concavity keeping center visually quiet)
    final wellRx = outerRx * 0.78;
    final wellRy = outerRy * 0.78;
    final wellRect = Rect.fromCenter(
      center: dishCenter.translate(0, 1.5),
      width: wellRx * 2,
      height: wellRy * 2,
    );
    canvas.drawOval(
      wellRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.0, 0.12),
          radius: 0.92,
          colors: isDark
              ? [
                  const Color(0xFF15110E),
                  const Color(0xFF1F1915),
                  const Color(0xFF2A221D),
                ]
              : [
                  const Color(0xFFEAE0D3),
                  const Color(0xFFF3ECE2),
                  const Color(0xFFFBF7F1),
                ],
          stops: const [0.0, 0.65, 1.0],
        ).createShader(wellRect),
    );

    // Subtle inner step catchlight hairline
    canvas.drawOval(
      wellRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = (isDark ? accent : Colors.white)
            .withValues(alpha: (isDark ? 0.18 : 0.65) * activeFade),
    );

    // 5. Perspective Horizontal Acoustic Waves (Listening / Speaking / Executing)
    if (!reducedMotion &&
        (state == BeruOrbState.listening ||
            state == BeruOrbState.speaking ||
            state == BeruOrbState.executing)) {
      final waveCount = state == BeruOrbState.executing ? 1 : 2;
      for (int i = 0; i < waveCount; i++) {
        final speed = state == BeruOrbState.speaking ? 1.8 : 1.3;
        final prog = (t * speed + i / waveCount) % 1.0;
        final waveScale = 0.52 + 0.50 * prog;
        final waveRect = Rect.fromCenter(
          center: dishCenter.translate(0, 1.0),
          width: outerRx * 2 * waveScale,
          height: outerRy * 2 * waveScale,
        );
        final alpha = (1.0 - prog) *
            (state == BeruOrbState.speaking ? 0.36 : 0.28 + 0.18 * amplitude);
        canvas.drawOval(
          waveRect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = accent.withValues(alpha: alpha),
        );
      }
    }

    // 6. Tilted Brushed-Bronze Gimbal Ring & Precessing Specular Glint
    if (state != BeruOrbState.disabled) {
      canvas.save();
      canvas.translate(dishCenter.dx, dishCenter.dy - 2.0);
      canvas.rotate(-0.06); // ~ -3.4 deg subtle architectural asymmetry
      final ringRx = outerRx * 0.91;
      final ringRy = outerRy * 0.91;
      final ringRect = Rect.fromCenter(
        center: Offset.zero,
        width: ringRx * 2,
        height: ringRy * 2,
      );
      canvas.drawOval(
        ringRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = state == BeruOrbState.confirming ? 1.6 : 0.9
          ..color = accent.withValues(
            alpha: (state == BeruOrbState.confirming ? 0.52 : 0.19) *
                activeFade,
          ),
      );

      if (!reducedMotion &&
          (state == BeruOrbState.thinking ||
              state == BeruOrbState.transcribing ||
              state == BeruOrbState.idle)) {
        final glintSpeed = state == BeruOrbState.idle ? 1.0 : 3.0;
        final angle = t * 2.0 * math.pi * glintSpeed;
        final gx = ringRx * math.cos(angle);
        final gy = ringRy * math.sin(angle);
        canvas.drawCircle(
          Offset(gx, gy),
          state == BeruOrbState.idle ? 2.0 : 3.2,
          Paint()
            ..color = accent.withValues(
              alpha: state == BeruOrbState.idle ? 0.35 : 0.78,
            ),
        );
      }
      canvas.restore();
    }

    // 7. Grounded Orb Contact Shadow (Ambient Occlusion inversely scaled with lift)
    final shadowScale = 1.0 - 0.16 * elevationNorm;
    final shadowAlpha = (isDark ? 0.62 : 0.17) * (1.0 - 0.25 * elevationNorm);
    final contactRect = Rect.fromCenter(
      center: dishCenter.translate(0, 2.5),
      width: outerRx * 0.66 * shadowScale,
      height: outerRy * 0.52 * shadowScale,
    );
    canvas.drawOval(
      contactRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            (isDark ? const Color(0xFF070402) : const Color(0xFF442C1C))
                .withValues(alpha: shadowAlpha * activeFade),
            Colors.transparent,
          ],
        ).createShader(contactRect),
    );
  }

  @override
  bool shouldRepaint(covariant _AcousticStagePainter oldDelegate) {
    return oldDelegate.state != state ||
        oldDelegate.t != t ||
        oldDelegate.amplitude != amplitude ||
        oldDelegate.elevationNorm != elevationNorm ||
        oldDelegate.palette.isDark != palette.isDark ||
        oldDelegate.reducedMotion != reducedMotion;
  }
}
