import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/task_models.dart';

/// Full-viewport backdrop supporting crisp Flat mode and luminous Liquid Glass aurora refraction canvas.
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

    // Vivid yet clean luminous light-refraction canvas so crystal-clear Liquid Glass pops unmistakably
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
                      Color(0xFF050A18),
                      Color(0xFF0F1B3D),
                      Color(0xFF062130),
                    ]
                  : const [
                      Color(0xFFD7EBFF),
                      Color(0xFFE7DCFF),
                      Color(0xFFCFF6EE),
                    ],
            ),
          ),
        ),
        Positioned(
          top: -70,
          left: -60,
          child: _AmbientOrb(
            size: 320,
            color: isDark
                ? const Color(0xFF3B82F6).withValues(alpha: 0.44)
                : const Color(0xFF38BDF8).withValues(alpha: 0.50),
          ),
        ),
        Positioned(
          top: 150,
          right: -85,
          child: _AmbientOrb(
            size: 340,
            color: isDark
                ? const Color(0xFF8B5CF6).withValues(alpha: 0.40)
                : const Color(0xFFA78BFA).withValues(alpha: 0.46),
          ),
        ),
        Positioned(
          top: 390,
          left: -70,
          child: _AmbientOrb(
            size: 270,
            color: isDark
                ? const Color(0xFF06B6D4).withValues(alpha: 0.30)
                : const Color(0xFF60A5FA).withValues(alpha: 0.36),
          ),
        ),
        Positioned(
          bottom: -80,
          right: -20,
          child: _AmbientOrb(
            size: 330,
            color: isDark
                ? const Color(0xFF14B8A6).withValues(alpha: 0.38)
                : const Color(0xFF2DD4BF).withValues(alpha: 0.46),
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

/// Paints a directional liquid-lens specular rim (bright top-left catchlight + sheer mid-edge + subtle caustic bottom-right glow)
/// plus a delicate curved top meniscus sheen, giving crystal Liquid Glass optical depth instead of flat frosted fog.
class _LiquidGlassRimPainter extends CustomPainter {
  final double radius;
  final bool isDark;
  final Color? accentTint;

  const _LiquidGlassRimPainter({
    required this.radius,
    required this.isDark,
    this.accentTint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.75),
      Radius.circular(radius),
    );

    // 1. Soft curved top specular sheen (meniscus catchlight across top ~34%)
    final sheenRect = Rect.fromLTWH(
      rect.left + 1,
      rect.top + 1,
      rect.width - 2,
      (rect.height * 0.38).clamp(14.0, 56.0),
    );
    final sheenPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.16),
                Colors.white.withValues(alpha: 0.0),
              ]
            : [
                Colors.white.withValues(alpha: 0.52),
                Colors.white.withValues(alpha: 0.0),
              ],
      ).createShader(sheenRect);

    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(sheenRect, sheenPaint);
    canvas.restore();

    // 2. Directional optical refraction rim stroke
    final bottomGlow = accentTint != null
        ? accentTint!.withValues(alpha: isDark ? 0.55 : 0.45)
        : (isDark
            ? const Color(0xFF7DD3FC).withValues(alpha: 0.34)
            : const Color(0xFF38BDF8).withValues(alpha: 0.36));

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.35, 0.68, 1.0],
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.54),
                Colors.white.withValues(alpha: 0.10),
                Colors.white.withValues(alpha: 0.07),
                bottomGlow,
              ]
            : [
                Colors.white.withValues(alpha: 0.98),
                Colors.white.withValues(alpha: 0.34),
                Colors.white.withValues(alpha: 0.24),
                bottomGlow,
              ],
      ).createShader(rect);

    canvas.drawRRect(rrect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassRimPainter oldDelegate) {
    return oldDelegate.radius != radius ||
        oldDelegate.isDark != isDark ||
        oldDelegate.accentTint != accentTint;
  }
}

