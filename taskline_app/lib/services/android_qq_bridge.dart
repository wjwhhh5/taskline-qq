import 'dart:io';

import 'package:flutter/services.dart';

class CapturedQqNotification {
  final String id;
  final String source;
  final String packageName;
  final String chatName;
  final String sender;
  final String content;
  final String rawText;
  final DateTime timestamp;
  final bool isAtAll;
  final bool hasAttachment;
  final bool processed;
  final String? extractResultNote;

  const CapturedQqNotification({
    required this.id,
    this.source = 'qq',
    required this.packageName,
    required this.chatName,
    required this.sender,
    required this.content,
    required this.rawText,
    required this.timestamp,
    this.isAtAll = false,
    this.hasAttachment = false,
    this.processed = false,
    this.extractResultNote,
  });

  bool get isWechat =>
      source == 'wechat' || packageName == 'com.tencent.mm';

  String get sourceLabel => isWechat ? '微信' : 'QQ';

  CapturedQqNotification copyWith({
    bool? processed,
    String? extractResultNote,
  }) {
    return CapturedQqNotification(
      id: id,
      source: source,
      packageName: packageName,
      chatName: chatName,
      sender: sender,
      content: content,
      rawText: rawText,
      timestamp: timestamp,
      isAtAll: isAtAll,
      hasAttachment: hasAttachment,
      processed: processed ?? this.processed,
      extractResultNote: extractResultNote ?? this.extractResultNote,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'source': source,
        'packageName': packageName,
        'chatName': chatName,
        'sender': sender,
        'content': content,
        'rawText': rawText,
        'timestampMs': timestamp.millisecondsSinceEpoch,
        'isAtAll': isAtAll,
        'hasAttachment': hasAttachment,
        'processed': processed,
        'extractResultNote': extractResultNote,
      };

  factory CapturedQqNotification.fromMap(Map<dynamic, dynamic> map) {
    final tsMs = (map['timestampMs'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;
    final pkg = (map['packageName'] ?? 'com.tencent.mobileqq').toString();
    final rawSource = (map['source'] ?? '').toString().trim().toLowerCase();
    final resolvedSource = (rawSource == 'wechat' || rawSource == 'qq')
        ? rawSource
        : (pkg == 'com.tencent.mm' ? 'wechat' : 'qq');
    return CapturedQqNotification(
      id: (map['id'] ?? '${resolvedSource}_$tsMs').toString(),
      source: resolvedSource,
      packageName: pkg,
      chatName: (map['chatName'] ??
              (resolvedSource == 'wechat' ? '微信消息' : 'QQ消息'))
          .toString(),
      sender: (map['sender'] ?? '').toString(),
      content: (map['content'] ?? '').toString(),
      rawText: (map['rawText'] ?? map['content'] ?? '').toString(),
      timestamp: DateTime.fromMillisecondsSinceEpoch(tsMs),
      isAtAll: map['isAtAll'] == true,
      hasAttachment: map['hasAttachment'] == true,
      processed: map['processed'] == true,
      extractResultNote: map['extractResultNote'] as String?,
    );
  }
}

class AndroidLiveEvent {
  final CapturedQqNotification? notification;
  final bool backgroundResultsReady;

  const AndroidLiveEvent._({
    this.notification,
    this.backgroundResultsReady = false,
  });

  factory AndroidLiveEvent.notification(CapturedQqNotification notif) =>
      AndroidLiveEvent._(notification: notif);

  factory AndroidLiveEvent.backgroundReady() =>
      const AndroidLiveEvent._(backgroundResultsReady: true);
}

class BackgroundExtractionBatch {
  final List<Map<String, dynamic>> rawTasks;
  final List<CapturedQqNotification> processedInbox;

  const BackgroundExtractionBatch({
    required this.rawTasks,
    required this.processedInbox,
  });

  bool get isEmpty => rawTasks.isEmpty && processedInbox.isEmpty;
}

class KeepAliveStatus {
  final bool batteryOptimizedExempt;
  final bool foregroundServiceRunning;
  final bool keepAliveEnabled;
  final bool notificationListenerGranted;
  final bool likelyRestrictedSideload;
  final int androidSdkInt;
  final String oemBrand;
  final String oemLabel;
  final String oemGuide;

  const KeepAliveStatus({
    this.batteryOptimizedExempt = false,
    this.foregroundServiceRunning = false,
    this.keepAliveEnabled = true,
    this.notificationListenerGranted = false,
    this.likelyRestrictedSideload = false,
    this.androidSdkInt = 0,
    this.oemBrand = 'other',
    this.oemLabel = 'Android 通用',
    this.oemGuide = '建议在系统「应用详情 → 电池」中设为「不受限制」，并允许自启动与后台运行。',
  });

  bool get isReady =>
      batteryOptimizedExempt &&
      (!keepAliveEnabled || foregroundServiceRunning);

  factory KeepAliveStatus.fromMap(Map<dynamic, dynamic> map) {
    return KeepAliveStatus(
      batteryOptimizedExempt: map['batteryOptimizedExempt'] == true,
      foregroundServiceRunning: map['foregroundServiceRunning'] == true,
      keepAliveEnabled: map['keepAliveEnabled'] != false,
      notificationListenerGranted: map['notificationListenerGranted'] == true,
      likelyRestrictedSideload: map['likelyRestrictedSideload'] == true,
      androidSdkInt: (map['androidSdkInt'] as num?)?.toInt() ?? 0,
      oemBrand: (map['oemBrand'] ?? 'other').toString(),
      oemLabel: (map['oemLabel'] ?? 'Android 通用').toString(),
      oemGuide: (map['oemGuide'] ??
              '建议在系统「应用详情 → 电池」中设为「不受限制」，并允许自启动与后台运行。')
          .toString(),
    );
  }
}

class AndroidQqBridge {
  static const MethodChannel _method =
      MethodChannel('com.jarvan.taskline/android');
  static const EventChannel _events =
      EventChannel('com.jarvan.taskline/qq_notifications');

  static bool get isAndroid => Platform.isAndroid;

  static Future<bool> isNotificationPermissionGranted() async {
    if (!isAndroid) return false;
    try {
      final granted =
          await _method.invokeMethod<bool>('isNotificationPermissionGranted');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openNotificationListenerSettings() async {
    if (!isAndroid) return;
    try {
      await _method.invokeMethod<bool>('openNotificationListenerSettings');
    } catch (_) {}
  }

  static Future<bool> isPostNotificationPermissionGranted() async {
    if (!isAndroid) return true;
    try {
      final granted = await _method
          .invokeMethod<bool>('isPostNotificationPermissionGranted');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestPostNotificationPermission() async {
    if (!isAndroid) return true;
    try {
      final granted = await _method
          .invokeMethod<bool>('requestPostNotificationPermission');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openAppNotificationSettings() async {
    if (!isAndroid) return;
    try {
      await _method.invokeMethod<bool>('openAppNotificationSettings');
    } catch (_) {}
  }

  static Future<bool> isExactAlarmPermissionGranted() async {
    if (!isAndroid) return true;
    try {
      final granted =
          await _method.invokeMethod<bool>('isExactAlarmPermissionGranted');
      return granted ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> openExactAlarmSettings() async {
    if (!isAndroid) return;
    try {
      await _method.invokeMethod<bool>('openExactAlarmSettings');
    } catch (_) {}
  }

  static Future<String?> getAppDataDir() async {
    if (!isAndroid) return null;
    try {
      return await _method.invokeMethod<String>('getAppDataDir');
    } catch (_) {
      return null;
    }
  }

  static Future<List<CapturedQqNotification>> drainCapturedQueue() async {
    if (!isAndroid) return [];
    try {
      final raw = await _method
          .invokeMethod<List<dynamic>>('getCapturedNotifications');
      if (raw == null || raw.isEmpty) return [];
      final items = raw
          .whereType<Map<dynamic, dynamic>>()
          .map(CapturedQqNotification.fromMap)
          .toList();
      await _method.invokeMethod<bool>('clearCapturedNotifications');
      return items;
    } catch (_) {
      return [];
    }
  }

  static Future<BackgroundExtractionBatch> drainBackgroundResults() async {
    if (!isAndroid) {
      return const BackgroundExtractionBatch(
        rawTasks: [],
        processedInbox: [],
      );
    }
    try {
      final raw =
          await _method.invokeMethod<Map<dynamic, dynamic>>('drainBackgroundResults');
      if (raw == null) {
        return const BackgroundExtractionBatch(
          rawTasks: [],
          processedInbox: [],
        );
      }
      final rawTaskList = (raw['tasks'] as List<dynamic>? ?? [])
          .whereType<Map<dynamic, dynamic>>()
          .map(_deepStringKeyMap)
          .toList();
      final rawInboxList = (raw['inbox'] as List<dynamic>? ?? [])
          .whereType<Map<dynamic, dynamic>>()
          .map(CapturedQqNotification.fromMap)
          .toList();
      return BackgroundExtractionBatch(
        rawTasks: rawTaskList,
        processedInbox: rawInboxList,
      );
    } catch (_) {
      return const BackgroundExtractionBatch(
        rawTasks: [],
        processedInbox: [],
      );
    }
  }

  static Future<bool> showNewTasksNotification(
      List<Map<String, dynamic>> tasks) async {
    if (!isAndroid || tasks.isEmpty) return false;
    try {
      final ok = await _method.invokeMethod<bool>(
        'showNewTasksNotification',
        {'tasks': tasks},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> showTestNotification() async {
    if (!isAndroid) return false;
    try {
      final ok = await _method.invokeMethod<bool>('showTestNotification');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<int?> scheduleTestReminder({int seconds = 10}) async {
    if (!isAndroid) return null;
    try {
      return await _method.invokeMethod<int>(
        'scheduleTestReminder',
        {'seconds': seconds},
      );
    } catch (_) {
      return null;
    }
  }

  static Future<int> syncDeadlineReminders({
    required bool enabled,
    required int leadMinutes,
    required List<Map<String, dynamic>> tasks,
  }) async {
    if (!isAndroid) return 0;
    try {
      final count = await _method.invokeMethod<int>(
        'syncDeadlineReminders',
        {
          'enabled': enabled,
          'leadMinutes': leadMinutes,
          'tasks': tasks,
        },
      );
      return count ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<int> getScheduledReminderCount() async {
    if (!isAndroid) return 0;
    try {
      final count =
          await _method.invokeMethod<int>('getScheduledReminderCount');
      return count ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<String?> consumeSharedText() async {
    if (!isAndroid) return null;
    try {
      return await _method.invokeMethod<String>('consumeSharedText');
    } catch (_) {
      return null;
    }
  }

  static Future<bool> isIgnoringBatteryOptimizations() async {
    if (!isAndroid) return true;
    try {
      final ok =
          await _method.invokeMethod<bool>('isIgnoringBatteryOptimizations');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestIgnoreBatteryOptimizations() async {
    if (!isAndroid) return true;
    try {
      final ok =
          await _method.invokeMethod<bool>('requestIgnoreBatteryOptimizations');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isKeepAliveServiceRunning() async {
    if (!isAndroid) return false;
    try {
      final running =
          await _method.invokeMethod<bool>('isKeepAliveServiceRunning');
      return running ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> setKeepAliveEnabled(bool enabled) async {
    if (!isAndroid) return false;
    try {
      final running = await _method.invokeMethod<bool>(
        'setKeepAliveEnabled',
        {'enabled': enabled},
      );
      return running ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestNotificationListenerRebind() async {
    if (!isAndroid) return false;
    try {
      final ok = await _method
          .invokeMethod<bool>('requestNotificationListenerRebind');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<KeepAliveStatus> getKeepAliveStatus() async {
    if (!isAndroid) {
      return const KeepAliveStatus(batteryOptimizedExempt: true);
    }
    try {
      final raw =
          await _method.invokeMethod<Map<dynamic, dynamic>>('getKeepAliveStatus');
      if (raw == null) return const KeepAliveStatus();
      return KeepAliveStatus.fromMap(raw);
    } catch (_) {
      return const KeepAliveStatus();
    }
  }

  static Future<bool> openOemAutoStartSettings() async {
    if (!isAndroid) return false;
    try {
      final ok = await _method.invokeMethod<bool>('openOemAutoStartSettings');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openAppDetailsSettings() async {
    if (!isAndroid) return false;
    try {
      final ok = await _method.invokeMethod<bool>('openAppDetailsSettings');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Stream<AndroidLiveEvent> liveEvents() {
    if (!isAndroid) return const Stream.empty();
    return _events
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) {
      final map = event as Map<dynamic, dynamic>;
      if (map['_eventType'] == 'bg_extracted_ready') {
        return AndroidLiveEvent.backgroundReady();
      }
      return AndroidLiveEvent.notification(CapturedQqNotification.fromMap(map));
    });
  }

  static Map<String, dynamic> _deepStringKeyMap(Map<dynamic, dynamic> input) {
    final result = <String, dynamic>{};
    input.forEach((key, value) {
      result[key.toString()] = _deepConvertValue(value);
    });
    return result;
  }

  static dynamic _deepConvertValue(dynamic value) {
    if (value is Map<dynamic, dynamic>) {
      return _deepStringKeyMap(value);
    }
    if (value is List<dynamic>) {
      return value.map(_deepConvertValue).toList();
    }
    return value;
  }
}
