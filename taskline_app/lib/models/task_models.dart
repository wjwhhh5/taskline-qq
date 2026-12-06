import 'package:flutter/material.dart';

import '../services/android_qq_bridge.dart';

enum TaskSource { qq, wechat, manual }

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
  });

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
      };

  factory TodoTask.fromJson(Map<String, dynamic> json) {
    final rawEvs = (json['evidences'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(RawMessageEvidence.fromJson)
        .toList();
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
      messageTime: DateTime.tryParse((json['messageTime'] as String?) ?? '') ??
          DateTime.now(),
      category: TaskCategoryX.fromName(json['category'] as String?),
      priority: TaskPriorityX.fromName(json['priority'] as String?),
      isCompleted: (json['isCompleted'] as bool?) ?? false,
      completedAt: json['completedAt'] != null
          ? DateTime.tryParse(json['completedAt'] as String)
          : null,
      notes: (json['notes'] as String?) ?? '',
      evidences: rawEvs,
      extractedByAi: (json['extractedByAi'] as bool?) ?? false,
      fingerprint: (json['fingerprint'] as String?) ?? '',
    );
  }
}

class AppSettings {
  final String qqApiUrl;
  final String qqApiToken;
  final String wxCliPath;
  final int scanDays;
  final int courseLongScanDays;
  final bool enableAi;
  final String aiBaseUrl;
  final String aiApiKey;
  final String aiModel;
  final List<String> blockedGroupKeywords;
  final bool darkMode;
  final bool autoExtractOnQqNotification;

  const AppSettings({
    this.qqApiUrl = 'http://127.0.0.1:3000',
    this.qqApiToken = '',
    this.wxCliPath = '~/.local/bin/wx-cli',
    this.scanDays = 15,
    this.courseLongScanDays = 45,
    this.enableAi = true,
    this.aiBaseUrl = 'https://api.deepseek.com/v1',
    this.aiApiKey = '',
    this.aiModel = 'deepseek-chat',
    this.blockedGroupKeywords = defaultBlockedKeywords,
    this.darkMode = false,
    this.autoExtractOnQqNotification = true,
  });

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
    String? aiBaseUrl,
    String? aiApiKey,
    String? aiModel,
    List<String>? blockedGroupKeywords,
    bool? darkMode,
    bool? autoExtractOnQqNotification,
  }) {
    return AppSettings(
      qqApiUrl: qqApiUrl ?? this.qqApiUrl,
      qqApiToken: qqApiToken ?? this.qqApiToken,
      wxCliPath: wxCliPath ?? this.wxCliPath,
      scanDays: scanDays ?? this.scanDays,
      courseLongScanDays: courseLongScanDays ?? this.courseLongScanDays,
      enableAi: enableAi ?? this.enableAi,
      aiBaseUrl: aiBaseUrl ?? this.aiBaseUrl,
      aiApiKey: aiApiKey ?? this.aiApiKey,
      aiModel: aiModel ?? this.aiModel,
      blockedGroupKeywords: blockedGroupKeywords ?? this.blockedGroupKeywords,
      darkMode: darkMode ?? this.darkMode,
      autoExtractOnQqNotification:
          autoExtractOnQqNotification ?? this.autoExtractOnQqNotification,
    );
  }

  Map<String, dynamic> toJson() => {
        'qqApiUrl': qqApiUrl,
        'qqApiToken': qqApiToken,
        'wxCliPath': wxCliPath,
        'scanDays': scanDays,
        'courseLongScanDays': courseLongScanDays,
        'enableAi': enableAi,
        'aiBaseUrl': aiBaseUrl,
        'aiApiKey': aiApiKey,
        'aiModel': aiModel,
        'blockedGroupKeywords': blockedGroupKeywords,
        'darkMode': darkMode,
        'autoExtractOnQqNotification': autoExtractOnQqNotification,
      };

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
      enableAi: (json['enableAi'] as bool?) ?? true,
      aiBaseUrl:
          (json['aiBaseUrl'] as String?) ?? 'https://api.deepseek.com/v1',
      aiApiKey: (json['aiApiKey'] as String?) ?? '',
      aiModel: (json['aiModel'] as String?) ?? 'deepseek-chat',
      blockedGroupKeywords: blocked,
      darkMode: (json['darkMode'] as bool?) ?? false,
      autoExtractOnQqNotification:
          (json['autoExtractOnQqNotification'] as bool?) ?? true,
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
