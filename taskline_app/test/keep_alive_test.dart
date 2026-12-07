import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskline_app/models/task_models.dart';
import 'package:taskline_app/services/android_qq_bridge.dart';
import 'package:taskline_app/utils/date_helpers.dart';
import 'package:taskline_app/widgets/mobile_shell.dart';

Widget _buildTestShell({
  AppSettings settings = const AppSettings(),
  KeepAliveStatus keepAliveStatus = const KeepAliveStatus(),
  bool? showKeepAliveOverride,
  bool notificationPermissionGranted = true,
  bool postNotificationPermissionGranted = true,
  VoidCallback? onRequestIgnoreBatteryOptimizations,
  VoidCallback? onOpenOemAutoStartSettings,
  ValueChanged<bool>? onToggleKeepAlive,
  ValueChanged<AppSettings>? onSaveSettings,
}) {
  return MaterialApp(
    home: MobileShell(
      tasks: const [],
      inbox: const [],
      settings: settings,
      notificationPermissionGranted: notificationPermissionGranted,
      postNotificationPermissionGranted: postNotificationPermissionGranted,
      keepAliveStatus: keepAliveStatus,
      showKeepAliveOverride: showKeepAliveOverride,
      onRequestIgnoreBatteryOptimizations: onRequestIgnoreBatteryOptimizations,
      onOpenOemAutoStartSettings: onOpenOemAutoStartSettings,
      onToggleKeepAlive: onToggleKeepAlive,
      extracting: false,
      extractStatus: '',
      navFilter: TimelineNavFilter.all,
      onNavFilterChanged: (_) {},
      onSourceFilterChanged: (_) {},
      onToggleComplete: (_) {},
      onUpdateTask: (_) {},
      onDeleteTask: (_) {},
      onAddManualTask: (_) {},
      onBlockGroup: (_) {},
      onSaveSettings: onSaveSettings ?? (_) {},
      onRefreshPermission: () {},
      onOpenPermissionSettings: () {},
      onRequestPostNotificationPermission: () {},
      onOpenAppNotificationSettings: () {},
      onOpenExactAlarmSettings: () {},
      onSendTestNotification: () {},
      onScheduleTestReminder: () {},
      onExtractNotifications: (_) async {},
      onIngestManualQqText: (_, _, [_ = TaskSource.qq]) async {},
      onSimulateQqNotification: () {},
      onSimulateWechatNotification: () {},
      onClearProcessedInbox: () {},
      onClaimCloudPairCode: (_, _) async {},
      onSyncWithCloud: () async {},
      onDisconnectCloudSync: () {},
    ),
  );
}