/// Adaptive card/panel container that morphs cleanly between Swiss Flat and Crystal Liquid Glass.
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
    this.blurSigma = 10,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveRadius =
        style == UiStyle.liquidGlass ? borderRadius + 4 : borderRadius - 2;
    final radius = BorderRadius.circular(effectiveRadius);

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

    // Crystal Liquid Glass: ultra-translucent water-lens fill + light optical blur + specular refraction rim
    final topGlass = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.white.withValues(alpha: 0.36);
    final midGlass = isDark
        ? Colors.white.withValues(alpha: 0.025)
        : Colors.white.withValues(alpha: 0.11);
    final bottomGlass = isDark
        ? const Color(0xFF7DD3FC).withValues(alpha: 0.075)
        : Colors.white.withValues(alpha: 0.25);

    final fillColors = accentTint != null
        ? [
            Color.alphaBlend(
              accentTint!.withValues(alpha: isDark ? 0.18 : 0.12),
              topGlass,
            ),
            Color.alphaBlend(
              accentTint!.withValues(alpha: isDark ? 0.06 : 0.04),
              midGlass,
            ),
            Color.alphaBlend(
              accentTint!.withValues(alpha: isDark ? 0.12 : 0.08),
              bottomGlass,
            ),
          ]
        : [topGlass, midGlass, bottomGlass];

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.30)
                : const Color(0xFF1E3A8A).withValues(alpha: 0.07),
            blurRadius: 20,
            offset: const Offset(0, 8),
            spreadRadius: -4,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: CustomPaint(
            foregroundPainter: _LiquidGlassRimPainter(
              radius: effectiveRadius,
              isDark: isDark,
              accentTint: accentTint,
            ),
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  stops: const [0.0, 0.48, 1.0],
                  colors: fillColors,
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Crystal-clear FlClash / iOS 26 inspired floating Liquid Glass capsule navigation dock.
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
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
        child: Container(
          height: 64,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            boxShadow: [
              BoxShadow(
                color: isDark
                    ? Colors.black.withValues(alpha: 0.42)
                    : const Color(0xFF1E3A8A).withValues(alpha: 0.12),
                blurRadius: 28,
                offset: const Offset(0, 10),
                spreadRadius: -5,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 11, sigmaY: 11),
              child: CustomPaint(
                foregroundPainter: _LiquidGlassRimPainter(
                  radius: 32,
                  isDark: isDark,
                ),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(32),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      stops: const [0.0, 0.5, 1.0],
                      colors: isDark
                          ? [
                              Colors.white.withValues(alpha: 0.11),
                              Colors.white.withValues(alpha: 0.025),
                              const Color(0xFF7DD3FC).withValues(alpha: 0.08),
                            ]
                          : [
                              Colors.white.withValues(alpha: 0.34),
                              Colors.white.withValues(alpha: 0.10),
                              Colors.white.withValues(alpha: 0.24),
                            ],
                    ),
                  ),
                  child: Row(
                    children: List.generate(items.length, (i) {
                      final item = items[i];
                      final active = selectedIndex == i;
                      final fg = active
                          ? primary
                          : (isDark
                              ? Colors.white.withValues(alpha: 0.78)
                              : const Color(0xFF334155));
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
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: isDark
                                          ? [
                                              Colors.white
                                                  .withValues(alpha: 0.22),
                                              primary.withValues(alpha: 0.22),
                                              const Color(0xFF38BDF8)
                                                  .withValues(alpha: 0.14),
                                            ]
                                          : [
                                              Colors.white
                                                  .withValues(alpha: 0.68),
                                              Colors.white
                                                  .withValues(alpha: 0.26),
                                              primary.withValues(alpha: 0.16),
                                            ],
                                    )
                                  : null,
                              border: active
                                  ? Border.all(
                                      color: isDark
                                          ? Colors.white
                                              .withValues(alpha: 0.36)
                                          : Colors.white
                                              .withValues(alpha: 0.92),
                                      width: 1.1,
                                    )
                                  : null,
                              boxShadow: active
                                  ? [
                                      BoxShadow(
                                        color: primary.withValues(
                                            alpha: isDark ? 0.22 : 0.12),
                                        blurRadius: 12,
                                        offset: const Offset(0, 3),
                                      ),
                                    ]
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
      ),
    );
  }
}

/// Visual side-by-side picker card letting users choose Flat vs Crystal Liquid Glass at a glance.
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
            subtitle: '高通透水光 · 折射高光边',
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
                color:
                    isDark ? const Color(0xFF333B4D) : const Color(0xFFDCE2EB),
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
              ? const [Color(0xFF1E3A8A), Color(0xFF581C87), Color(0xFF0F766E)]
              : const [Color(0xFF7DD3FC), Color(0xFFC4B5FD), Color(0xFF5EEAD4)],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            height: 18,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: isDark ? 0.22 : 0.42),
                  Colors.white.withValues(alpha: isDark ? 0.04 : 0.14),
                ],
              ),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.45 : 0.92),
                width: 1.1,
              ),
            ),
          ),
          Container(
            height: 13,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: isDark ? 0.24 : 0.48),
                  Colors.white.withValues(alpha: isDark ? 0.06 : 0.18),
                ],
              ),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.48 : 0.96),
                width: 1.1,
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
                  : Colors.white.withValues(alpha: 0.20)),
          border: Border.all(
            color: selected
                ? primary
                : (isDark
                    ? Colors.white.withValues(alpha: 0.16)
                    : Colors.white.withValues(alpha: 0.65)),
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
