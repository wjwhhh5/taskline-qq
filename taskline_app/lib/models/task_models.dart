import 'glass_settings.dart';
import 'package:flutter/material.dart';

import '../services/android_qq_bridge.dart';

enum TaskSource { qq, wechat, manual }

enum UiStyle { flat, liquidGlass }

extension UiStyleX on UiStyle {
  String get label {
    switch (this) {
      case UiStyle.flat:
        return '扁平化';
      case UiStyle.liquidGlass:
        return '液态玻璃';
    }
  }

  static UiStyle fromName(String? value) {
    return UiStyle.values.firstWhere(
      (e) => e.name == value,
      orElse: () => UiStyle.flat,
    );
  }
}

extension TaskSourceX on TaskSource {
  String get label {
    switch (this) {
      case TaskSource.qq:
        return 'QQ';
      case TaskSource.wechat:
        return '微信';
      case TaskSource.manual:
        return '手动';
    }
  }

  Color get color {
    switch (this) {
      case TaskSource.qq:
        return const Color(0xFF1677FF);
      case TaskSource.wechat:
        return const Color(0xFF07C160);
      case TaskSource.manual:
        return const Color(0xFF7C3AED);
    }
  }

  Color get softColor {
    switch (this) {
      case TaskSource.qq:
        return const Color(0xFFEBF4FF);
      case TaskSource.wechat:
        return const Color(0xFFE7F9EF);
      case TaskSource.manual:
        return const Color(0xFFF3EEFF);
    }
  }

  static TaskSource fromName(String? value) {
    return TaskSource.values.firstWhere(
      (e) => e.name == value,
      orElse: () => TaskSource.manual,
    );
  }
}

enum TaskPriority { urgent, normal, low }

extension TaskPriorityX on TaskPriority {
  String get label {
    switch (this) {
      case TaskPriority.urgent:
        return '紧急';
      case TaskPriority.normal:
        return '重要';
      case TaskPriority.low:
        return '常规';
    }
  }

  Color get color {
    switch (this) {
      case TaskPriority.urgent:
        return const Color(0xFFE5484D);
      case TaskPriority.normal:
        return const Color(0xFFF76B15);
      case TaskPriority.low:
        return const Color(0xFF0D9488);
    }
  }

  static TaskPriority fromName(String? value) {
    return TaskPriority.values.firstWhere(
      (e) => e.name == value,
      orElse: () => TaskPriority.normal,
    );
  }
}

enum TaskCategory { homework, lab, exam, internship, life, event, notice, other }

extension TaskCategoryX on TaskCategory {
  String get label {
    switch (this) {
      case TaskCategory.homework:
        return '作业';
      case TaskCategory.lab:
        return '实验';
      case TaskCategory.exam:
        return '考试/审核';
      case TaskCategory.internship:
        return '实习/跟进';
      case TaskCategory.life:
        return '生活/快递';
      case TaskCategory.event:
        return '日程/活动';
      case TaskCategory.notice:
        return '通知/缴费';
      case TaskCategory.other:
        return '其他';
    }
  }

  IconData get icon {
    switch (this) {
      case TaskCategory.homework:
        return Icons.edit_note_rounded;
      case TaskCategory.lab:
        return Icons.science_outlined;
      case TaskCategory.exam:
        return Icons.school_outlined;
      case TaskCategory.internship:
        return Icons.work_outline_rounded;
      case TaskCategory.life:
        return Icons.local_shipping_outlined;
      case TaskCategory.event:
        return Icons.event_available_rounded;
      case TaskCategory.notice:
        return Icons.campaign_outlined;
      case TaskCategory.other:
        return Icons.check_circle_outline_rounded;
    }
  }

  static TaskCategory fromName(String? value) {
    return TaskCategory.values.firstWhere(
      (e) => e.name == value,
      orElse: () => TaskCategory.other,
    );
  }
}

class RawMessageEvidence {
  final TaskSource source;
  final String chatName;
  final String chatId;
  final String sender;
  final DateTime timestamp;
  final String content;

  const RawMessageEvidence({
    required this.source,
    required this.chatName,
    required this.chatId,
    required this.sender,
    required this.timestamp,
    required this.content,
  });

