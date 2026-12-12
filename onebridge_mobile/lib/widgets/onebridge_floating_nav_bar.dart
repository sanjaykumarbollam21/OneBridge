import 'package:material_ui/material_ui.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';

class BeruNavItem {
  final String label;
  final IconData icon;
  final int badgeCount;

  const BeruNavItem({
    required this.label,
    required this.icon,
    this.badgeCount = 0,
  });
}

/// Bottom navigation bar with optional elevated central Voice Orb matching Figma MobileApp.
class BeruFloatingNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<BeruNavItem> items;
  final VoidCallback? onCenterOrbTap;
  final bool centerOrbListening;

  const BeruFloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
    this.onCenterOrbTap,
    this.centerOrbListening = false,
  });

  static double totalBottomPadding(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return 76.0 + bottomInset + 16.0;
  }

  @override
  Widget build(BuildContext context) {
    // Keyboard avoidance: hide immediately when virtual keyboard opens
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }

    final palette = BeruPalette.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    if (onCenterOrbTap == null) {
      return _buildPillBar(context, palette, bottomInset);
    }

    final leftCount = items.length ~/ 2;
    return Container(
      padding: EdgeInsets.fromLTRB(12, 6, 12, 8 + bottomInset),
      decoration: BoxDecoration(
        color: palette.isDark
            ? const Color(0xFF0A0A0A)
            : palette.surface.withValues(alpha: 0.95),
        border: Border(
          top: BorderSide(
            color: palette.isDark
                ? Colors.white.withValues(alpha: 0.16)
                : palette.border,
            width: 1,
          ),
        ),
        boxShadow: palette.isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.6),
                  blurRadius: 12,
                  offset: const Offset(0, -2),
                ),
              ]
            : null,
      ),
      child: SizedBox(
        height: 62,
        child: Row(
          children: [
            for (int i = 0; i < leftCount; i++) _buildTabItem(palette, i),
            Expanded(
              child: Center(
                child: Semantics(
                  button: true,
                  label: 'Activate OneBridge voice assistant',
                  child: GestureDetector(
                    onTap: onCenterOrbTap,
                    child: Transform.translate(
                      offset: const Offset(0, -14),
                      child: Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: palette.isDark
                              ? (centerOrbListening
                                  ? const Color(0xFFD9D9D9)
                                  : Colors.white)
                              : (centerOrbListening
                                  ? palette.accent
                                  : palette.saddle),
                          border: Border.all(
                            color: palette.canvas,
                            width: 4,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black
                                  .withValues(alpha: palette.isDark ? 0.5 : 0.22),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Icon(
                          centerOrbListening
                              ? Icons.graphic_eq_rounded
                              : Icons.mic_none_rounded,
                          color: palette.isDark ? Colors.black : Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            for (int i = leftCount; i < items.length; i++)
              _buildTabItem(palette, i),
          ],
        ),
      ),
    );
  }

  Widget _buildTabItem(BeruPalette palette, int idx) {
    final item = items[idx];
    final selected = idx == currentIndex;
    final fg = selected ? palette.accent : palette.textSecondary;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        label: '${item.label}, tab ${idx + 1} of ${items.length}',
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => onTap(idx),
          child: SizedBox(
            height: 54,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(item.icon, size: 21, color: fg),
                    if (item.badgeCount > 0)
                      Positioned(
                        right: -8,
                        top: -4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: palette.accent,
                            borderRadius: BorderRadius.circular(9999),
                          ),
                          child: Text(
                            item.badgeCount > 9
                                ? '9+'
                                : '${item.badgeCount}',
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPillBar(
      BuildContext context, BeruPalette palette, double bottomInset) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final animDuration =
        reducedMotion ? Duration.zero : const Duration(milliseconds: 180);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + bottomInset),
      child: Container(
        height: 64,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: palette.surface.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(9999),
          border: Border.all(color: palette.border, width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final count = items.length;
            final cellWidth = constraints.maxWidth / count;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: animDuration,
                  curve: Curves.easeInOutCubic,
                  left: currentIndex * cellWidth,
                  top: 0,
                  bottom: 0,
                  width: cellWidth,
                  child: Container(
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: BorderRadius.circular(9999),
                    ),
                  ),
                ),
                Row(
                  children: List.generate(count, (idx) {
                    final item = items[idx];
                    final selected = idx == currentIndex;
                    final fg =
                        selected ? palette.onAccent : palette.textPrimary;
                    return Expanded(
                      child: Semantics(
                        selected: selected,
                        button: true,
                        label: '${item.label}, tab ${idx + 1} of $count',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9999),
                          onTap: () => onTap(idx),
                          child: SizedBox(
                            height: 56,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Icon(item.icon, size: 20, color: fg),
                                    if (item.badgeCount > 0)
                                      Positioned(
                                        right: -8,
                                        top: -4,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 4, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: palette.amber,
                                            borderRadius:
                                                BorderRadius.circular(9999),
                                          ),
                                          child: Text(
                                            item.badgeCount > 9
                                                ? '9+'
                                                : '${item.badgeCount}',
                            style: TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.w800,
                                              color: palette.onAccent,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: fg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
