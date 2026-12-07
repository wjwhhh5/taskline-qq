import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../models/task_models.dart';

/// Manages the compiled Impeller GLSL optical refraction Liquid Glass shader.
class LiquidGlassShader {
  static ui.FragmentProgram? _program;
  static bool _attempted = false;

  static ui.FragmentProgram? get program => _program;

  static bool get isSupported =>
      ui.ImageFilter.isShaderFilterSupported && _program != null;

  static Future<void> ensureLoaded() async {
    if (_attempted) return;
    _attempted = true;
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    try {
      _program =
          await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    } catch (_) {
      _program = null;
    }
  }
}

/// Real GPU optical-refraction Liquid Glass backdrop widget (Impeller GLSL shader with exact live screen-rect tracking).
class LiquidGlassLens extends StatelessWidget {
  final double borderRadius;
  final bool isDark;
  final double bevelDp;
  final double refractionDp;
  final double dispersionDp;
  final Color? accentTint;
  final EdgeInsetsGeometry? padding;
  final Widget child;

  const LiquidGlassLens({
    super.key,
    required this.borderRadius,
    required this.isDark,
    this.bevelDp = 18,
    this.refractionDp = 18,
    this.dispersionDp = 3.0,
    this.accentTint,
    this.padding,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final radius = BorderRadius.circular(borderRadius);
    final usingGpuShader = LiquidGlassShader.isSupported;

    final Color? subtleOverlay = accentTint != null
        ? accentTint!.withValues(alpha: isDark ? 0.13 : 0.08)
        : (usingGpuShader
            ? null
            : (isDark
                ? Colors.white.withValues(alpha: 0.04)
                : Colors.white.withValues(alpha: 0.12)));

    return ClipRRect(
      borderRadius: radius,
      child: _LiquidGlassBackdrop(
        dpr: dpr,
        borderRadius: borderRadius,
        bevelDp: bevelDp,
        refractionDp: refractionDp,
        dispersionDp: dispersionDp,
        isDark: isDark,
        child: CustomPaint(
          foregroundPainter: _LiquidGlassRimPainter(
            radius: borderRadius,
            isDark: isDark,
            accentTint: accentTint,
          ),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: radius,
              color: subtleOverlay,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _LiquidGlassBackdrop extends SingleChildRenderObjectWidget {
  final double dpr;
  final double borderRadius;
  final double bevelDp;
  final double refractionDp;
  final double dispersionDp;
  final bool isDark;

  const _LiquidGlassBackdrop({
    required this.dpr,
    required this.borderRadius,
    required this.bevelDp,
    required this.refractionDp,
    required this.dispersionDp,
    required this.isDark,
    super.child,
  });

  @override
  _RenderLiquidGlassBackdrop createRenderObject(BuildContext context) {
    return _RenderLiquidGlassBackdrop(
      dpr,
      borderRadius,
      bevelDp,
      refractionDp,
      dispersionDp,
      isDark,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLiquidGlassBackdrop renderObject,
  ) {
    renderObject
      ..dpr = dpr
      ..borderRadius = borderRadius
      ..bevelDp = bevelDp
      ..refractionDp = refractionDp
      ..dispersionDp = dispersionDp
      ..isDark = isDark;
  }
}

class _RenderLiquidGlassBackdrop extends RenderProxyBox {
  _RenderLiquidGlassBackdrop(
    this._dpr,
    this._borderRadius,
    this._bevelDp,
    this._refractionDp,
    this._dispersionDp,
    this._isDark,
  );

  double _dpr;
  double _borderRadius;
  double _bevelDp;
  double _refractionDp;
  double _dispersionDp;
  bool _isDark;
  ui.FragmentShader? _shader;

  set dpr(double v) {
    if (_dpr != v) {
      _dpr = v;
      markNeedsPaint();
    }
  }

  set borderRadius(double v) {
    if (_borderRadius != v) {
      _borderRadius = v;
      markNeedsPaint();
    }
  }

  set bevelDp(double v) {
    if (_bevelDp != v) {
      _bevelDp = v;
      markNeedsPaint();
    }
  }

  set refractionDp(double v) {
    if (_refractionDp != v) {
      _refractionDp = v;
      markNeedsPaint();
    }
  }

  set dispersionDp(double v) {
    if (_dispersionDp != v) {
      _dispersionDp = v;
      markNeedsPaint();
    }
  }

  set isDark(bool v) {
    if (_isDark != v) {
      _isDark = v;
      markNeedsPaint();
    }
  }

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) {
      layer = null;
      return;
    }

    final program = LiquidGlassShader.program;
    final ui.ImageFilter effectiveFilter;
    if (ui.ImageFilter.isShaderFilterSupported && program != null) {
      final globalOrigin =
          MatrixUtils.transformPoint(getTransformTo(null), Offset.zero);
      _shader?.dispose();
      _shader = program.fragmentShader()
        ..setFloat(2, globalOrigin.dx * _dpr)
        ..setFloat(3, globalOrigin.dy * _dpr)
        ..setFloat(4, size.width * _dpr)
        ..setFloat(5, size.height * _dpr)
        ..setFloat(6, _borderRadius * _dpr)
        ..setFloat(7, _bevelDp * _dpr)
        ..setFloat(8, _refractionDp * _dpr)
        ..setFloat(9, _isDark ? 1.0 : 0.0)
        ..setFloat(10, _dispersionDp * _dpr);
      effectiveFilter = ui.ImageFilter.shader(_shader!);
    } else {
      effectiveFilter = ui.ImageFilter.blur(sigmaX: 2.8, sigmaY: 2.8);
    }

    layer ??= BackdropFilterLayer();
    layer!.filter = effectiveFilter;
    layer!.blendMode = BlendMode.srcOver;
    context.pushLayer(layer!, super.paint, offset);
  }
}

/// Full-viewport backdrop supporting crisp Flat mode and vivid optical-refraction Liquid Glass canvas.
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

    // Crisp luminous prism-wave canvas so optical edge refraction & lens bending are immediately visible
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
                      Color(0xFF040916),
                      Color(0xFF0C1A3E),
                      Color(0xFF052030),
                    ]
                  : const [
                      Color(0xFFD2E9FF),
                      Color(0xFFE6D8FF),
                      Color(0xFFC8F5EC),
                    ],
            ),
          ),
        ),
        Positioned(
          top: -65,
          left: -55,
          child: _AmbientOrb(
            size: 330,
            color: isDark
                ? const Color(0xFF3B82F6).withValues(alpha: 0.48)
                : const Color(0xFF38BDF8).withValues(alpha: 0.56),
          ),
        ),
        Positioned(
          top: 140,
          right: -75,
          child: _AmbientOrb(
            size: 350,
            color: isDark
                ? const Color(0xFF8B5CF6).withValues(alpha: 0.44)
                : const Color(0xFFA78BFA).withValues(alpha: 0.52),
          ),
        ),
        Positioned(
          top: 380,
          left: -65,
          child: _AmbientOrb(
            size: 290,
            color: isDark
                ? const Color(0xFF06B6D4).withValues(alpha: 0.34)
                : const Color(0xFF60A5FA).withValues(alpha: 0.42),
          ),
        ),
        Positioned(
          bottom: -75,
          right: -15,
          child: _AmbientOrb(
            size: 340,
            color: isDark
                ? const Color(0xFF14B8A6).withValues(alpha: 0.42)
                : const Color(0xFF2DD4BF).withValues(alpha: 0.52),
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

/// Paints a razor-sharp dual-corner optical specular rim (bright incident top-left + caustic bottom-right).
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

    final bottomGlow = accentTint != null
        ? accentTint!.withValues(alpha: isDark ? 0.60 : 0.52)
        : (isDark
            ? const Color(0xFF7DD3FC).withValues(alpha: 0.48)
            : Colors.white.withValues(alpha: 0.88));

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.28, 0.72, 1.0],
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.68),
                Colors.white.withValues(alpha: 0.09),
                Colors.white.withValues(alpha: 0.08),
                bottomGlow,
              ]
            : [
                Colors.white.withValues(alpha: 0.98),
                Colors.white.withValues(alpha: 0.22),
                const Color(0xFF38BDF8).withValues(alpha: 0.22),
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

/// Adaptive card/panel container that morphs cleanly between Swiss Flat and real GPU Optical Liquid Glass.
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
        style == UiStyle.liquidGlass ? borderRadius + 5 : borderRadius - 2;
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

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.34)
                : const Color(0xFF0F2A6B).withValues(alpha: 0.10),
            blurRadius: 22,
            offset: const Offset(0, 9),
            spreadRadius: -5,
          ),
        ],
      ),
      child: LiquidGlassLens(
        borderRadius: effectiveRadius,
        isDark: isDark,
        bevelDp: 17,
        refractionDp: 15,
        dispersionDp: 2.4,
        accentTint: accentTint,
        padding: padding,
        child: child,
      ),
    );
  }
}

