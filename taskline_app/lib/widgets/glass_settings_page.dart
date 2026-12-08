import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import 'package:flutter/material.dart';
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:prism_ui/theme_data.dart' as prism;

import '../models/glass_settings.dart';
import '../models/task_models.dart';
import 'surface_style.dart';

class GlassSettingsPage extends StatefulWidget {
  const GlassSettingsPage({super.key, required this.initial});
  final GlassSettings initial;

  @override
  State<GlassSettingsPage> createState() => _GlassSettingsPageState();
}

class _GlassSettingsPageState extends State<GlassSettingsPage> {
  late var draft = widget.initial;
  var target = GlassTarget.panel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    Widget slider(GlassParameter p) => _GlassParameterRow(
      parameter: p,
      value: draft.value(target, dark, p),
      onChanged: (v) =>
          setState(() => draft = draft.change(target, dark, p, v)),
    );

    return TaskLineBackdrop(
      wallpaper: true,
      style: UiStyle.liquidGlass,
      isDark: dark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          systemOverlayStyle: dark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          scrolledUnderElevation: 0,
          title: const Text('液态玻璃参数'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                onPressed: () => Navigator.pop(context, draft),
                child: const Text('保存'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              SizedBox(
                height: MediaQuery.sizeOf(context).height < 500 ? 60 : 84,
                child: Center(
                  child: prism.LiquidGlass(
                    style: draft.style(target, dark),
                    borderRadius: target == GlassTarget.action
                        ? null
                        : BorderRadius.circular(
                            target == GlassTarget.modal ? 28 : 18,
                          ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 12,
                      ),
                      child: Text(
                        '${target.label}预览',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                  children: [
                    GlassChoiceBar<GlassTarget>(
                      options: [
                        for (final t in GlassTarget.values) (t, t.label),
                      ],
                      selected: target,
                      onChanged: (t) => setState(() => target = t),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            dark ? '深色模式' : '浅色模式',
                            style: theme.textTheme.labelLarge,
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              setState(() => draft = draft.reset(target, dark)),
                          child: const Text('恢复本组默认'),
                        ),
                      ],
                    ),
                    TaskLineGlassPane(
                      radius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 5,
                        ),
                        child: Column(
                          children: [
                            for (final p in GlassParameter.values.takeWhile(
                              (p) => p != GlassParameter.haze,
                            ))
                              slider(p),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TaskLineGlassPane(
                      radius: BorderRadius.circular(20),
                      child: ExpansionTile(
                        shape: const Border(),
                        collapsedShape: const Border(),
                        title: const Text('高级参数'),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          14,
                          0,
                          14,
                          8,
                        ),
                        children: [
                          for (final p in GlassParameter.values.skipWhile(
                            (p) => p != GlassParameter.haze,
                          ))
                            slider(p),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassParameterRow extends StatelessWidget {
  const _GlassParameterRow({
    required this.parameter,
    required this.value,
    required this.onChanged,
  });
  final GlassParameter parameter;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fraction = (value - parameter.min) / (parameter.max - parameter.min);
    final title = Text(parameter.label, style: theme.textTheme.bodyMedium);
    final number = Text(
      parameter.display(value),
      textAlign: TextAlign.end,
      style: theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.primary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final control = SizedBox(
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: Semantics(
              label: parameter.label,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 5,
                  thumbShape: SliderComponentShape.noThumb,
                  tickMarkShape: SliderTickMarkShape.noTickMark,
                  trackShape: const RoundedRectSliderTrackShape(),
                  inactiveTrackColor: theme.colorScheme.onSurface.withValues(
                    alpha: .16,
                  ),
                ),
                child: Slider(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  min: parameter.min,
                  max: parameter.max,
                  divisions: parameter.steps,
                  value: value,
                  semanticFormatterCallback: parameter.display,
                  onChanged: onChanged,
                ),
              ),
            ),
          ),
          // The 28dp lens shares the track's 14dp end insets. The native slider
          // underneath owns focus, gestures, and accessibility adjustments.
          Align(
            alignment: AlignmentDirectional(2 * fraction - 1, 0),
            child: IgnorePointer(
              child: prism.LiquidGlass(
                style: prism.LiquidGlassStyle.lens(
                  prism.Theme.of(context).colorScheme,
                ),
                child: SizedBox(
                  width: 28,
                  height: 22,
                  child: Center(
                    child: Container(
                      width: 4,
                      height: 10,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final scale = MediaQuery.textScalerOf(ctx).scale(1);
        if (constraints.maxWidth < 298 * scale) {
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: title),
                    number,
                  ],
                ),
                control,
              ],
            ),
          );
        }
        return Row(
          children: [
            SizedBox(width: 88 * scale, child: title),
            Expanded(child: control),
            SizedBox(width: 46 * scale, child: number),
          ],
        );
      },
    );
  }
}
