import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskline_app/models/glass_settings.dart';
import 'package:taskline_app/widgets/glass_settings_page.dart';
import 'package:taskline_app/widgets/surface_style.dart';

void main() {
  testWidgets(
    'glass settings remain adjustable on a narrow screen with large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 680);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx)
                .copyWith(textScaler: TextScaler.linear(1.4)),
            child: TaskLineGlassHost(enabled: true, child: child!),
          ),
          home: const GlassSettingsPage(initial: GlassSettings()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('悬浮按钮'));
      await tester.pumpAndSettle();
      expect(find.text('悬浮按钮预览'), findsOneWidget);
      final slider = find.byType(Slider).first;
      await tester.ensureVisible(slider);
      final oldValue = tester.widget<Slider>(slider).value;
      await tester.tapAt(tester.getCenter(slider));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(slider).value, isNot(oldValue));
      await tester.scrollUntilVisible(find.text('高级参数'), 200);
      await tester.tap(find.text('高级参数'));
      await tester.pumpAndSettle();
      expect(find.text('雾感占比'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
