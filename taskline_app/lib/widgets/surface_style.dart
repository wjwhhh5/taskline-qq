import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/task_models.dart';

/// Full-viewport backdrop supporting crisp Flat mode and FlClash-inspired Liquid Glass aurora mesh.
class TaskLineBackdrop extends StatelessWidget {
  final UiStyle style;
  final bool isDark;
  final Widget child;

  const TaskLineBackdrop({
    super.key,
    required this.style,
    required this.isDark,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (style == UiStyle.flat) {
      return ColoredBox(
        color: isDark ? const Color(0xFF12151C) : const Color(0xFFF6F7F9),
        child: child,
      );
    }

    // FlClash-inspired luminous ambient mesh canvas so frosted glass refracts real color depth
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? const [
                      Color(0xFF070B16),
                      Color(0xFF10172C),
                      Color(0xFF0A1B27),
                    ]
                  : const [
                      Color(0xFFEAF2FF),
                      Color(0xFFF4EFFF),
                      Color(0xFFE6F8F5),
                    ],
            ),
          ),
        ),
        Positioned(
          top: -90,
          left: -70,
          child: _AmbientOrb(
            size: 290,
            color: isDark
                ? const Color(0xFF2563EB).withValues(alpha: 0.30)
                : const Color(0xFF60A5FA).withValues(alpha: 0.34),
          ),
        ),
        Positioned(
          top: 170,
          right: -100,
          child: _AmbientOrb(
            size: 310,
            color: isDark
                ? const Color(0xFF7C3AED).withValues(alpha: 0.26)
                : const Color(0xFFA78BFA).withValues(alpha: 0.30),
          ),
        ),
        Positioned(
          bottom: -95,
          left: 30,
          child: _AmbientOrb(
            size: 280,
            color: isDark
                ? const Color(0xFF0D9488).withValues(alpha: 0.24)
                : const Color(0xFF2DD4BF).withValues(alpha: 0.28),
          ),
        ),
        child,
      ],
    );
  }
}

class _AmbientOrb extends StatelessWidget {
  final double size;
  final Color color;

  const _AmbientOrb({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color,
              color.withValues(alpha: 0.0),
            ],
          ),
        ),
      ),
    );
  }
}

/// Adaptive card/panel container that morphs cleanly between Swiss Flat and FlClash Liquid Glass.
class AdaptiveSurface extends StatelessWidget {
  final UiStyle style;
  final bool isDark;
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? accentTint;
  final double blurSigma;

  const AdaptiveSurface({
    super.key,
    required this.style,
    required this.isDark,
    required this.child,
    this.borderRadius = 16,
    this.padding,
    this.margin,
    this.accentTint,
    this.blurSigma = 18,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(
      style == UiStyle.liquidGlass ? borderRadius + 3 : borderRadius - 2,
    );

    if (style == UiStyle.flat) {
      return Container(
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          color: accentTint != null
              ? accentTint!.withValues(alpha: isDark ? 0.14 : 0.08)
              : (isDark ? const Color(0xFF181C26) : Colors.white),
          borderRadius: radius,
          border: Border.all(
            color: accentTint != null
                ? accentTint!.withValues(alpha: 0.30)
                : (isDark ? const Color(0xFF262C3B) : const Color(0xFFE5E9F0)),
            width: 1,
          ),
        ),
        child: child,
      );
    }

    // FlClash-inspired Liquid Glass: frosted blur + diagonal specular sheen + crisp white rim
    final topGlass = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.white.withValues(alpha: 0.74);
    final bottomGlass = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.white.withValues(alpha: 0.44);
    final rimColor = accentTint != null
        ? accentTint!.withValues(alpha: isDark ? 0.48 : 0.36)
        : (isDark
            ? Colors.white.withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.88));

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.06),
            blurRadius: 22,
            offset: const Offset(0, 8),
            spreadRadius: -4,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: accentTint != null
                    ? [
                        Color.alphaBlend(
                          accentTint!.withValues(alpha: isDark ? 0.20 : 0.14),
                          topGlass,
                        ),
                        Color.alphaBlend(
                          accentTint!.withValues(alpha: isDark ? 0.08 : 0.05),
                          bottomGlass,
                        ),
                      ]
                    : [topGlass, bottomGlass],
              ),
              border: Border.all(color: rimColor, width: 1.15),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// FlClash-inspired floating frosted glass pill navigation dock.
class LiquidGlassDock extends StatelessWidget {
  final int selectedIndex;
  final int unreadInboxCount;
  final bool settingsAlertDot;
  final bool isDark;
  final ValueChanged<int> onSelect;