/// Real GPU optical-refraction floating Liquid Glass capsule dock (FlClash / iOS 26 style).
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
                    ? Colors.black.withValues(alpha: 0.48)
                    : const Color(0xFF0F2A6B).withValues(alpha: 0.16),
                blurRadius: 30,
                offset: const Offset(0, 12),
                spreadRadius: -5,
              ),
            ],
          ),
          child: LiquidGlassLens(
            borderRadius: 32,
            isDark: isDark,
            bevelDp: 22,
            refractionDp: 22,
            dispersionDp: 3.4,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: List.generate(items.length, (i) {
                final item = items[i];
                final active = selectedIndex == i;
                final fg = active
                    ? primary
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.84)
                        : const Color(0xFF1E293B));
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
                                        Colors.white.withValues(alpha: 0.24),
                                        primary.withValues(alpha: 0.18),
                                        const Color(0xFF38BDF8)
                                            .withValues(alpha: 0.14),
                                      ]
                                    : [
                                        Colors.white.withValues(alpha: 0.56),
                                        Colors.white.withValues(alpha: 0.16),
                                        primary.withValues(alpha: 0.14),
                                      ],
                              )
                            : null,
                        border: active
                            ? Border.all(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.42)
                                    : Colors.white.withValues(alpha: 0.92),
                                width: 1.1,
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
                              fontWeight:
                                  active ? FontWeight.w700 : FontWeight.w500,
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
    );
  }
}

/// Visual side-by-side picker card letting users choose Flat vs Real Liquid Glass at a glance.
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
            subtitle: '透镜折射 · 晶透水光',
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
                  Colors.white.withValues(alpha: isDark ? 0.16 : 0.24),
                  Colors.white.withValues(alpha: isDark ? 0.02 : 0.05),
                ],
              ),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.55 : 0.94),
                width: 1.2,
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
                  Colors.white.withValues(alpha: isDark ? 0.20 : 0.28),
                  Colors.white.withValues(alpha: isDark ? 0.03 : 0.08),
                ],
              ),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.60 : 0.96),
                width: 1.2,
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
              ? primary.withValues(alpha: isDark ? 0.18 : 0.09)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.03)
                  : Colors.white.withValues(alpha: 0.14)),
          border: Border.all(
            color: selected
                ? primary
                : (isDark
                    ? Colors.white.withValues(alpha: 0.18)
                    : Colors.white.withValues(alpha: 0.68)),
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