void main() {
  group('AppSettings keepAliveEnabled serialization & compatibility', () {
    test('defaults keepAliveEnabled to true', () {
      const defaults = AppSettings();
      expect(defaults.keepAliveEnabled, isTrue);
    });

    test('fromJson({}) backward-compatibly defaults keepAliveEnabled to true', () {
      final parsed = AppSettings.fromJson({});
      expect(parsed.keepAliveEnabled, isTrue);

      final legacy = AppSettings.fromJson({
        'darkMode': true,
        'enableAi': true,
      });
      expect(legacy.keepAliveEnabled, isTrue);
      expect(legacy.darkMode, isTrue);
    });

    test('toJson includes keepAliveEnabled and round-trips false and true', () {
      const disabled = AppSettings(keepAliveEnabled: false);
      final disabledJson = disabled.toJson();
      expect(disabledJson.containsKey('keepAliveEnabled'), isTrue);
      expect(disabledJson['keepAliveEnabled'], isFalse);
      expect(AppSettings.fromJson(disabledJson).keepAliveEnabled, isFalse);

      final reEnabled = disabled.copyWith(keepAliveEnabled: true);
      expect(reEnabled.keepAliveEnabled, isTrue);
      final enabledJson = reEnabled.toJson();
      expect(enabledJson['keepAliveEnabled'], isTrue);
      expect(AppSettings.fromJson(enabledJson).keepAliveEnabled, isTrue);
    });

    test('fromJson tolerates null, string, and numeric keepAliveEnabled values',
        () {
      expect(
        AppSettings.fromJson({'keepAliveEnabled': null}).keepAliveEnabled,
        isTrue,
      );
      expect(
        AppSettings.fromJson({'keepAliveEnabled': 'true'}).keepAliveEnabled,
        isTrue,
      );
      expect(
        AppSettings.fromJson({'keepAliveEnabled': 'false'}).keepAliveEnabled,
        isFalse,
      );
      expect(
        AppSettings.fromJson({'keepAliveEnabled': 1}).keepAliveEnabled,
        isTrue,
      );
      expect(
        AppSettings.fromJson({'keepAliveEnabled': 0}).keepAliveEnabled,
        isFalse,
      );
    });
  });

  group('KeepAliveStatus.fromMap & isReady', () {
    test('tolerates null and unexpected-type fields without throwing', () {
      final status = KeepAliveStatus.fromMap({
        'batteryOptimizedExempt': null,
        'foregroundServiceRunning': 'true',
        'keepAliveEnabled': 1,
        'notificationListenerGranted': 0,
        'oemBrand': 123,
        'oemLabel': null,
        'oemGuide': false,
      });
      expect(status.batteryOptimizedExempt, isFalse);
      expect(status.foregroundServiceRunning, isFalse);
      expect(status.keepAliveEnabled, isTrue);
      expect(status.notificationListenerGranted, isFalse);
      expect(status.oemBrand, '123');
      expect(status.oemLabel, 'Android 通用');
      expect(status.oemGuide, 'false');
    });
    test('empty map yields safe defaults and isReady == false', () {
      final status = KeepAliveStatus.fromMap({});
      expect(status.batteryOptimizedExempt, isFalse);
      expect(status.foregroundServiceRunning, isFalse);
      expect(status.keepAliveEnabled, isTrue);
      expect(status.notificationListenerGranted, isFalse);
      expect(status.oemBrand, 'other');
      expect(status.oemLabel, 'Android 通用');
      expect(status.oemGuide, isNotEmpty);
      expect(status.isReady, isFalse);
    });

    test('full map parses OEM fields and computes isReady accurately', () {
      final ready = KeepAliveStatus.fromMap({
        'batteryOptimizedExempt': true,
        'foregroundServiceRunning': true,
        'keepAliveEnabled': true,
        'notificationListenerGranted': true,
        'oemBrand': 'xiaomi',
        'oemLabel': '小米 / 红米 (MIUI / HyperOS)',
        'oemGuide': '请在安全中心开启自启动并关闭省电限制',
      });
      expect(ready.batteryOptimizedExempt, isTrue);
      expect(ready.foregroundServiceRunning, isTrue);
      expect(ready.keepAliveEnabled, isTrue);
      expect(ready.notificationListenerGranted, isTrue);
      expect(ready.oemBrand, 'xiaomi');
      expect(ready.oemLabel, '小米 / 红米 (MIUI / HyperOS)');
      expect(ready.oemGuide, '请在安全中心开启自启动并关闭省电限制');
      expect(ready.isReady, isTrue);

      final notExempt = KeepAliveStatus.fromMap({
        'batteryOptimizedExempt': false,
        'foregroundServiceRunning': true,
        'keepAliveEnabled': true,
      });
      expect(notExempt.isReady, isFalse);

      final serviceStoppedWhileEnabled = KeepAliveStatus.fromMap({
        'batteryOptimizedExempt': true,
        'foregroundServiceRunning': false,
        'keepAliveEnabled': true,
      });
      expect(serviceStoppedWhileEnabled.isReady, isFalse);

      final exemptWithKeepAliveOff = KeepAliveStatus.fromMap({
        'batteryOptimizedExempt': true,
        'foregroundServiceRunning': false,
        'keepAliveEnabled': false,
      });
      expect(exemptWithKeepAliveOff.isReady, isTrue);
    });
  });

  group('MobileShell Android keep-alive & minimal timeline UI', () {
    testWidgets('Tab 0 renders minimal 时间线 header without app title or style toggle',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        _buildTestShell(
          showKeepAliveOverride: true,
          keepAliveStatus: const KeepAliveStatus(
            batteryOptimizedExempt: true,
            foregroundServiceRunning: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('时间线'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('拾务'), findsNothing);
      expect(find.textContaining('TaskLine'), findsNothing);
      expect(find.textContaining('液态玻璃'), findsNothing);
      expect(find.textContaining('FlClash'), findsNothing);
    });

    testWidgets('Home keep-alive banner shows when unexempt and hides when ready',
        (WidgetTester tester) async {
      var batteryTapped = 0;

      await tester.pumpWidget(
        _buildTestShell(
          showKeepAliveOverride: true,
          keepAliveStatus: const KeepAliveStatus(
            batteryOptimizedExempt: false,
            foregroundServiceRunning: false,
          ),
          onRequestIgnoreBatteryOptimizations: () => batteryTapped++,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('一键防杀'), findsOneWidget);
      await tester.tap(find.text('一键防杀'));
      await tester.pump();
      expect(batteryTapped, 1);

      await tester.pumpWidget(
        _buildTestShell(
          showKeepAliveOverride: true,
          keepAliveStatus: const KeepAliveStatus(
            batteryOptimizedExempt: true,
            foregroundServiceRunning: true,
          ),
          onRequestIgnoreBatteryOptimizations: () => batteryTapped++,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('一键防杀'), findsNothing);
    });

    testWidgets('Settings tab displays 防杀后台与后台保活 card and fires callbacks',
        (WidgetTester tester) async {
      final toggledValues = <bool>[];
      var batteryRequested = 0;
      var oemOpened = 0;

      await tester.pumpWidget(
        _buildTestShell(
          showKeepAliveOverride: true,
          settings: const AppSettings(keepAliveEnabled: true),
          keepAliveStatus: const KeepAliveStatus(
            batteryOptimizedExempt: false,
            foregroundServiceRunning: false,
            keepAliveEnabled: true,
            oemBrand: 'xiaomi',
            oemLabel: '小米 / 红米 (MIUI / HyperOS)',
            oemGuide: '请打开自启动并将省电策略设为无限制',
          ),
          onToggleKeepAlive: toggledValues.add,
          onRequestIgnoreBatteryOptimizations: () => batteryRequested++,
          onOpenOemAutoStartSettings: () => oemOpened++,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();

      final settingsScrollable = find.descendant(
        of: find.byType(ListView).last,
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );

      await tester.scrollUntilVisible(
        find.text('防杀后台与后台保活'),
        300,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();

      expect(find.text('防杀后台与后台保活'), findsOneWidget);
      expect(find.text('建议完善保活'), findsOneWidget);
      expect(find.text('常驻前台保活服务'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('跳转自启动/耗电设置'),
        200,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();

      expect(find.text('已识别机型：小米 / 红米 (MIUI / HyperOS)'), findsOneWidget);
      expect(find.text('请打开自启动并将省电策略设为无限制'), findsOneWidget);

      await tester.tap(find.text('跳转自启动/耗电设置'));
      await tester.pump();
      expect(oemOpened, 1);

      await tester.ensureVisible(find.text('一键忽略电池优化'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('一键忽略电池优化'));
      await tester.pump();
      expect(batteryRequested, 1);

      await tester.ensureVisible(find.text('常驻前台保活服务'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('常驻前台保活服务'));
      await tester.pump();
      expect(toggledValues, [false]);

      // Verify ready badge when status becomes ready
      await tester.pumpWidget(
        _buildTestShell(
          showKeepAliveOverride: true,
          settings: const AppSettings(keepAliveEnabled: true),
          keepAliveStatus: const KeepAliveStatus(
            batteryOptimizedExempt: true,
            foregroundServiceRunning: true,
            keepAliveEnabled: true,
            oemBrand: 'xiaomi',
            oemLabel: '小米 / 红米 (MIUI / HyperOS)',
            oemGuide: '请打开自启动并将省电策略设为无限制',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('防杀后台与后台保活'));
      await tester.pumpAndSettle();
      expect(find.text('保活已就绪'), findsOneWidget);
      expect(find.text('建议完善保活'), findsNothing);
    });

    testWidgets(
        'Tab switching and fallback toggle work cleanly across unexempt/exempt states',
        (WidgetTester tester) async {
      var refreshCalls = 0;
      bool? fallbackSavedKeepAlive;

      await tester.pumpWidget(
        _buildTestShell(
          showKeepAliveOverride: true,
          settings: const AppSettings(keepAliveEnabled: true),
          keepAliveStatus: const KeepAliveStatus(
            batteryOptimizedExempt: false,
            foregroundServiceRunning: true,
            keepAliveEnabled: true,
          ),
          onSaveSettings: (s) => fallbackSavedKeepAlive = s.keepAliveEnabled,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('一键防杀'), findsOneWidget);

      await tester.tap(find.text('捕获池'));
      await tester.pumpAndSettle();
      expect(find.text('捕获池'), findsWidgets);

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();

      final settingsScrollable = find.descendant(
        of: find.byType(ListView).last,
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      await tester.scrollUntilVisible(
        find.text('常驻前台保活服务'),
        300,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('常驻前台保活服务'));
      await tester.pumpAndSettle();
      expect(fallbackSavedKeepAlive, isFalse);

      // Switch back to Timeline tab and verify minimal header + banner still present
      await tester.tap(find.text('时间线').last);
      await tester.pumpAndSettle();
      expect(find.text('一键防杀'), findsOneWidget);

      // Verify onRefreshPermission fires on tab switch when callback provided
      await tester.pumpWidget(
        MaterialApp(
          home: MobileShell(
            tasks: const [],
            inbox: const [],
            settings: const AppSettings(keepAliveEnabled: false),
            notificationPermissionGranted: true,
            postNotificationPermissionGranted: true,
            keepAliveStatus: const KeepAliveStatus(
              batteryOptimizedExempt: true,
              foregroundServiceRunning: false,
              keepAliveEnabled: false,
            ),
            showKeepAliveOverride: true,
            extracting: false,
            extractStatus: '',
            navFilter: TimelineNavFilter.all,
            onNavFilterChanged: (_) {},
            onSourceFilterChanged: (_) {},
            onToggleComplete: (_) {},
            onUpdateTask: (_) {},
            onDeleteTask: (_) {},
            onAddManualTask: (_) {},
            onBlockGroup: (_) {},
            onSaveSettings: (s) => fallbackSavedKeepAlive = s.keepAliveEnabled,
            onRefreshPermission: () => refreshCalls++,
            onOpenPermissionSettings: () {},
            onRequestPostNotificationPermission: () {},
            onOpenAppNotificationSettings: () {},
            onOpenExactAlarmSettings: () {},
            onSendTestNotification: () {},
            onScheduleTestReminder: () {},
            onExtractNotifications: (_) async {},
            onIngestManualQqText: (_, _, [_ = TaskSource.qq]) async {},
            onSimulateQqNotification: () {},
            onSimulateWechatNotification: () {},
            onClearProcessedInbox: () {},
            onClaimCloudPairCode: (_, _) async {},
            onSyncWithCloud: () async {},
            onDisconnectCloudSync: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('一键防杀'), findsNothing);

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(refreshCalls, 1);

      await tester.scrollUntilVisible(
        find.text('常驻前台保活服务'),
        300,
        scrollable: settingsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('常驻前台保活服务'));
      await tester.pumpAndSettle();
      expect(fallbackSavedKeepAlive, isTrue);
    });
  });

  group('Non-Android safety', () {
    testWidgets('hides Android keep-alive banner and settings card when showKeepAliveOverride is false',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        _buildTestShell(
          showKeepAliveOverride: false,
          keepAliveStatus: const KeepAliveStatus(
            batteryOptimizedExempt: false,
            foregroundServiceRunning: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('一键防杀'), findsNothing);

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();

      final settingsScrollable = find.descendant(
        of: find.byType(ListView).last,
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      await tester.fling(settingsScrollable, const Offset(0, -1200), 2000);
      await tester.pumpAndSettle();

      expect(find.text('防杀后台与后台保活'), findsNothing);
      expect(find.text('一键忽略电池优化'), findsNothing);
      expect(find.text('跳转自启动/耗电设置'), findsNothing);
    });

    testWidgets('default showKeepAliveOverride on non-Android host hides keep-alive UI safely',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        _buildTestShell(
          keepAliveStatus: const KeepAliveStatus(
            batteryOptimizedExempt: false,
            foregroundServiceRunning: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('一键防杀'), findsNothing);

      final status = await AndroidQqBridge.getKeepAliveStatus();
      expect(status.batteryOptimizedExempt, isTrue);
      expect(await AndroidQqBridge.isIgnoringBatteryOptimizations(), isTrue);
      expect(await AndroidQqBridge.setKeepAliveEnabled(true), isFalse);
      expect(await AndroidQqBridge.openOemAutoStartSettings(), isFalse);
    });
  });
}
