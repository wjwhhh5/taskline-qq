import 'dart:io';

import 'package:flutter/services.dart';

class CapturedQqNotification {
  final String id;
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

  CapturedQqNotification copyWith({
    bool? processed,
    String? extractResultNote,
  }) {
    return CapturedQqNotification(
      id: id,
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
    return CapturedQqNotification(
      id: (map['id'] ?? 'qq_$tsMs').toString(),
      packageName: (map['packageName'] ?? 'com.tencent.mobileqq').toString(),
      chatName: (map['chatName'] ?? 'QQ消息').toString(),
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

  static Future<String?> consumeSharedText() async {
    if (!isAndroid) return null;
    try {
      return await _method.invokeMethod<String>('consumeSharedText');
    } catch (_) {
      return null;
    }
  }

  static Stream<CapturedQqNotification> liveNotifications() {
    if (!isAndroid) return const Stream.empty();
    return _events
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) =>
            CapturedQqNotification.fromMap(event as Map<dynamic, dynamic>));
  }
}
