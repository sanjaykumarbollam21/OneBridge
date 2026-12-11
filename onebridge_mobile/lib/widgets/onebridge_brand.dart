import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';

/// Interlocking double-pill OneBridge brandmark matching the Figma redesign.
class OneBridgeBrandMark extends StatelessWidget {
  final double size;

  const OneBridgeBrandMark({super.key, this.size = 32});

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final pillW = size * 0.68;
    final pillH = size * 0.34;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: size * 0.06,
            top: size * 0.22,
            child: Transform.rotate(
              angle: -34 * math.pi / 180,
              child: Container(
                width: pillW,
                height: pillH,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: palette.accent, width: 2),
                ),
              ),
            ),
          ),
          Positioned(
            left: size * 0.28,
            top: size * 0.41,
            child: Transform.rotate(
              angle: -34 * math.pi / 180,
              child: Container(
                width: pillW,
                height: pillH,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: palette.isDark
                        ? palette.textPrimary
                        : palette.saddle,
                    width: 2,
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
