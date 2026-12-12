import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';
import 'package:onebridge_mobile/widgets/onebridge_orb.dart';

class _SpherePoint {
  final double x;
  final double y;
  final double z;
  final double radiusPx;
  final double alpha;

  const _SpherePoint(this.x, this.y, this.z, this.radiusPx, this.alpha);
}

List<_SpherePoint> _buildParticleCloud() {
  final rng = math.Random(20261212);
  final points = <_SpherePoint>[];

  // 1) Main hollow spherical shell biased gently toward outer rim & poles
  const int shellCount = 1450;
  for (int i = 0; i < shellCount; i++) {
    final u = rng.nextDouble() * 2.0 - 1.0;
    final theta = rng.nextDouble() * 2.0 * math.pi;
    final sinPhi = math.sqrt(math.max(0.0, 1.0 - u * u));
    final jitterR = 0.90 + rng.nextDouble() * 0.14;
    final x = sinPhi * math.cos(theta) * jitterR;
    final y = u * jitterR;
    final z = sinPhi * math.sin(theta) * jitterR;

    // Sparse center, brighter dense edges & polar crown
    final radial2D = math.sqrt(x * x + y * y);
    if (radial2D < 0.56 && rng.nextDouble() < 0.55) {
      continue;
    }
    final poleBoost = y.abs() > 0.72 ? 0.25 : 0.0;
    final rimBoost = math.pow(radial2D.clamp(0.0, 1.0), 1.6).toDouble();
    final alpha = (0.28 + 0.52 * rimBoost + poleBoost).clamp(0.18, 0.95);
    final radiusPx = 0.75 + rng.nextDouble() * 1.15;
    points.add(_SpherePoint(x, y, z, radiusPx, alpha));
  }

  // 2) Dense bright top and bottom pole caps matching reference silhouette
  const int poleCount = 420;
  for (int i = 0; i < poleCount; i++) {
    final sign = i.isEven ? 1.0 : -1.0;
    final capSpread = rng.nextDouble() * 0.52;
    final theta = rng.nextDouble() * 2.0 * math.pi;
    final y = sign * (0.76 + rng.nextDouble() * 0.26);
    final ring = math.sqrt(math.max(0.0, 1.02 - y * y)) * (0.35 + capSpread);
    final x = ring * math.cos(theta);
    final z = ring * math.sin(theta);
    final alpha = (0.45 + rng.nextDouble() * 0.50).clamp(0.35, 0.96);
    final radiusPx = 0.8 + rng.nextDouble() * 1.25;
    points.add(_SpherePoint(x, y, z, radiusPx, alpha));
  }

  return List<_SpherePoint>.unmodifiable(points);
}

final List<_SpherePoint> _kCloudPoints = _buildParticleCloud();

/// Pure-black monochrome stippled particle-sphere orb for Dark Mode Voice Mode.
/// Remains completely static by default and rotates only while listening or thinking.
class ParticleSphereOrb extends StatefulWidget {
  final BeruOrbState state;
  final double size;
  final String? liveText;
  final String? responseText;
  final VoidCallback? onTap;

  const ParticleSphereOrb({
    super.key,
    required this.state,
    this.size = 204.0,
    this.liveText,
    this.responseText,
    this.onTap,
  });

  static bool shouldRotateForState(BeruOrbState state) {
    return state == BeruOrbState.listening ||
        state == BeruOrbState.thinking ||
        state == BeruOrbState.transcribing;
  }

  @override
  State<ParticleSphereOrb> createState() => ParticleSphereOrbState();
}

class ParticleSphereOrbState extends State<ParticleSphereOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  bool get isAnimatingRotation => _controller.isAnimating;
  double get currentAngleRadians => _controller.value * 2.0 * math.pi;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _durationForState(widget.state),
    );
    _syncAnimation(reducedMotion: false);
  }

  Duration _durationForState(BeruOrbState s) {
    return s == BeruOrbState.listening
        ? const Duration(milliseconds: 4200)
        : const Duration(milliseconds: 6800);
  }

  void _syncAnimation({required bool reducedMotion}) {
    final shouldRotate =
        !reducedMotion && ParticleSphereOrb.shouldRotateForState(widget.state);
    if (shouldRotate) {
      final targetDuration = _durationForState(widget.state);
      if (_controller.duration != targetDuration) {
        _controller.duration = targetDuration;
      }
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void didUpdateWidget(covariant ParticleSphereOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      final reducedMotion = MediaQuery.disableAnimationsOf(context);
      _syncAnimation(reducedMotion: reducedMotion);
    }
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

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    _syncAnimation(reducedMotion: reducedMotion);
    final effectiveSize = math.max(widget.size, 96.0);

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
                final angle = ParticleSphereOrb.shouldRotateForState(widget.state) &&
                        !reducedMotion
                    ? _controller.value * 2.0 * math.pi
                    : 0.0;
                return CustomPaint(
                  painter: _ParticleSpherePainter(
                    angle: angle,
                    disabled: widget.state == BeruOrbState.disabled,
                    tint: widget.state == BeruOrbState.error
                        ? BeruPalette.of(context).terracotta
                        : Colors.white,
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

class _ParticleSpherePainter extends CustomPainter {
  final double angle;
  final bool disabled;
  final Color tint;

  const _ParticleSpherePainter({
    required this.angle,
    required this.disabled,
    required this.tint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2.0;
    final cy = size.height / 2.0;
    final radius = math.min(size.width, size.height) * 0.44;
    final cosA = math.cos(angle);
    final sinA = math.sin(angle);
    // Subtle 11-degree vertical tilt for natural 3D rotation perspective
    const double tiltSin = 0.19;
    const double tiltCos = 0.981;

    final paint = Paint()..style = PaintingStyle.fill;
    final baseAlphaScale = disabled ? 0.35 : 1.0;

    for (final p in _kCloudPoints) {
      final rx = p.x * cosA - p.z * sinA;
      final rz0 = p.x * sinA + p.z * cosA;
      final ry = p.y * tiltCos - rz0 * tiltSin;
      final rz = p.y * tiltSin + rz0 * tiltCos;

      // Subtle depth attenuation so near side pops sharper than far hemisphere
      final depthAlpha = (0.58 + 0.42 * rz).clamp(0.20, 1.0);
      final alpha = (p.alpha * depthAlpha * baseAlphaScale).clamp(0.08, 0.96);
      paint.color = tint.withValues(alpha: alpha);

      final px = cx + rx * radius;
      final py = cy + ry * radius;
      final dotR = p.radiusPx * (0.85 + 0.18 * rz);
      canvas.drawCircle(Offset(px, py), dotR.clamp(0.55, 2.2), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ParticleSpherePainter oldDelegate) {
    return oldDelegate.angle != angle ||
        oldDelegate.disabled != disabled ||
        oldDelegate.tint != tint;
  }
}
