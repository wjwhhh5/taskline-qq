import 'package:flutter/material.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:prism_ui/measure.dart' as prism;
import 'package:prism_ui/navigation_dock.dart' as prism;
import 'package:prism_ui/theme_data.dart' as prism;

import '../models/task_models.dart';
import '../models/glass_settings.dart';

class GlassColors {
  final bool isDark;

  const GlassColors(this.isDark);

  Color accentInk(Color color) => Color.lerp(
    color,
    isDark ? Colors.white : Colors.black,
    isDark ? .55 : .35,
  )!;

  Color get canvas =>
      isDark ? const Color(0xFF15171D) : const Color(0xFFEEEFF3);
  Color get panel => isDark ? const Color(0xFF262A33) : const Color(0xFFFAFBFD);
  Color get chrome =>
      isDark ? const Color(0x58373C46) : const Color(0x47FAFBFD);
  Color get control =>
      isDark ? const Color(0xFF353A44) : const Color(0xFFF0F1F5);
  Color get border =>
      isDark ? const Color(0x29FFFFFF) : const Color(0x1F27374A);
  Color get rim => isDark ? const Color(0x29FFFFFF) : const Color(0xCFFFFFFF);
  Color get shadow =>
      isDark ? const Color(0x40000000) : const Color(0x2426354C);

  BottomSheetThemeData get sheetTheme => BottomSheetThemeData(
    modalBackgroundColor: isDark ? control : panel,
    surfaceTintColor: Colors.transparent,
    shape: const RoundedSuperellipseBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
  );
}

/// The navigator and its overlay must share the same backdrop capture.
class TaskLineGlassHost extends StatelessWidget {
  const TaskLineGlassHost({
    super.key,
    required this.enabled,
    required this.child,
  });

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return prism.Theme(
      data: prism.ThemeData(
        colorScheme: prism.ColorScheme.fromSeed(
          seedColor: theme.colorScheme.primary,
          brightness: theme.brightness,
        ),
      ),
      child: prism.MeasureScope(
        measure: prism.Measure.of(
          context,
          MediaQuery.textScalerOf(context).scale(1),
        ),
        child: prism.LiquidGlassScope(
          enabled: enabled,
          child: prism.LiquidGlassHost(
            enabled: enabled,
            child: Theme(
              data: enabled
                  ? theme.copyWith(
                      filledButtonTheme: FilledButtonThemeData(
                        style: _actionStyle(theme, primary: true),
                      ),
                      outlinedButtonTheme: OutlinedButtonThemeData(
                        style: _actionStyle(theme, primary: false),
                      ),
                    )
                  : theme,
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  // Keep Material focus, semantics and hit targets; Prism paints the surface.
  ButtonStyle _actionStyle(ThemeData theme, {required bool primary}) {
    final scheme = theme.colorScheme;
    return ButtonStyle(
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      elevation: const WidgetStatePropertyAll(0),
      side: const WidgetStatePropertyAll(BorderSide.none),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? scheme.onSurface.withValues(alpha: .42)
            : primary
            ? scheme.onPrimary
            : scheme.onSurface,
      ),
      backgroundBuilder: (context, states, child) {
        final disabled = states.contains(WidgetState.disabled);
        final dark = theme.brightness == Brightness.dark;
        return prism.LiquidGlass(
          style: GlassSettingsScope.of(context).style(
            GlassTarget.action,
            dark,
            actionColor: primary && !disabled ? scheme.primary : null,
          ),
          pressed: !disabled && states.contains(WidgetState.pressed),
          child: child,
        );
      },
    );
  }
}

class TaskLineBackdrop extends StatelessWidget {
  const TaskLineBackdrop({
    super.key,
    required this.style,
    required this.isDark,
    required this.child,
    this.wallpaper = false,
  });

  final UiStyle style;
  final bool isDark;
  final Widget child;
  final bool wallpaper;

  @override
  Widget build(BuildContext context) {
    if (wallpaper && style == UiStyle.liquidGlass) {
      return Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: Image.asset(
              isDark
                  ? 'assets/images/glass-wallpaper.jpg'
                  : 'assets/images/glass-wallpaper-light.jpg',
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              color: isDark ? const Color(0x79071021) : null,
              colorBlendMode: BlendMode.srcOver,
            ),
          ),
          child,
        ],
      );
    }
    return ColoredBox(
      color: style == UiStyle.liquidGlass
          ? GlassColors(isDark).canvas
          : (isDark ? const Color(0xFF12151C) : const Color(0xFFF6F7F9)),
      child: child,
    );
  }
}

class GlassSettingsScope extends InheritedWidget {
  const GlassSettingsScope({
    super.key,
    required this.settings,
    required super.child,
  });

  final GlassSettings settings;

  static GlassSettings of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<GlassSettingsScope>()
          ?.settings ??
      const GlassSettings();