  const LiquidGlassDock({
    super.key,
    required this.selectedIndex,
    required this.unreadInboxCount,
    required this.settingsAlertDot,
    required this.isDark,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final items = [
      (
        icon: Icons.view_timeline_outlined,
        activeIcon: Icons.view_timeline_rounded,
        label: '时间线',
        badge: 0,
        dot: false,
      ),
      (
        icon: Icons.notifications_active_outlined,
        activeIcon: Icons.notifications_active_rounded,
        label: '捕获池',
        badge: unreadInboxCount,
        dot: false,
      ),
      (
        icon: Icons.tune_outlined,
        activeIcon: Icons.tune_rounded,
        label: '设置',
        badge: 0,
        dot: settingsAlertDot,
      ),
    ];

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Container(
          height: 64,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.40 : 0.10),
                blurRadius: 28,
                offset: const Offset(0, 10),
                spreadRadius: -4,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(32),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? [
                            Colors.white.withValues(alpha: 0.16),
                            Colors.white.withValues(alpha: 0.07),
                          ]
                        : [
                            Colors.white.withValues(alpha: 0.80),
                            Colors.white.withValues(alpha: 0.56),
                          ],
                  ),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.24)
                        : Colors.white.withValues(alpha: 0.92),
                    width: 1.2,
                  ),
                ),
                child: Row(
                  children: List.generate(items.length, (i) {
                    final item = items[i];
                    final active = selectedIndex == i;
                    final fg = active
                        ? primary
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.72)
                            : const Color(0xFF475569));
                    return Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onSelect(i),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(26),
                            gradient: active
                                ? LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: isDark
                                        ? [
                                            primary.withValues(alpha: 0.34),
                                            primary.withValues(alpha: 0.16),
                                          ]
                                        : [
                                            Colors.white.withValues(alpha: 0.92),
                                            primary.withValues(alpha: 0.14),
                                          ],
                                  )
                                : null,
                            border: active
                                ? Border.all(
                                    color: isDark
                                        ? primary.withValues(alpha: 0.45)
                                        : Colors.white.withValues(alpha: 0.95),
                                    width: 1,
                                  )
                                : null,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Badge(
                                isLabelVisible: item.badge > 0 || item.dot,
                                label: item.badge > 0
                                    ? Text('${item.badge}')
                                    : null,
                                child: Icon(
                                  active ? item.activeIcon : item.icon,
                                  size: 22,
                                  color: fg,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: fg,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Visual side-by-side picker card letting users choose Flat vs FlClash Liquid Glass at a glance.
class UiStylePicker extends StatelessWidget {
  final UiStyle current;
  final bool isDark;
  final ValueChanged<UiStyle> onChanged;

  const UiStylePicker({
    super.key,
    required this.current,
    required this.isDark,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Row(
      children: [
        Expanded(
          child: _StyleOptionTile(
            title: '扁平化',
            subtitle: '极简纯色 · 清晰利落',
            selected: current == UiStyle.flat,
            primary: primary,
            isDark: isDark,
            preview: _buildFlatMiniPreview(),
            onTap: () => onChanged(UiStyle.flat),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StyleOptionTile(
            title: '液态玻璃',
            subtitle: 'FlClash 风格 · 通透光感',
            selected: current == UiStyle.liquidGlass,
            primary: primary,
            isDark: isDark,
            preview: _buildGlassMiniPreview(),
            onTap: () => onChanged(UiStyle.liquidGlass),
          ),
        ),
      ],
    );
  }

  Widget _buildFlatMiniPreview() {
    return Container(
      height: 54,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF12151C) : const Color(0xFFF3F5F8),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            height: 18,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1F2430) : Colors.white,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: isDark ? const Color(0xFF333B4D) : const Color(0xFFDCE2EB),
              ),
            ),
          ),
          Row(
            children: [
              Container(
                width: 28,
                height: 12,
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Container(
                  height: 12,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1F2430) : Colors.white,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF333B4D)
                          : const Color(0xFFDCE2EB),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGlassMiniPreview() {
    return Container(
      height: 54,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF172554), Color(0xFF3B0764), Color(0xFF115E59)]
              : const [Color(0xFFBAE6FD), Color(0xFFDDD6FE), Color(0xFF99F6E4)],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            height: 18,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: isDark ? 0.16 : 0.65),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.35 : 0.90),
              ),
            ),
          ),
          Container(
            height: 13,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: isDark ? 0.22 : 0.78),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.4 : 0.95),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StyleOptionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final Color primary;
  final bool isDark;
  final Widget preview;
  final VoidCallback onTap;

  const _StyleOptionTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.primary,
    required this.isDark,
    required this.preview,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: selected
              ? primary.withValues(alpha: isDark ? 0.18 : 0.08)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.black.withValues(alpha: 0.025)),
          border: Border.all(
            color: selected
                ? primary
                : (isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : const Color(0xFFE2E8F0)),
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            preview,
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? primary : null,
                  ),
                ),
                const Spacer(),
                if (selected)
                  Icon(Icons.check_circle_rounded, size: 16, color: primary),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 10.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