  Map<String, dynamic> toJson() => {
        'source': source.name,
        'chatName': chatName,
        'chatId': chatId,
        'sender': sender,
        'timestamp': timestamp.toIso8601String(),
        'content': content,
      };

  factory RawMessageEvidence.fromJson(Map<String, dynamic> json) {
    return RawMessageEvidence(
      source: TaskSourceX.fromName(json['source'] as String?),
      chatName: (json['chatName'] as String?) ?? '',
      chatId: (json['chatId'] as String?) ?? '',
      sender: (json['sender'] as String?) ?? '',
      timestamp: DateTime.tryParse((json['timestamp'] as String?) ?? '') ??
          DateTime.now(),
      content: (json['content'] as String?) ?? '',
    );
  }
}

class TodoTask {
  final String id;
  final String title;
  final String summary;
  final TaskSource source;
  final String chatName;
  final String chatId;
  final String sender;
  final DateTime? dueDate;
  final String dueLabel;
  final DateTime messageTime;
  final TaskCategory category;
  final TaskPriority priority;
  final bool isCompleted;
  final DateTime? completedAt;
  final String notes;
  final List<RawMessageEvidence> evidences;
  final bool extractedByAi;
  final String fingerprint;
  final DateTime? updatedAt;

  const TodoTask({
    required this.id,
    required this.title,
    required this.summary,
    required this.source,
    required this.chatName,
    required this.chatId,
    required this.sender,
    this.dueDate,
    required this.dueLabel,
    required this.messageTime,
    required this.category,
    required this.priority,
    this.isCompleted = false,
    this.completedAt,
    this.notes = '',
    this.evidences = const [],
    this.extractedByAi = false,
    required this.fingerprint,
    this.updatedAt,
  });

  DateTime get effectiveUpdatedAt => updatedAt ?? completedAt ?? messageTime;