  @override
  bool updateShouldNotify(GlassSettingsScope oldWidget) =>
      settings != oldWidget.settings;
}

extension GlassRendering on GlassSettings {
  prism.LiquidGlassStyle style(
    GlassTarget target,
    bool dark, {
    Color? accent,
    Color? actionColor,
  }) {
    final base = dark ? const Color(0xFF142239) : const Color(0xFFFAFCFF);
    final tint = target == GlassTarget.action
        ? GlassColors(dark).chrome
        : Color.lerp(base, accent ?? base, .22)!;
    double read(GlassParameter p) => value(target, dark, p);
    return prism.LiquidGlassStyle(
      tint: actionColor == null
          ? tint.withValues(alpha: read(GlassParameter.opacity))
          : actionColor.withValues(
              alpha: .75 + .24 * read(GlassParameter.opacity),
            ),
      blur: read(GlassParameter.blur),
      refraction: read(GlassParameter.refraction),
      bevel: read(GlassParameter.bevel),
      saturation: read(GlassParameter.saturation),
      rim: read(GlassParameter.rim),
      rimWidth: read(GlassParameter.rimWidth),
      rimTail: read(GlassParameter.rimTail),
      hairline: read(GlassParameter.hairline),
      brightness: read(GlassParameter.brightness),
      contrast: read(GlassParameter.contrast),
      dispersion: read(GlassParameter.dispersion),
      haze: read(GlassParameter.haze),
      hazeBlur: read(GlassParameter.hazeBlur),
      rimBlur: read(GlassParameter.rimBlur),
      rimFocus: read(GlassParameter.rimFocus),
      rimAdded: read(GlassParameter.rimAdded),
      endShade: read(GlassParameter.endShade),
    );
  }
}

class TaskLineGlassPane extends StatelessWidget {
  const TaskLineGlassPane({
    super.key,
    required this.child,
    required this.radius,
    this.accent,
    this.modal = false,
  });
  final Widget child;
  final BorderRadius radius;
  final Color? accent;
  final bool modal;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return prism.LiquidGlass(
      borderRadius: radius,
      style: GlassSettingsScope.of(context).style(
        modal ? GlassTarget.modal : GlassTarget.panel,
        dark,
        accent: accent,
      ),
      shadows: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? .12 : .06),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
      child: child,
    );
  }
}

class AdaptiveSurface extends StatelessWidget {
  final UiStyle style;
  final bool isDark;
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? accentTint;

  const AdaptiveSurface({
    super.key,
    required this.style,
    required this.isDark,
    required this.child,
    this.borderRadius = 16,
    this.padding,
    this.margin,
    this.accentTint,
  });

  @override
  Widget build(BuildContext context) {
    if (style == UiStyle.liquidGlass) {
      return Padding(
        padding: margin ?? EdgeInsets.zero,
        child: TaskLineGlassPane(
          radius: BorderRadius.circular(borderRadius + 3),
          accent: accentTint,
          child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
        ),
      );
    }
    return Card.filled(
      margin: margin ?? EdgeInsets.zero,
      semanticContainer: false,
      clipBehavior: Clip.antiAlias,
      color: accentTint == null
          ? null
          : Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
    );
  }
}

class LiquidGlassDock extends StatelessWidget {
  final int selectedIndex;
  final int unreadInboxCount;
  final bool settingsAlertDot;
  final ValueChanged<int> onSelect;

  const LiquidGlassDock({
    super.key,
    required this.selectedIndex,
    required this.unreadInboxCount,
    required this.settingsAlertDot,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return prism.NavigationDock(
      selectedIndex: selectedIndex,
      onSelected: onSelect,
      destinations: [
        const prism.NavigationDockDestination(
          glyph: prism.Glyph([
            prism.GlyphBox(3, 3, 21, 21, 4),
            prism.GlyphPath(
              'M7 8h10 M7 12h7 M7 16h4',
              role: prism.GlyphRole.detail,
            ),
          ]),
          label: '时间线',
        ),
        prism.NavigationDockDestination(
          glyph: const prism.Glyph([
            prism.GlyphPath('M4 9l3-5h10l3 5v10H4z'),
            prism.GlyphPath(
              'M4 11h5l1 3h4l1-3h5',
              role: prism.GlyphRole.detail,
            ),
          ]),
          label: unreadInboxCount == 0 ? '捕获池' : '捕获池 ($unreadInboxCount)',
        ),
        prism.NavigationDockDestination(
          glyph: prism.Glyph([
            const prism.GlyphPath(
              'M3 7h8 M15 7h6 M3 17h3 M10 17h11',
              role: prism.GlyphRole.line,
            ),
            const prism.GlyphCircle(13, 7, 2),
            const prism.GlyphCircle(8, 17, 2),
            if (settingsAlertDot)
              const prism.GlyphCircle(21, 3, 2, solid: true),
          ]),
          label: '设置',
        ),
      ],
    );
  }
}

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
    if (current == UiStyle.flat) {
      return SizedBox(
        width: double.infinity,
        child: SegmentedButton<UiStyle>(
          segments: const [
            ButtonSegment(
              value: UiStyle.flat,
              icon: Icon(Icons.dashboard_outlined),
              label: Text('扁平化'),
            ),
            ButtonSegment(
              value: UiStyle.liquidGlass,
              icon: Icon(Icons.blur_on),
              label: Text('液态玻璃'),
            ),
          ],
          selected: {current},
          onSelectionChanged: (value) => onChanged(value.single),
        ),
      );
    }
    return GlassChoiceBar<UiStyle>(
      options: const [(UiStyle.flat, '扁平化'), (UiStyle.liquidGlass, '液态玻璃')],
      selected: current,
      onChanged: onChanged,
    );
  }
}

class GlassChoiceBar<T> extends StatelessWidget {
  const GlassChoiceBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, constraints) {
        const gap = 6.0;
        const spacing = ButtonStyle(
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          ),
        );
        final columns =
            (constraints.maxWidth /
                    (88 * MediaQuery.textScalerOf(ctx).scale(1)))
                .floor()
                .clamp(1, options.length);
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: 2,
          children: [
            for (final (value, label) in options)
              SizedBox(
                width: width,
                child: Semantics(
                  selected: selected == value,
                  child: selected == value
                      ? FilledButton(
                          style: spacing,
                          onPressed: () => onChanged(value),
                          child: Text(label, textAlign: TextAlign.center),
                        )
                      : OutlinedButton(
                          style: spacing,
                          onPressed: () => onChanged(value),
                          child: Text(label, textAlign: TextAlign.center),
                        ),
                ),
              ),
          ],
        );
      },
    );
  }
}
