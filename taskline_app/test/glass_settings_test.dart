import 'package:flutter_test/flutter_test.dart';
import 'package:taskline_app/models/glass_settings.dart';
import 'package:taskline_app/models/task_models.dart';
import 'package:taskline_app/widgets/surface_style.dart';

void main() {
  test('legacy settings retain distinct pane, sheet and button materials', () {
    final glass = AppSettings.fromJson({}).glassSettings;
    expect(glass.style(GlassTarget.panel, false).tint.a, closeTo(.26, .0001));
    expect(glass.style(GlassTarget.panel, true).tint.a, closeTo(.29, .0001));
    expect(glass.style(GlassTarget.modal, false).blur, 15);
    expect(glass.style(GlassTarget.action, true).refraction, 24);
  });

  test(
    'saved adjustments and resets are scoped by material and brightness',
    () {
      final chosen = const GlassSettings()
          .change(GlassTarget.modal, false, GlassParameter.blur, 5)
          .change(GlassTarget.panel, true, GlassParameter.haze, .35);
      final updated = const AppSettings()
          .copyWith(glassSettings: chosen)
          .copyWith(darkMode: true);
      final saved = AppSettings.fromJson(updated.toJson()).glassSettings;
      expect(saved.style(GlassTarget.modal, false).blur, 5);
      expect(saved.style(GlassTarget.modal, true).blur, 15);
      final reset = saved.reset(GlassTarget.modal, false);
      expect(reset.style(GlassTarget.modal, false).blur, 15);
      expect(reset.style(GlassTarget.panel, true).haze, .35);
      expect(chosen.style(GlassTarget.modal, false).blur, 5);
    },
  );

  test('out-of-range and invalid values are safe for the sliders', () {
    final glass = GlassSettings.fromJson({
      'light.panel': {
        'opacity': 7,
        'blur': -1,
        'rim': 'bad',
        'brightness': double.nan,
      },
      'dark.action': false,
    });
    final style = glass.style(GlassTarget.panel, false);
    expect(style.tint.a, 1);
    expect(style.blur, 0);
    expect(style.rim, .6);
    expect(style.brightness, 1);
  });
}
