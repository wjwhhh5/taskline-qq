enum GlassTarget {
  panel('卡片与顶栏'),
  modal('弹层'),
  action('悬浮按钮');

  const GlassTarget(this.label);
  final String label;
}

enum GlassParameter {
  opacity('底色不透明度', 0, 1, 100),
  blur('背景模糊', 0, 32, 64),
  refraction('折射强度', -20, 80, 100),
  bevel('边缘宽度', 0, 32, 64),
  saturation('饱和度', 0, 3, 150),
  rim('高光强度', 0, 1, 100),
  rimWidth('高光宽度', 0, 4, 80),
  hairline('细描边强度', 0, 1, 100),
  haze('雾感占比', 0, 1, 100),
  hazeBlur('雾化半径', 0, 32, 64),
  brightness('亮度', .5, 2, 150),
  contrast('对比度', -1, 1, 100),
  dispersion('边缘色散', 0, 12, 120),
  rimBlur('高光柔化', 0, 5, 100),
  rimTail('高光尾部', 0, 1, 100),
  rimFocus('高光聚焦', 0, 1, 100),
  rimAdded('高光叠加', 0, 1, 100),
  endShade('端部暗影', 0, 1, 100);

  const GlassParameter(this.label, this.min, this.max, this.steps);
  final String label;
  final double min;
  final double max;
  final int steps;

  double initial(GlassTarget target, bool dark) {
    final modal = target == GlassTarget.modal;
    final action = target == GlassTarget.action;
    return switch (this) {
      GlassParameter.opacity =>
        action
            ? (dark ? 88 / 255 : 71 / 255)
            : modal
            ? (dark ? .69 : .66)
            : (dark ? .29 : .26),
      GlassParameter.blur =>
        action
            ? 3
            : modal
            ? 15
            : 2,
      GlassParameter.refraction =>
        action
            ? 24
            : modal
            ? 25
            : 20,
      GlassParameter.bevel =>
        action
            ? 20
            : modal
            ? 16
            : 9,
      GlassParameter.saturation => action ? 1.5 : 1.08,
      GlassParameter.rim => dark && !action ? .42 : .6,
      GlassParameter.rimWidth => action ? 1.3 : 1.1,
      GlassParameter.hairline => action ? 0 : .28,
      GlassParameter.rimTail => action ? 0 : .14,
      GlassParameter.brightness => 1,
      _ => 0,
    };
  }

  String display(double value) {
    if (this == opacity || this == haze) return '${(value * 100).round()}%';
    return double.parse(value.toStringAsFixed(2))
        .toString()
        .replaceFirst(RegExp(r'\.0$'), '');
  }
}

/// Store only overrides. Missing entries follow the original light/dark preset.
class GlassSettings {
  const GlassSettings() : _values = const {};
  GlassSettings._(this._values);
  final Map<String, Map<GlassParameter, double>> _values;

  static String _key(GlassTarget target, bool dark) =>
      '${dark ? "dark" : "light"}.${target.name}';

  double value(GlassTarget target, bool dark, GlassParameter p) =>
      _values[_key(target, dark)]?[p] ?? p.initial(target, dark);

  GlassSettings change(
    GlassTarget target,
    bool dark,
    GlassParameter p,
    double value,
  ) {
    if (!value.isFinite) return this;
    final key = _key(target, dark);
    return GlassSettings._({
      ..._values,
      key: {...?_values[key], p: value.clamp(p.min, p.max).toDouble()},
    });
  }

  GlassSettings reset(GlassTarget target, bool dark) =>
      GlassSettings._({..._values}..remove(_key(target, dark)));

  Map<String, dynamic> toJson() => {
    for (final entry in _values.entries)
      entry.key: {for (final v in entry.value.entries) v.key.name: v.value},
  };

  factory GlassSettings.fromJson(Object? raw) {
    var settings = const GlassSettings();
    if (raw is! Map) return settings;
    for (final target in GlassTarget.values) {
      for (final dark in [false, true]) {
        final profile = raw[_key(target, dark)];
        if (profile is! Map) continue;
        for (final p in GlassParameter.values) {
          final value = profile[p.name];
          if (value is num) {
            settings = settings.change(target, dark, p, value.toDouble());
          }
        }
      }
    }
    return settings;
  }
}
