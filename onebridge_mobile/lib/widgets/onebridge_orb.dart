import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';

enum BeruOrbState {
  idle,
  listening,
  transcribing,
  thinking,
  confirming,
  executing,
  speaking,
  error,
  disabled,
}

class _EmberParticle {
  final double seedX;
  final double speed;
  final double size;
  const _EmberParticle(this.seedX, this.speed, this.size);
}

const List<_EmberParticle> _kParticles = [
  _EmberParticle(-0.55, 0.18, 2.2),
  _EmberParticle(-0.32, 0.28, 1.8),
  _EmberParticle(-0.12, 0.22, 2.5),
  _EmberParticle(0.08, 0.35, 1.6),
  _EmberParticle(0.24, 0.19, 2.1),
  _EmberParticle(0.41, 0.31, 1.9),
  _EmberParticle(0.58, 0.25, 2.4),
  _EmberParticle(-0.44, 0.38, 1.5),
];

/// Pure-code animated Ember Orb per UX_SPEC.md Section 7.
class BeruOrb extends StatefulWidget {
  final BeruOrbState state;
  final double amplitude;
  final double size;
  final String? liveText;
  final String? responseText;
  final double countdownProgress; // 1.0 -> 0.0 for soft confirming
  final VoidCallback? onTap;

  const BeruOrb({
    super.key,
    required this.state,
    this.amplitude = 0.0,
    this.size = 148.0,
    this.liveText,
    this.responseText,
    this.countdownProgress = 1.0,
    this.onTap,
  });

  @override
  State<BeruOrb> createState() => _BeruOrbState();
}

class _BeruOrbState extends State<BeruOrb> with SingleTickerProviderStateMixin {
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

  String _semanticsLabel() {
    switch (widget.state) {
      case BeruOrbState.idle:
        return 'Voice Assistant Idle. Double tap to talk.';
      case BeruOrbState.listening:
        return 'Listening. Speak your command now.';
      case BeruOrbState.transcribing:
        return 'Transcribing speech: ${widget.liveText ?? ""}';
      case BeruOrbState.thinking:
        return 'Thinking. Processing request.';
      case BeruOrbState.confirming:
        return 'Awaiting confirmation.';
      case BeruOrbState.executing:
        return 'Executing action.';
      case BeruOrbState.speaking:
        return 'Speaking: ${widget.responseText ?? ""}';
      case BeruOrbState.error:
        return 'Error occurred. Tap to retry.';
      case BeruOrbState.disabled:
        return 'Voice Assistant Offline.';
    }
  }

