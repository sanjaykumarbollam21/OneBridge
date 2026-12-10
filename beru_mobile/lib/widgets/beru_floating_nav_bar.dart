import 'package:material_ui/material_ui.dart';
import 'package:beru_mobile/theme/beru_theme.dart';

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

/// Detached floating stadium pill navigation bar per UX_SPEC.md Section 5.
class BeruFloatingNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<BeruNavItem> items;

  const BeruFloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
  });

  static double totalBottomPadding(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return 64.0 + 12.0 + bottomInset + 16.0;
  }

  @override
  Widget build(BuildContext context) {
    // Keyboard avoidance: hide immediately when virtual keyboard opens
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }

    final palette = BeruPalette.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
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
              color: Colors.black.withValues(alpha: 0.40),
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