  TodoTask copyWith({
    String? id,
    String? title,
    String? summary,
    TaskSource? source,
    String? chatName,
    String? chatId,
    String? sender,
    DateTime? dueDate,
    bool clearDueDate = false,
    String? dueLabel,
    DateTime? messageTime,
    TaskCategory? category,
    TaskPriority? priority,
    bool? isCompleted,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    String? notes,
    List<RawMessageEvidence>? evidences,
    bool? extractedByAi,
    String? fingerprint,
    DateTime? updatedAt,
  }) {
    return TodoTask(
      id: id ?? this.id,
      title: title ?? this.title,
      summary: summary ?? this.summary,
      source: source ?? this.source,
      chatName: chatName ?? this.chatName,
      chatId: chatId ?? this.chatId,
      sender: sender ?? this.sender,
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      dueLabel: dueLabel ?? this.dueLabel,
      messageTime: messageTime ?? this.messageTime,
      category: category ?? this.category,
      priority: priority ?? this.priority,
      isCompleted: isCompleted ?? this.isCompleted,
      completedAt:
          clearCompletedAt ? null : (completedAt ?? this.completedAt),
      notes: notes ?? this.notes,
      evidences: evidences ?? this.evidences,
      extractedByAi: extractedByAi ?? this.extractedByAi,
      fingerprint: fingerprint ?? this.fingerprint,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'summary': summary,
        'source': source.name,
        'chatName': chatName,
        'chatId': chatId,
        'sender': sender,
        'dueDate': dueDate?.toIso8601String(),
        'dueLabel': dueLabel,
        'messageTime': messageTime.toIso8601String(),
        'category': category.name,
        'priority': priority.name,
        'isCompleted': isCompleted,
        'completedAt': completedAt?.toIso8601String(),
        'notes': notes,
        'evidences': evidences.map((e) => e.toJson()).toList(),
        'extractedByAi': extractedByAi,
        'fingerprint': fingerprint,
        'updatedAt': effectiveUpdatedAt.toIso8601String(),
      };

  factory TodoTask.fromJson(Map<String, dynamic> json) {
    final rawEvs = (json['evidences'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(RawMessageEvidence.fromJson)
        .toList();
    final msgTime = DateTime.tryParse((json['messageTime'] as String?) ?? '') ??
        DateTime.now();
    final compAt = json['completedAt'] != null
        ? DateTime.tryParse(json['completedAt'] as String)
        : null;
    final updAt = json['updatedAt'] != null
        ? DateTime.tryParse(json['updatedAt'] as String)
        : null;
    return TodoTask(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      summary: (json['summary'] as String?) ?? '',
      source: TaskSourceX.fromName(json['source'] as String?),
      chatName: (json['chatName'] as String?) ?? '',
      chatId: (json['chatId'] as String?) ?? '',
      sender: (json['sender'] as String?) ?? '',
      dueDate: json['dueDate'] != null
          ? DateTime.tryParse(json['dueDate'] as String)
          : null,
      dueLabel: (json['dueLabel'] as String?) ?? '待确认时间',
      messageTime: msgTime,
      category: TaskCategoryX.fromName(json['category'] as String?),
      priority: TaskPriorityX.fromName(json['priority'] as String?),
      isCompleted: (json['isCompleted'] as bool?) ?? false,
      completedAt: compAt,
      notes: (json['notes'] as String?) ?? '',
      evidences: rawEvs,
      extractedByAi: (json['extractedByAi'] as bool?) ?? false,
      fingerprint: (json['fingerprint'] as String?) ?? '',
      updatedAt: updAt ?? compAt ?? msgTime,
    );
  }
}

class AppSettings {
  static const String defaultCloudSyncUrl =
      'https://taskline-cloud-sync.wjwhhh5.workers.dev';

  final String qqApiUrl;
  final String qqApiToken;
  final String wxCliPath;
  final int scanDays;
  final int courseLongScanDays;
  final bool enableAi;
  final bool useCloudAi;
  final String aiBaseUrl;
  final String aiApiKey;
  final String aiModel;
  final List<String> blockedGroupKeywords;
  final bool darkMode;
  final UiStyle uiStyle;
  final GlassSettings glassSettings;
  final bool autoExtractOnQqNotification;
  final bool notifyOnNewTask;
  final bool deadlineReminderEnabled;
  final int deadlineReminderMinutes;
  final bool keepAliveEnabled;
  final bool cloudSyncEnabled;
  final String cloudSyncUrl;
  final String cloudSyncToken;
  final String deviceAiToken;

  const AppSettings({
    this.qqApiUrl = 'http://127.0.0.1:3000',
    this.qqApiToken = '',
    this.wxCliPath = '~/.local/bin/wx-cli',
    this.scanDays = 15,
    this.courseLongScanDays = 45,
    this.enableAi = true,
    this.useCloudAi = true,
    this.aiBaseUrl = 'https://api.deepseek.com/v1',
    this.aiApiKey = '',
    this.aiModel = 'deepseek-chat',
    this.blockedGroupKeywords = defaultBlockedKeywords,
    this.darkMode = false,
    this.uiStyle = UiStyle.flat,
    this.glassSettings = const GlassSettings(),
    this.autoExtractOnQqNotification = true,
    this.notifyOnNewTask = true,
    this.deadlineReminderEnabled = true,
    this.deadlineReminderMinutes = 60,
    this.keepAliveEnabled = true,
    this.cloudSyncEnabled = false,
    this.cloudSyncUrl = defaultCloudSyncUrl,
    this.cloudSyncToken = '',
    this.deviceAiToken = '',
  });

  bool get isCloudPaired =>
      cloudSyncEnabled &&
      cloudSyncUrl.trim().isNotEmpty &&
      cloudSyncToken.trim().length >= 6;

  String get effectiveCloudAiToken => cloudSyncToken.trim().length >= 6
      ? cloudSyncToken.trim()
      : deviceAiToken.trim();

  bool get canUseCloudAi =>
      enableAi &&
      aiApiKey.trim().isEmpty &&
      useCloudAi &&
      cloudSyncUrl.trim().isNotEmpty &&
      effectiveCloudAiToken.length >= 6;

  bool get hasAiCapability =>
      enableAi && (aiApiKey.trim().isNotEmpty || canUseCloudAi);

  static const List<String> defaultBlockedKeywords = [
    '校圈',
    '家教',
    '麦当劳',
    '水果团购',
    '外卖',
    '神券',
    '拼房',
    '粉丝群',
    '单机',
    '二手',
    'Minecraft',
    '瓦友社',
    '拼车',
  ];

  AppSettings copyWith({
    String? qqApiUrl,
    String? qqApiToken,
    String? wxCliPath,
    int? scanDays,
    int? courseLongScanDays,
    bool? enableAi,
    bool? useCloudAi,
    String? aiBaseUrl,
    String? aiApiKey,
    String? aiModel,
    List<String>? blockedGroupKeywords,
    bool? darkMode,
    UiStyle? uiStyle,
    GlassSettings? glassSettings,
    bool? autoExtractOnQqNotification,
    bool? notifyOnNewTask,
    bool? deadlineReminderEnabled,
    int? deadlineReminderMinutes,
    bool? keepAliveEnabled,
    bool? cloudSyncEnabled,
    String? cloudSyncUrl,
    String? cloudSyncToken,
    String? deviceAiToken,
  }) {
    return AppSettings(
      qqApiUrl: qqApiUrl ?? this.qqApiUrl,
      qqApiToken: qqApiToken ?? this.qqApiToken,
      wxCliPath: wxCliPath ?? this.wxCliPath,
      scanDays: scanDays ?? this.scanDays,
      courseLongScanDays: courseLongScanDays ?? this.courseLongScanDays,
      enableAi: enableAi ?? this.enableAi,
      useCloudAi: useCloudAi ?? this.useCloudAi,
      aiBaseUrl: aiBaseUrl ?? this.aiBaseUrl,
      aiApiKey: aiApiKey ?? this.aiApiKey,
      aiModel: aiModel ?? this.aiModel,
      blockedGroupKeywords: blockedGroupKeywords ?? this.blockedGroupKeywords,
      darkMode: darkMode ?? this.darkMode,
      uiStyle: uiStyle ?? this.uiStyle,
      glassSettings: glassSettings ?? this.glassSettings,
      autoExtractOnQqNotification:
          autoExtractOnQqNotification ?? this.autoExtractOnQqNotification,
      notifyOnNewTask: notifyOnNewTask ?? this.notifyOnNewTask,
      deadlineReminderEnabled:
          deadlineReminderEnabled ?? this.deadlineReminderEnabled,
      deadlineReminderMinutes:
          deadlineReminderMinutes ?? this.deadlineReminderMinutes,
      keepAliveEnabled: keepAliveEnabled ?? this.keepAliveEnabled,
      cloudSyncEnabled: cloudSyncEnabled ?? this.cloudSyncEnabled,
      cloudSyncUrl: cloudSyncUrl ?? this.cloudSyncUrl,
      cloudSyncToken: cloudSyncToken ?? this.cloudSyncToken,
      deviceAiToken: deviceAiToken ?? this.deviceAiToken,
    );
  }

  Map<String, dynamic> toJson() => {
        'qqApiUrl': qqApiUrl,
        'qqApiToken': qqApiToken,
        'wxCliPath': wxCliPath,
        'scanDays': scanDays,
        'courseLongScanDays': courseLongScanDays,
        'enableAi': enableAi,
        'useCloudAi': useCloudAi,
        'aiBaseUrl': aiBaseUrl,
        'aiApiKey': aiApiKey,
        'aiModel': aiModel,
        'blockedGroupKeywords': blockedGroupKeywords,
        'darkMode': darkMode,
        'uiStyle': uiStyle.name,
        'glassSettings': glassSettings.toJson(),
        'autoExtractOnQqNotification': autoExtractOnQqNotification,
        'notifyOnNewTask': notifyOnNewTask,
        'deadlineReminderEnabled': deadlineReminderEnabled,
        'deadlineReminderMinutes': deadlineReminderMinutes,
        'keepAliveEnabled': keepAliveEnabled,
        'cloudSyncEnabled': cloudSyncEnabled,
        'cloudSyncUrl': cloudSyncUrl,
        'cloudSyncToken': cloudSyncToken,
        'deviceAiToken': deviceAiToken,
      };

  static bool _parseBool(dynamic value, {required bool defaultValue}) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final s = value.trim().toLowerCase();
      if (s == 'true' || s == '1' || s == 'yes') return true;
      if (s == 'false' || s == '0' || s == 'no') return false;
    }
    return defaultValue;
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final blocked = (json['blockedGroupKeywords'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        List<String>.from(defaultBlockedKeywords);
    return AppSettings(
      qqApiUrl: (json['qqApiUrl'] as String?) ?? 'http://127.0.0.1:3000',
      qqApiToken: (json['qqApiToken'] as String?) ?? '',
      wxCliPath: (json['wxCliPath'] as String?) ?? '~/.local/bin/wx-cli',
      scanDays: (json['scanDays'] as int?) ?? 15,
      courseLongScanDays: (json['courseLongScanDays'] as int?) ?? 45,
      enableAi: _parseBool(json['enableAi'], defaultValue: true),
      useCloudAi: _parseBool(json['useCloudAi'], defaultValue: true),
      aiBaseUrl:
          (json['aiBaseUrl'] as String?) ?? 'https://api.deepseek.com/v1',
      aiApiKey: (json['aiApiKey'] as String?) ?? '',
      aiModel: (json['aiModel'] as String?) ?? 'deepseek-chat',
      blockedGroupKeywords: blocked,
      darkMode: _parseBool(json['darkMode'], defaultValue: false),
      uiStyle: UiStyleX.fromName(json['uiStyle'] as String?),
      glassSettings: GlassSettings.fromJson(json['glassSettings']),
      autoExtractOnQqNotification:
          _parseBool(json['autoExtractOnQqNotification'], defaultValue: true),
      notifyOnNewTask: _parseBool(json['notifyOnNewTask'], defaultValue: true),
      deadlineReminderEnabled:
          _parseBool(json['deadlineReminderEnabled'], defaultValue: true),
      deadlineReminderMinutes:
          (json['deadlineReminderMinutes'] as int?) ?? 60,
      keepAliveEnabled: _parseBool(json['keepAliveEnabled'], defaultValue: true),
      cloudSyncEnabled:
          _parseBool(json['cloudSyncEnabled'], defaultValue: false),
      cloudSyncUrl: (json['cloudSyncUrl'] as String?)?.trim().isNotEmpty == true
          ? (json['cloudSyncUrl'] as String).trim()
          : defaultCloudSyncUrl,
      cloudSyncToken: (json['cloudSyncToken'] as String?) ?? '',
      deviceAiToken: (json['deviceAiToken'] as String?) ?? '',
    );
  }
}

class ChannelHealth {
  final bool qqOnline;
  final String qqInfo;
  final bool wechatReady;
  final String wechatInfo;

  const ChannelHealth({
    this.qqOnline = false,
    this.qqInfo = '未检测',
    this.wechatReady = false,
    this.wechatInfo = '未检测',
  });
}

class AppStateSnapshot {
  final List<TodoTask> tasks;
  final Set<String> dismissedFingerprints;
  final AppSettings settings;
  final DateTime? lastSyncTime;
  final String lastSyncSummary;
  final List<CapturedQqNotification> capturedInbox;

  const AppStateSnapshot({
    required this.tasks,
    required this.dismissedFingerprints,
    required this.settings,
    this.lastSyncTime,
    this.lastSyncSummary = '',
    this.capturedInbox = const [],
  });

  Map<String, dynamic> toJson() => {
        'tasks': tasks.map((t) => t.toJson()).toList(),
        'dismissedFingerprints': dismissedFingerprints.toList(),
        'settings': settings.toJson(),
        'lastSyncTime': lastSyncTime?.toIso8601String(),
        'lastSyncSummary': lastSyncSummary,
        'capturedInbox': capturedInbox.map((e) => e.toJson()).toList(),
      };

  factory AppStateSnapshot.fromJson(Map<String, dynamic> json) {
    final tasks = (json['tasks'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(TodoTask.fromJson)
        .toList();
    final dismissed = (json['dismissedFingerprints'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toSet();
    final settings = json['settings'] is Map<String, dynamic>
        ? AppSettings.fromJson(json['settings'] as Map<String, dynamic>)
        : const AppSettings();
    final inbox = (json['capturedInbox'] as List<dynamic>? ?? [])
        .whereType<Map<dynamic, dynamic>>()
        .map(CapturedQqNotification.fromMap)
        .toList();
    return AppStateSnapshot(
      tasks: tasks,
      dismissedFingerprints: dismissed,
      settings: settings,
      lastSyncTime: json['lastSyncTime'] != null
          ? DateTime.tryParse(json['lastSyncTime'] as String)
          : null,
      lastSyncSummary: (json['lastSyncSummary'] as String?) ?? '',
      capturedInbox: inbox,
    );
  }
}