  IconData _stateIcon() {
    switch (widget.state) {
      case BeruOrbState.idle:
      case BeruOrbState.listening:
        return Icons.mic_none_rounded;
      case BeruOrbState.transcribing:
        return Icons.graphic_eq_rounded;
      case BeruOrbState.thinking:
        return Icons.more_horiz_rounded;
      case BeruOrbState.confirming:
        return Icons.help_outline_rounded;
      case BeruOrbState.executing:
        return Icons.check_rounded;
      case BeruOrbState.speaking:
        return Icons.volume_up_rounded;
      case BeruOrbState.error:
        return Icons.priority_high_rounded;
      case BeruOrbState.disabled:
        return Icons.mic_off_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final effectiveSize = math.max(widget.size, 72.0);

    if (reducedMotion && _controller.isAnimating) {
      _controller.stop();
    } else if (!reducedMotion &&
        !_controller.isAnimating &&
        widget.state != BeruOrbState.disabled) {
      _controller.repeat();
    }

    return Semantics(
      button: widget.onTap != null && widget.state != BeruOrbState.disabled,
      enabled: widget.state != BeruOrbState.disabled,
      label: _semanticsLabel(),
      child: GestureDetector(
        onTap: widget.state == BeruOrbState.disabled ? null : widget.onTap,
        child: RepaintBoundary(
          child: SizedBox(
            width: effectiveSize,
            height: effectiveSize,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final t = reducedMotion ? 0.0 : _controller.value;
                return CustomPaint(
                  painter: _BeruOrbPainter(
                    state: widget.state,
                    t: t,
                    amplitude: widget.amplitude.clamp(0.0, 1.0),
                    countdownProgress: widget.countdownProgress.clamp(0.0, 1.0),
                    palette: palette,
                    reducedMotion: reducedMotion,
                  ),
                  child: Center(
                    child: Icon(
                      _stateIcon(),
                      size: effectiveSize * 0.24,
                      color: widget.state == BeruOrbState.disabled
                          ? palette.textMuted
                          : Colors.white,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _BeruOrbPainter extends CustomPainter {
  final BeruOrbState state;
  final double t;
  final double amplitude;
  final double countdownProgress;
  final BeruPalette palette;
  final bool reducedMotion;

  _BeruOrbPainter({
    required this.state,
    required this.t,
    required this.amplitude,
    required this.countdownProgress,
    required this.palette,
    required this.reducedMotion,
  });

  Color _ringTint() {
    switch (state) {
      case BeruOrbState.transcribing:
      case BeruOrbState.thinking:
        return palette.textPrimary;
      case BeruOrbState.confirming:
        return palette.amber;
      case BeruOrbState.executing:
        return palette.sage;
      case BeruOrbState.error:
        return palette.terracotta;
      case BeruOrbState.disabled:
        return palette.textMuted;
      default:
        return palette.accent;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseR = size.width * 0.28;
    final tint = _ringTint();

    // Error horizontal shake (6px offset)
    double shakeX = 0.0;
    if (state == BeruOrbState.error && !reducedMotion) {
      shakeX = 6.0 * math.sin(t * math.pi * 24.0);
    }
    final c = center.translate(shakeX, 0.0);

    // Core scale per state matrix
    double coreScale = 1.0;
    if (!reducedMotion) {
      if (state == BeruOrbState.idle) {
        coreScale = 1.0 + 0.03 * (0.5 + 0.5 * math.sin(t * 2 * math.pi));
      } else if (state == BeruOrbState.listening) {
        coreScale = 1.0 + 0.12 * amplitude;
      } else if (state == BeruOrbState.thinking) {
        coreScale = 0.92;
      }
    }

    // Ambient glow
    if (state != BeruOrbState.disabled) {
      final glowPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            tint.withValues(alpha: 0.28),
            tint.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: size.width * 0.48));
      canvas.drawCircle(c, size.width * 0.48, glowPaint);
    }

    // Core 3D caramel-to-espresso gradient sphere matching Figma VoiceOrb
    final coreR = baseR * coreScale;
    final corePaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.5),
        radius: 0.95,
        colors: state == BeruOrbState.disabled
            ? [palette.elevated, palette.border, palette.surface]
            : state == BeruOrbState.error
                ? [
                    const Color(0xFFF3B7AC),
                    palette.terracotta,
                    const Color(0xFF421914),
                  ]
                : palette.isDark
                    ? [
                        const Color(0xFF8A8A8A),
                        const Color(0xFF3A3A3A),
                        const Color(0xFF101010),
                      ]
                    : [
                        const Color(0xFFF5D2AA),
                        const Color(0xFFB76C3E),
                        const Color(0xFF3D1F18),
                      ],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: coreR));
    canvas.drawCircle(c, coreR, corePaint);

    // Top specular glass highlight
    if (state != BeruOrbState.disabled) {
      final highlightRect = Rect.fromCenter(
        center: Offset(c.dx, c.dy - coreR * 0.44),
        width: coreR * 0.72,
        height: coreR * 0.32,
      );
      canvas.drawOval(
        highlightRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.42),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(highlightRect),
      );
    }

    // Rings & state-specific motion
    if (reducedMotion || state == BeruOrbState.disabled) {
      final borderPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = tint;
      canvas.drawCircle(c, baseR * 1.18, borderPaint);
      return;
    }

    final phase = t * 2 * math.pi;

    if (state == BeruOrbState.idle || state == BeruOrbState.listening) {
      final radii = state == BeruOrbState.idle
          ? [1.18, 1.34, 1.50]
          : [1.25 * (1 + 0.20 * amplitude), 1.45 * (1 + 0.35 * amplitude)];
      final speeds = [0.2, -0.3, 0.15];
      for (int i = 0; i < radii.length; i++) {
        final ringR = baseR * radii[i];
        final phi = phase * speeds[i] * 6.0;
        final path = Path();
        for (int s = 0; s <= 48; s++) {
          final theta = (s / 48) * 2 * math.pi;
          final r = ringR +
              3.5 * math.sin(3 * theta + phi) +
              2.0 * math.cos(2 * theta - phi);
          final pt =
              Offset(c.dx + r * math.cos(theta), c.dy + r * math.sin(theta));
          if (s == 0) {
            path.moveTo(pt.dx, pt.dy);
          } else {
            path.lineTo(pt.dx, pt.dy);
          }
        }
        path.close();
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = tint.withValues(alpha: 0.55 - i * 0.12);
        canvas.drawPath(path, p);
      }

      // 8 drifting ember particles
      for (final ep in _kParticles) {
        final progress = (t * ep.speed * 4.0 + ep.seedX.abs()) % 1.0;
        final px = c.dx + ep.seedX * baseR * 1.4;
        final py = c.dy - progress * baseR * 1.6;
        final alpha = (1.0 - progress) * 0.65;
        canvas.drawCircle(
          Offset(px, py),
          ep.size,
          Paint()..color = palette.textPrimary.withValues(alpha: alpha),
        );
      }
    } else if (state == BeruOrbState.transcribing) {
      for (int i = 0; i < 3; i++) {
        final prog = (t * 2.0 + i / 3.0) % 1.0;
        final r = baseR * (1.0 + 0.65 * prog);
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = tint.withValues(alpha: (1.0 - prog) * 0.7),
        );
      }
    } else if (state == BeruOrbState.thinking) {
      final trackR = baseR * 1.35;
      canvas.drawCircle(
        c,
        trackR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = palette.border,
      );
      for (int i = 0; i < 3; i++) {
        final angle = phase * 1.8 + i * (2 * math.pi / 3);
        final dot = Offset(
            c.dx + trackR * math.cos(angle), c.dy + trackR * math.sin(angle));
        canvas.drawCircle(dot, 4.0, Paint()..color = tint);
      }
    } else if (state == BeruOrbState.confirming) {
      final ringR = baseR * 1.32;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: ringR),
        -math.pi / 2,
        2 * math.pi * countdownProgress,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round
          ..color = tint,
      );
    } else if (state == BeruOrbState.speaking) {
      final ringR = baseR * 1.30;
      for (int i = 0; i < 12; i++) {
        final angle = i * (2 * math.pi / 12);
        final barLen = 4.0 +
            10.0 *
                (0.5 + 0.5 * math.sin(phase * 3.0 + i * 0.8)) *
                (0.4 + 0.6 * amplitude);
        final start = Offset(
            c.dx + ringR * math.cos(angle), c.dy + ringR * math.sin(angle));
        final end = Offset(c.dx + (ringR + barLen) * math.cos(angle),
            c.dy + (ringR + barLen) * math.sin(angle));
        canvas.drawLine(
          start,
          end,
          Paint()
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round
            ..color = tint,
        );
      }
    } else {
      // Executing / Error ring
      canvas.drawCircle(
        c,
        baseR * 1.26,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = tint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BeruOrbPainter oldDelegate) {
    return oldDelegate.state != state ||
        oldDelegate.t != t ||
        oldDelegate.amplitude != amplitude ||
        oldDelegate.countdownProgress != countdownProgress ||
        oldDelegate.reducedMotion != reducedMotion;
  }
}
