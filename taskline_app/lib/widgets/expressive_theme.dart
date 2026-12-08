import 'package:flutter/material.dart';

ThemeData expressiveMobileTheme(Brightness brightness) {
  final colors = ColorScheme.fromSeed(
    seedColor: const Color(0xFF3861CE),
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.expressive,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: colors);
  final text = ThemeData.localize(base, base.typography.englishLike).textTheme;
  final actionShape = WidgetStateProperty.resolveWith<OutlinedBorder>((states) {
    final pressed = states.contains(WidgetState.pressed);
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(pressed ? 10 : 24),
    );
  });
  final button = ButtonStyle(
    shape: actionShape,
    textStyle: WidgetStatePropertyAll(
      text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    minimumSize: const WidgetStatePropertyAll(Size(48, 44)),
  );

  return base.copyWith(
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarThemeData(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      centerTitle: false,
      toolbarHeight: 72,
      titleTextStyle: text.headlineMedium?.copyWith(
        fontSize: 28,
        height: 1.2,
        color: colors.onSurface,
        fontWeight: FontWeight.w800,
      ),
    ),
    textTheme: base.textTheme.copyWith(
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
    ),
    filledButtonTheme: FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(style: button),
    cardTheme: CardThemeData(
      color: colors.surfaceContainer,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      elevation: 0,
      backgroundColor: colors.surfaceContainer,
      indicatorColor: colors.secondaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelMedium?.copyWith(
          color: states.contains(WidgetState.selected)
              ? colors.onSurface
              : colors.onSurfaceVariant,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w500,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: colors.primary,
      foregroundColor: colors.onPrimary,
      extendedTextStyle: text.titleSmall?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
      extendedSizeConstraints: const BoxConstraints(minHeight: 56),
      extendedPadding: const EdgeInsets.symmetric(horizontal: 22),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}

class ExpressiveFilterButton extends StatelessWidget {
  const ExpressiveFilterButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.first = false,
    this.last = false,
  });
  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = ButtonStyle(
      animationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      shape: WidgetStateProperty.resolveWith((states) {
        final pressed = states.contains(WidgetState.pressed);
        final outer = Radius.circular(pressed ? 12 : 24);
        final inner = Radius.circular(pressed ? 10 : 4);
        return RoundedRectangleBorder(
          borderRadius: BorderRadiusDirectional.horizontal(
            start: selected || first ? outer : inner,
            end: selected || last ? outer : inner,
          ),
        );
      }),
      backgroundColor: WidgetStatePropertyAll(
        selected ? colors.secondary : colors.surfaceContainerHigh,
      ),
      foregroundColor: WidgetStatePropertyAll(
        selected ? colors.onSecondary : colors.onSurfaceVariant,
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 14),
      ),
    );
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: onPressed,
        style: style,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              const Icon(Icons.check_rounded, size: 16),
              const SizedBox(width: 5),
            ],
            Text(label),
          ],
        ),
      ),
    );
  }
}
