import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'models/task_models.dart';
import 'services/android_qq_bridge.dart';
import 'services/cloud_sync_service.dart';
import 'services/llm_extractor.dart';
import 'services/rule_extractor.dart';
import 'services/storage_service.dart';
import 'services/sync_service.dart';
import 'utils/date_helpers.dart';
import 'widgets/mobile_shell.dart';
import 'widgets/expressive_theme.dart';
import 'widgets/new_task_dialog.dart';
import 'widgets/settings_dialog.dart';
import 'widgets/surface_style.dart';
import 'widgets/task_inspector.dart';
import 'widgets/timeline_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TaskLineApp());
}

class TaskLineApp extends StatefulWidget {
  const TaskLineApp({super.key});

  @override
  State<TaskLineApp> createState() => _TaskLineAppState();
}

class _TaskLineAppState extends State<TaskLineApp> with WidgetsBindingObserver {
  final StorageService _storage = StorageService();
  final SyncService _syncService = SyncService();

  bool _loading = true;
  bool _syncing = false;
  String _syncProgress = '';

  List<TodoTask> _tasks = [];
  List<CapturedQqNotification> _inbox = [];
  Set<String> _dismissedFingerprints = {};
  AppSettings _settings = const AppSettings();
  DateTime? _lastSyncTime;
  String _lastSyncSummary = '';
  ChannelHealth _health = const ChannelHealth();

  bool _androidNotifGranted = false;
  bool _androidPostNotifGranted = true;
  bool _androidExactAlarmGranted = true;
  int _scheduledReminderCount = 0;
  KeepAliveStatus _keepAliveStatus = const KeepAliveStatus();
  StreamSubscription<AndroidLiveEvent>? _qqSub;

  bool _cloudSyncing = false;
  DateTime? _lastCloudSyncAt;
  String _lastCloudSyncNote = '';
  Timer? _cloudPushDebounce;

  TimelineNavFilter _navFilter = TimelineNavFilter.all;
  TaskSource? _sourceFilter;
  String _searchQuery = '';
  String? _selectedTaskId;

  final TextEditingController _searchCtrl = TextEditingController();
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _qqSub?.cancel();
    _cloudPushDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && Platform.isAndroid) {
      _refreshAndroidState();
    }
  }

  Future<void> _bootstrap() async {
    final snap = await _storage.load();
    if (!mounted) return;
    setState(() {
      _tasks = snap.tasks;
      _inbox = snap.capturedInbox;
      _dismissedFingerprints = snap.dismissedFingerprints;
      _settings = snap.settings;
      _lastSyncTime = snap.lastSyncTime;
      _lastSyncSummary = snap.lastSyncSummary;
      _loading = false;
    });

    if (Platform.isAndroid) {
      _startAndroidQqListener();
      await _refreshAndroidState();
    } else {
      _refreshHealth();
    }
  }

  void _startAndroidQqListener() {
    _qqSub?.cancel();
    _qqSub = AndroidQqBridge.liveEvents().listen((event) {
      if (event.backgroundResultsReady) {
        _drainBackgroundResults(showSummaryToast: true);
      } else if (event.notification != null) {
        _handleIncomingQqNotification(event.notification!);
      }
    });
  }

  Future<void> _refreshAndroidState() async {
    await AndroidQqBridge.setKeepAliveEnabled(_settings.keepAliveEnabled);
    final listenerGranted =
        await AndroidQqBridge.isNotificationPermissionGranted();
    if (listenerGranted) {
      await AndroidQqBridge.requestNotificationListenerRebind();
    }
    final postGranted =
        await AndroidQqBridge.isPostNotificationPermissionGranted();
    final exactAlarmGranted =
        await AndroidQqBridge.isExactAlarmPermissionGranted();
    final keepAliveStatus = await AndroidQqBridge.getKeepAliveStatus();

    await _drainBackgroundResults(showSummaryToast: false);

    final queued = await AndroidQqBridge.drainCapturedQueue();
    final shared = await AndroidQqBridge.consumeSharedText();

    if (!mounted) return;
    final existingIds = _inbox.map((e) => e.id).toSet();
    final fresh = queued
        .where((q) => !existingIds.contains(q.id) && !_isBlockedGroup(q.chatName))
        .toList();

    setState(() {
      _androidNotifGranted = listenerGranted;
      _androidPostNotifGranted = postGranted;
      _androidExactAlarmGranted = exactAlarmGranted;
      _keepAliveStatus = keepAliveStatus;
      if (fresh.isNotEmpty) {
        _inbox = [...fresh.reversed, ..._inbox].take(120).toList();
      }
    });

    if (fresh.isNotEmpty) {
      await _persist();
      if (_settings.autoExtractOnQqNotification && _settings.hasAiCapability) {
        await _extractQqInboxItems(fresh);
      }
    } else {
      await _syncAndroidReminders();
    }

    if (shared != null && shared.isNotEmpty) {
      await _ingestManualQqText('分享导入', shared, TaskSource.qq);
    }

    // Silent catch-up sync with PC collector if paired (throttled to every 2 minutes)
    if (_settings.isCloudPaired && !_cloudSyncing) {
      final last = _lastCloudSyncAt;
      if (last == null ||
          DateTime.now().difference(last) >= const Duration(minutes: 2)) {
        unawaited(_syncWithCloud(showToast: false));
      }
    }
  }

  Future<void> _drainBackgroundResults({bool showSummaryToast = false}) async {
    if (!Platform.isAndroid) return;
    final batch = await AndroidQqBridge.drainBackgroundResults();
    if (batch.isEmpty || !mounted) return;

    final existingTaskIds = _tasks.map((t) => t.id).toSet();
    final existingFps =
        _tasks.map((t) => t.fingerprint).where((f) => f.isNotEmpty).toSet();
    final newTasks = <TodoTask>[];

    for (final raw in batch.rawTasks) {
      try {
        final t = TodoTask.fromJson(raw);
        if (t.title.trim().isEmpty) continue;
        if (existingTaskIds.contains(t.id)) continue;
        if (t.fingerprint.isNotEmpty &&
            (existingFps.contains(t.fingerprint) ||
                _dismissedFingerprints.contains(t.fingerprint))) {
          continue;
        }
        newTasks.add(t);
        existingTaskIds.add(t.id);
        if (t.fingerprint.isNotEmpty) existingFps.add(t.fingerprint);
      } catch (_) {}
    }

    final existingInboxIds = _inbox.map((e) => e.id).toSet();
    final freshInbox = batch.processedInbox
        .where((e) => !existingInboxIds.contains(e.id))
        .toList();

    if (newTasks.isEmpty && freshInbox.isEmpty) return;

    setState(() {
      if (newTasks.isNotEmpty) {
        _tasks = [...newTasks.reversed, ..._tasks];
        _lastSyncTime = DateTime.now();
        _lastSyncSummary = '后台 DeepSeek 新增 ${newTasks.length} 条';
      }
      if (freshInbox.isNotEmpty) {
        _inbox = [...freshInbox.reversed, ..._inbox].take(120).toList();
      }
    });
    await _persist();
    if (showSummaryToast && newTasks.isNotEmpty) {
      _showToast('📌 后台已自动提炼 ${newTasks.length} 条新待办并排入时间线！');
    }
  }

  Future<void> _syncAndroidReminders() async {
    if (!Platform.isAndroid) return;
    final payload = _tasks
        .where((t) => !t.isCompleted && t.dueDate != null)
        .map((t) => {
              'id': t.id,
              'title': t.title,
              'summary': t.summary,
              'dueLabel': t.dueLabel,
              'chatName': t.chatName,
              'dueMillis': t.dueDate!.millisecondsSinceEpoch,
            })
        .toList();

    final count = await AndroidQqBridge.syncDeadlineReminders(
      enabled: _settings.deadlineReminderEnabled,
      leadMinutes: _settings.deadlineReminderMinutes,
      tasks: payload,
    );
    if (!mounted) return;
    if (count != _scheduledReminderCount) {
      setState(() => _scheduledReminderCount = count);
    }
  }

  Future<void> _requestPostNotifPermission() async {
    final granted = await AndroidQqBridge.requestPostNotificationPermission();
    if (!mounted) return;
    setState(() => _androidPostNotifGranted = granted);
    if (granted) {
      await _syncAndroidReminders();
      _showToast('✅ 已开启系统通知权限！新作业和截止前提醒都将自动弹窗');
    } else {
      await AndroidQqBridge.openAppNotificationSettings();
    }
  }

  Future<void> _sendTestNotification() async {
    if (!_androidPostNotifGranted) {
      final granted = await AndroidQqBridge.requestPostNotificationPermission();
      if (!mounted) return;
      setState(() => _androidPostNotifGranted = granted);
      if (!granted) {
        _showToast('请先在系统设置中开启「拾务 QQ」的通知权限');
        await AndroidQqBridge.openAppNotificationSettings();
        return;
      }
    }
    final ok = await AndroidQqBridge.showTestNotification();
    _showToast(ok ? '已发送测试弹窗，请看手机顶部通知栏！' : '通知发送失败，请检查系统通知权限');
  }

  Future<void> _scheduleTestReminder() async {
    if (!_androidPostNotifGranted) {
      final granted = await AndroidQqBridge.requestPostNotificationPermission();
      if (!mounted) return;
      setState(() => _androidPostNotifGranted = granted);
      if (!granted) {
        _showToast('请先开启系统通知权限再测试定时提醒');
        await AndroidQqBridge.openAppNotificationSettings();
        return;
      }
    }
    final triggerAt = await AndroidQqBridge.scheduleTestReminder(seconds: 10);
    if (triggerAt != null) {
      _showToast('⏰ 已预约 10 秒后的截止定时弹窗！现在可以锁屏或切回桌面观察');
    } else {
      _showToast('预约定时测试失败，请检查系统权限');
    }
  }

  Future<void> _requestIgnoreBatteryOptimizations() async {
    await AndroidQqBridge.requestIgnoreBatteryOptimizations();
    await _refreshAndroidState();
  }

  Future<void> _openOemAutoStartSettings() async {
    final ok = await AndroidQqBridge.openOemAutoStartSettings();
    if (!ok) {
      _showToast('无法直接打开系统自启动设置，请在应用详情中手动允许自启动与后台运行');
    }
  }

  Future<void> _toggleKeepAlive(bool enabled) async {
    setState(() {
      _settings = _settings.copyWith(keepAliveEnabled: enabled);
    });
    await _persist();
    if (Platform.isAndroid) {
      await AndroidQqBridge.setKeepAliveEnabled(enabled);
      final status = await AndroidQqBridge.getKeepAliveStatus();
      if (!mounted) return;
      setState(() => _keepAliveStatus = status);
    }
    _showToast(enabled ? '✅ 已开启后台常驻保活服务' : '已关闭后台常驻保活服务');
  }

  Future<void> _handleIncomingQqNotification(
      CapturedQqNotification notif) async {
    if (_isBlockedGroup(notif.chatName)) return;
    if (_inbox.any((e) => e.id == notif.id)) return;

    setState(() {
      _inbox = [notif, ..._inbox].take(120).toList();
    });
    await _persist();

    if (_settings.autoExtractOnQqNotification &&
        _settings.hasAiCapability &&
        !_syncing) {
      await _extractQqInboxItems([notif]);
    }
  }

  bool _isBlockedGroup(String chatName) {
    for (final k in _settings.blockedGroupKeywords) {
      if (k.trim().isNotEmpty && chatName.contains(k.trim())) return true;
    }
    return false;
  }

  Future<void> _extractQqInboxItems(
      List<CapturedQqNotification> targets) async {
    if (_syncing || targets.isEmpty) return;

    final hasPersonalKey = _settings.aiApiKey.trim().isNotEmpty;
    final useAi = _settings.hasAiCapability;
    setState(() {
      _syncing = true;
      _syncProgress = hasPersonalKey
          ? '正在调用 DeepSeek (${_settings.aiModel}) 提炼 ${targets.length} 条通知…'
          : (useAi
              ? '正在调用免费云端 AI 提炼 ${targets.length} 条通知…'
              : '正在用本地规则引擎提炼…');
    });

    try {
      List<TodoTask> added = [];
      String resultLabel = '已提炼';

      if (useAi) {
        try {
          added = await LlmExtractor.extractFromQqNotifications(
            settings: _settings,
            notifications: targets,
            existingTasks: _tasks,
            dismissedFingerprints: _dismissedFingerprints,
          );
          final labelPrefix = hasPersonalKey ? 'DeepSeek' : '云端 AI';
          resultLabel = added.isNotEmpty
              ? '$labelPrefix 新增 ${added.length} 条'
              : '$labelPrefix 判定无待办';
        } catch (aiErr) {
          // Graceful fallback to local rules if cloud AI quota or network fails
          final candidates = targets
              .map((n) => CandidateMessage(
                    source: n.isWechat ? TaskSource.wechat : TaskSource.qq,
                    chatName: n.chatName,
                    chatId: n.chatName,
                    sender: n.sender,
                    timestamp: n.timestamp,
                    text: n.content,
                    isAtAll: n.isAtAll,
                  ))
              .toList();
          added = RuleExtractor.extractTasks(
            candidates,
            existingTasks: _tasks,
            dismissedFingerprints: _dismissedFingerprints,
          );
          resultLabel = added.isNotEmpty
              ? '规则兜底新增 ${added.length} 条'
              : '规则兜底无待办（AI暂不可用）';
          if (hasPersonalKey) rethrow;
          debugPrint('Cloud AI fallback to rules: $aiErr');
        }
      } else {
        final candidates = targets
            .map((n) => CandidateMessage(
                  source: n.isWechat ? TaskSource.wechat : TaskSource.qq,
                  chatName: n.chatName,
                  chatId: n.chatName,
                  sender: n.sender,
                  timestamp: n.timestamp,
                  text: n.content,
                  isAtAll: n.isAtAll,
                ))
            .toList();
        added = RuleExtractor.extractTasks(
          candidates,
          existingTasks: _tasks,
          dismissedFingerprints: _dismissedFingerprints,
        );
        resultLabel =
            added.isNotEmpty ? '规则新增 ${added.length} 条' : '规则判定无待办';
      }

      final targetIds = targets.map((e) => e.id).toSet();
      if (!mounted) return;
      setState(() {
        if (added.isNotEmpty) {
          _tasks = [...added, ..._tasks];
        }
        _inbox = _inbox
            .map((e) => targetIds.contains(e.id)
                ? e.copyWith(processed: true, extractResultNote: resultLabel)
                : e)
            .toList();
        _lastSyncTime = DateTime.now();
        _lastSyncSummary = resultLabel;
        _syncing = false;
        _syncProgress = '';
      });
      await _persist();
      if (added.isNotEmpty) _scheduleCloudPush();
      if (Platform.isAndroid &&
          added.isNotEmpty &&
          _settings.notifyOnNewTask) {
        await AndroidQqBridge.showNewTasksNotification(
          added
              .map((t) => {
                    'id': t.id,
                    'title': t.title,
                    'summary': t.summary,
                    'dueLabel': t.dueLabel,
                    'chatName': t.chatName,
                  })
              .toList(),
        );
      }
      _showToast(added.isNotEmpty
          ? '✅ 已提取 ${added.length} 条新待办到时间线！'
          : '分析完成：未发现新的截止任务（$resultLabel）');

      // Auto-drain any burst QQ notifications that arrived while AI was busy
      if (Platform.isAndroid &&
          _settings.autoExtractOnQqNotification &&
          _settings.hasAiCapability) {
        final remaining = _inbox
            .where((e) => !e.processed && !e.id.startsWith('sim_'))
            .toList();
        if (remaining.isNotEmpty && mounted) {
          Future.delayed(const Duration(milliseconds: 800), () {
            if (mounted && !_syncing) {
              _extractQqInboxItems(remaining);
            }
          });
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _syncProgress = '';
      });
      _showToast('AI 提炼失败：$e');
    }
  }

  Future<void> _ingestManualQqText(
    String chatName,
    String text, [
    TaskSource source = TaskSource.qq,
  ]) async {
    final now = DateTime.now();
    final isWechat = source == TaskSource.wechat;
    final item = CapturedQqNotification(
      id: 'paste_${now.millisecondsSinceEpoch}',
      source: isWechat ? 'wechat' : 'qq',
      packageName: isWechat ? 'com.tencent.mm' : 'com.tencent.mobileqq',
      chatName: chatName,
      sender: chatName,
      content: text,
      rawText: text,
      timestamp: now,
      isAtAll: text.contains('@全体成员') ||
          text.contains('@所有人') ||
          text.contains('[群公告]'),
      hasAttachment: text.contains('[图片') ||
          text.contains('[文件') ||
          text.contains('[小程序') ||
          text.contains('[链接'),
    );
    setState(() {
      _inbox = [item, ..._inbox].take(120).toList();
    });
    await _persist();
    await _extractQqInboxItems([item]);
  }

  void _simulateQqNotification({bool isWechat = false}) {
    final now = DateTime.now();
    final sample = isWechat
        ? CapturedQqNotification(
            id: 'sim_wx_${now.millisecondsSinceEpoch}',
            source: 'wechat',
            packageName: 'com.tencent.mm',
            chatName: '班委与学工通知群',
            sender: '辅导员',
            content:
                '@所有人 请各位同学在明天下午17:00前完成本学期综测信息核对表填写，并把纸质版签字后交至学院楼208办公室，逾期将影响评奖评优。',
            rawText:
                '@所有人 请各位同学在明天下午17:00前完成本学期综测信息核对表填写，并把纸质版签字后交至学院楼208办公室，逾期将影响评奖评优。',
            timestamp: now,
            isAtAll: true,
          )
        : CapturedQqNotification(
            id: 'sim_${now.millisecondsSinceEpoch}',
            source: 'qq',
            packageName: 'com.tencent.mobileqq',
            chatName: '近代物理实验课程群',
            sender: '实验指导老师',
            content:
                '@全体成员 各位同学注意，本周三下午14:30在理科楼B520做电子自旋共振实验，请提前写好预习报告并带好坐标纸；上周实验报告请在本周五18:00前统一交到课代表处。',
            rawText:
                '@全体成员 各位同学注意，本周三下午14:30在理科楼B520做电子自旋共振实验，请提前写好预习报告并带好坐标纸；上周实验报告请在本周五18:00前统一交到课代表处。',
            timestamp: now,
            isAtAll: true,
          );
    setState(() {
      _inbox = [sample, ..._inbox].take(120).toList();
    });
    _persist();
    _showToast(
      isWechat
          ? '已模拟捕获一条微信群通知，点击「DeepSeek 提炼」即可实测！'
          : '已模拟捕获一条 QQ 群通知，点击「DeepSeek 提炼」即可实测！',
    );
  }

  void _clearProcessedInbox() {
    setState(() {
      _inbox = _inbox.where((e) => !e.processed).toList();
    });
    _persist();
  }

  Future<void> _persist() async {
    await _storage.save(AppStateSnapshot(
      tasks: _tasks,
      dismissedFingerprints: _dismissedFingerprints,
      settings: _settings,
      lastSyncTime: _lastSyncTime,
      lastSyncSummary: _lastSyncSummary,
      capturedInbox: _inbox,
    ));
    if (Platform.isAndroid) {
      await _syncAndroidReminders();
    }
  }

  Future<void> _refreshHealth() async {
    final h = await _syncService.checkHealth(_settings);
    if (!mounted) return;
    setState(() => _health = h);
  }

  Future<void> _runSync() async {
    if (_syncing) return;
    setState(() {
      _syncing = true;
      _syncProgress = '准备连接本地 QQ / 微信只读通道…';
    });

    try {
      final res = await _syncService.syncAll(
        settings: _settings,
        existingTasks: _tasks,
        dismissedFingerprints: _dismissedFingerprints,
        onProgress: (msg) {
          if (mounted) setState(() => _syncProgress = msg);
        },
      );

      if (!mounted) return;
      setState(() {
        _tasks = [...res.newlyAdded, ..._tasks];
        _lastSyncTime = DateTime.now();
        _lastSyncSummary = res.summary;
        _syncing = false;
        _syncProgress = '';
      });
      await _persist();
      await _refreshHealth();

      final toastMsg = res.warning != null
          ? '${res.summary}（${res.warning}）'
          : res.summary;
      _showToast(toastMsg);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _syncProgress = '';
      });
      _showToast('同步失败：$e');
    }
  }

  void _showToast(String message) {
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(message, style: const TextStyle(fontSize: 13)),
          duration: const Duration(seconds: 4),
        ),
      );
  }

  void _scheduleCloudPush() {
    if (!_settings.isCloudPaired) return;
    _cloudPushDebounce?.cancel();
    _cloudPushDebounce = Timer(const Duration(seconds: 2), () {
      if (mounted && !_cloudSyncing) {
        unawaited(_syncWithCloud(showToast: false));
      }
    });
  }

  Future<void> _claimCloudPairCode(String code, {String? customUrl}) async {
    if (_cloudSyncing) return;
    setState(() => _cloudSyncing = true);
    try {
      final targetUrl = (customUrl != null && customUrl.trim().isNotEmpty)
          ? customUrl.trim()
          : _settings.cloudSyncUrl;
      final token = await CloudSyncService.claimPairingCode(
        code: code,
        cloudUrl: targetUrl,
      );
      if (!mounted) return;
      setState(() {
        _settings = _settings.copyWith(
          cloudSyncEnabled: true,
          cloudSyncUrl: targetUrl,
          cloudSyncToken: token,
        );
        _cloudSyncing = false;
      });
      await _persist();
      await _syncWithCloud(showToast: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _cloudSyncing = false);
      _showToast('配对失败：${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  Future<void> _syncWithCloud({bool showToast = false}) async {
    if (!_settings.isCloudPaired || _cloudSyncing) return;
    setState(() => _cloudSyncing = true);
    try {
      final res = await CloudSyncService.syncWithCloud(
        settings: _settings,
        localTasks: _tasks,
        dismissedFingerprints: _dismissedFingerprints,
      );
      if (!mounted) return;
      final now = DateTime.now();
      final note = res.newlyPulledFromPc > 0
          ? '已从电脑端补漏 ${res.newlyPulledFromPc} 条新待办'
          : '已与电脑端双向同步（无漏抓）';
      setState(() {
        _tasks = res.mergedTasks;
        _dismissedFingerprints = res.dismissedFingerprints;
        _settings = _settings.copyWith(
          blockedGroupKeywords: res.blockedGroupKeywords,
        );
        _lastCloudSyncAt = now;
        _lastCloudSyncNote = note;
        _cloudSyncing = false;
      });
      await _persist();
      if (showToast || res.newlyPulledFromPc > 0) {
        _showToast('☁️ $note');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cloudSyncing = false;
        _lastCloudSyncNote =
            '上次同步失败：${e.toString().replaceFirst('Exception: ', '')}';
      });
      if (showToast) {
        _showToast('云端补漏同步失败：${e.toString().replaceFirst('Exception: ', '')}');
      }
    }
  }

  void _disconnectCloudSync() {
    setState(() {
      _settings = _settings.copyWith(
        cloudSyncEnabled: false,
        cloudSyncToken: '',
      );
      _lastCloudSyncNote = '已解除与电脑端联动，当前独立运行';
    });
    _persist();
    _showToast('已解除电脑端联动，安卓端继续独立运行');
  }

  void _toggleComplete(TodoTask task) {
    final now = DateTime.now();
    final nextDone = !task.isCompleted;
    _updateTask(task.copyWith(
      isCompleted: nextDone,
      completedAt: nextDone ? now : null,
      clearCompletedAt: !nextDone,
      updatedAt: now,
    ));
  }

  void _updateTask(TodoTask updated) {
    final stamped = updated.copyWith(updatedAt: DateTime.now());
    setState(() {
      _tasks = _tasks.map((t) => t.id == stamped.id ? stamped : t).toList();
    });
    _persist();
    _scheduleCloudPush();
  }

  void _deleteTask(TodoTask task) {
    setState(() {
      _tasks = _tasks.where((t) => t.id != task.id).toList();
      if (task.fingerprint.isNotEmpty) {
        _dismissedFingerprints.add(task.fingerprint);
      }
      if (_selectedTaskId == task.id) _selectedTaskId = null;
    });
    _persist();
    _scheduleCloudPush();
    _showToast('已移除「${task.title}」，后续同步将不再重复提取');
  }

  void _blockGroup(String groupKeyword) {
    final kw = groupKeyword.trim();
    if (kw.isEmpty) return;
    final nextBlocked = List<String>.from(_settings.blockedGroupKeywords);
    if (!nextBlocked.contains(kw)) nextBlocked.insert(0, kw);
    setState(() {
      _settings = _settings.copyWith(blockedGroupKeywords: nextBlocked);
      final removed = _tasks.where((t) => t.chatName.contains(kw)).toList();
      for (final r in removed) {
        if (r.fingerprint.isNotEmpty) _dismissedFingerprints.add(r.fingerprint);
      }
      _tasks = _tasks.where((t) => !t.chatName.contains(kw)).toList();
      _inbox = _inbox.where((n) => !n.chatName.contains(kw)).toList();
      _selectedTaskId = null;
    });
    _persist();
    _scheduleCloudPush();
    _showToast('已屏蔽群聊关键词「$kw」并清理相关待办');
  }

  void _addManualTask(TodoTask task) {
    final stamped = task.copyWith(updatedAt: DateTime.now());
    setState(() {
      _tasks = [stamped, ..._tasks];
      _selectedTaskId = stamped.id;
    });
    _persist();
    _scheduleCloudPush();
    _showToast('已添加「${stamped.title}」到时间线');
  }

  void _updateSettings(AppSettings next) {
    final keepAliveChanged = next.keepAliveEnabled != _settings.keepAliveEnabled;
    setState(() => _settings = next);
    _persist();
    if (Platform.isAndroid && keepAliveChanged) {
      unawaited(AndroidQqBridge.setKeepAliveEnabled(next.keepAliveEnabled).then((_) async {
        final status = await AndroidQqBridge.getKeepAliveStatus();
        if (mounted) setState(() => _keepAliveStatus = status);
      }));
    } else if (!Platform.isAndroid) {
      _refreshHealth();
    }
    _showToast('设置已保存');
  }

  List<TodoTask> get _filteredTasks {
    return _tasks.where((t) {
      if (_navFilter == TimelineNavFilter.completed) {
        if (!t.isCompleted) return false;
      } else {
        if (t.isCompleted) return false;
      }

      if (_sourceFilter != null && t.source != _sourceFilter) {
        return false;
      }

      if (_navFilter == TimelineNavFilter.urgentTwoDays) {
        if (t.dueDate == null) return false;
        if (DateHelpers.dayDiffFromToday(t.dueDate!) > 1) return false;
      } else if (_navFilter == TimelineNavFilter.thisWeek) {
        if (t.dueDate == null) return false;
        final diff = DateHelpers.dayDiffFromToday(t.dueDate!);
        if (diff > 7) return false;
      } else if (_navFilter == TimelineNavFilter.later) {
        if (t.dueDate != null && DateHelpers.dayDiffFromToday(t.dueDate!) <= 7) {
          return false;
        }
      }

      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        final blob =
            '${t.title} ${t.summary} ${t.chatName} ${t.sender} ${t.category.label}'
                .toLowerCase();
        if (!blob.contains(q)) return false;
      }

      return true;
    }).toList();
  }

  int _countForFilter(TimelineNavFilter filter) {
    return _tasks.where((t) {
      if (filter == TimelineNavFilter.completed) return t.isCompleted;
      if (t.isCompleted) return false;
      switch (filter) {
        case TimelineNavFilter.all:
          return true;
        case TimelineNavFilter.urgentTwoDays:
          return t.dueDate != null &&
              DateHelpers.dayDiffFromToday(t.dueDate!) <= 1;
        case TimelineNavFilter.thisWeek:
          return t.dueDate != null &&
              DateHelpers.dayDiffFromToday(t.dueDate!) <= 7;
        case TimelineNavFilter.later:
          return t.dueDate == null ||
              DateHelpers.dayDiffFromToday(t.dueDate!) > 7;
        case TimelineNavFilter.completed:
          return t.isCompleted;
      }
    }).length;
  }

  String _navTitle(TimelineNavFilter f) {
    switch (f) {
      case TimelineNavFilter.all:
        return '全部时间线';
      case TimelineNavFilter.urgentTwoDays:
        return '今明紧急截止';
      case TimelineNavFilter.thisWeek:
        return '本周待办';
      case TimelineNavFilter.later:
        return '本月及持续跟进';
      case TimelineNavFilter.completed:
        return '已完成事项';
    }
  }

  TodoTask? get _selectedTask {
    if (_selectedTaskId == null) return null;
    for (final t in _tasks) {
      if (t.id == _selectedTaskId) return t;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final dark = _settings.darkMode;
    final isGlass = _settings.uiStyle == UiStyle.liquidGlass;
    final expressive = Platform.isAndroid && !isGlass;
    final lightScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF1677FF),
      brightness: Brightness.light,
    );
    final darkScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3B82F6),
      brightness: Brightness.dark,
    );

    return MaterialApp(
      title: Platform.isAndroid ? '拾务' : '拾务 · TaskLine',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messengerKey,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      theme: expressive ? expressiveMobileTheme(Brightness.light) : ThemeData(
        useMaterial3: true,
        colorScheme: lightScheme,
        scaffoldBackgroundColor: lightScheme.surface,
        bottomSheetTheme: isGlass ? const GlassColors(false).sheetTheme : null,
        fontFamily: Platform.isMacOS ? '.AppleSystemUIFont' : null,
      ),
      darkTheme: expressive ? expressiveMobileTheme(Brightness.dark) : ThemeData(
        useMaterial3: true,
        colorScheme: darkScheme,
        scaffoldBackgroundColor: darkScheme.surface,
        bottomSheetTheme: isGlass ? const GlassColors(true).sheetTheme : null,
        fontFamily: Platform.isMacOS ? '.AppleSystemUIFont' : null,
      ),
      builder: (context, navigator) => GlassSettingsScope(
        settings: _settings.glassSettings,
        child: TaskLineGlassHost(enabled: isGlass, child: navigator!),
      ),
      home: Builder(
        builder: (innerContext) {
          if (_loading) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          final width = MediaQuery.of(innerContext).size.width;
          if (Platform.isAndroid || width < 780) {
            return MobileShell(
              tasks: _tasks,
              inbox: _inbox,
              settings: _settings,
              notificationPermissionGranted: _androidNotifGranted,
              postNotificationPermissionGranted: _androidPostNotifGranted,
              exactAlarmPermissionGranted: _androidExactAlarmGranted,
              scheduledReminderCount: _scheduledReminderCount,
              keepAliveStatus: _keepAliveStatus,
              onRequestIgnoreBatteryOptimizations:
                  _requestIgnoreBatteryOptimizations,
              onOpenOemAutoStartSettings: _openOemAutoStartSettings,
              onOpenAppDetailsSettings: () =>
                  AndroidQqBridge.openAppDetailsSettings(),
              onToggleKeepAlive: _toggleKeepAlive,
              extracting: _syncing,
              extractStatus: _syncProgress,
              navFilter: _navFilter,
              sourceFilter: _sourceFilter,
              onNavFilterChanged: (f) => setState(() => _navFilter = f),
              onSourceFilterChanged: (s) => setState(() => _sourceFilter = s),
              onToggleComplete: _toggleComplete,
              onUpdateTask: _updateTask,
              onDeleteTask: _deleteTask,
              onAddManualTask: _addManualTask,
              onBlockGroup: _blockGroup,
              onSaveSettings: _updateSettings,
              onRefreshPermission: _refreshAndroidState,
              onOpenPermissionSettings: () =>
                  AndroidQqBridge.openNotificationListenerSettings(),
              onRequestPostNotificationPermission: _requestPostNotifPermission,
              onOpenAppNotificationSettings: () =>
                  AndroidQqBridge.openAppNotificationSettings(),
              onOpenExactAlarmSettings: () =>
                  AndroidQqBridge.openExactAlarmSettings(),
              onSendTestNotification: _sendTestNotification,
              onScheduleTestReminder: _scheduleTestReminder,
              onExtractNotifications: _extractQqInboxItems,
              onIngestManualQqText: _ingestManualQqText,
              onSimulateQqNotification: () =>
                  _simulateQqNotification(isWechat: false),
              onSimulateWechatNotification: () =>
                  _simulateQqNotification(isWechat: true),
              onClearProcessedInbox: _clearProcessedInbox,
              cloudSyncing: _cloudSyncing,
              lastCloudSyncNote: _lastCloudSyncNote,
              onClaimCloudPairCode: (code, url) =>
                  _claimCloudPairCode(code, customUrl: url),
              onSyncWithCloud: () => _syncWithCloud(showToast: true),
              onDisconnectCloudSync: _disconnectCloudSync,
            );
          }
          return _buildDesktopScaffold(innerContext);
        },
      ),
    );
  }

  Widget _buildDesktopScaffold(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final sidebarBg =
        isDark ? const Color(0xFF11141B) : const Color(0xFFFFFFFF);
    final borderColor =
        isDark ? const Color(0xFF242A38) : const Color(0xFFE6EAF0);

    final timelineGroups = DateHelpers.groupIntoTimeline(_filteredTasks);
    final selected = _selectedTask;

    return TaskLineBackdrop(
      style: _settings.uiStyle,
      isDark: isDark,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Row(
        children: [
          Container(
            width: 248,
            decoration: BoxDecoration(
              color: sidebarBg,
              border: Border(right: BorderSide(color: borderColor)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 20, 16, 14),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF2563EB), Color(0xFF0EA5E9)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.timeline_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '拾务 TaskLine',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                            ),
                            Text(
                              'QQ & 微信时间线',
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: InkWell(
                    onTap: _refreshHealth,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1A1F2B)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        children: [
                          _ChannelDotRow(
                            label: 'QQ',
                            online: _health.qqOnline,
                            info: _health.qqInfo,
                          ),
                          const SizedBox(height: 5),
                          _ChannelDotRow(
                            label: '微信',
                            online: _health.wechatReady,
                            info: _health.wechatInfo,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Text(
                    '时间线视图',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                _SidebarNavTile(
                  icon: Icons.view_timeline_rounded,
                  label: '全部时间线',
                  count: _countForFilter(TimelineNavFilter.all),
                  selected: _navFilter == TimelineNavFilter.all,
                  onTap: () =>
                      setState(() => _navFilter = TimelineNavFilter.all),
                ),
                _SidebarNavTile(
                  icon: Icons.local_fire_department_rounded,
                  label: '今明紧急',
                  count: _countForFilter(TimelineNavFilter.urgentTwoDays),
                  badgeColor: const Color(0xFFE5484D),
                  selected: _navFilter == TimelineNavFilter.urgentTwoDays,
                  onTap: () => setState(
                      () => _navFilter = TimelineNavFilter.urgentTwoDays),
                ),
                _SidebarNavTile(
                  icon: Icons.date_range_rounded,
                  label: '本周待办',
                  count: _countForFilter(TimelineNavFilter.thisWeek),
                  badgeColor: const Color(0xFFD97706),
                  selected: _navFilter == TimelineNavFilter.thisWeek,
                  onTap: () =>
                      setState(() => _navFilter = TimelineNavFilter.thisWeek),
                ),
                _SidebarNavTile(
                  icon: Icons.calendar_month_rounded,
                  label: '本月及持续跟进',
                  count: _countForFilter(TimelineNavFilter.later),
                  selected: _navFilter == TimelineNavFilter.later,
                  onTap: () =>
                      setState(() => _navFilter = TimelineNavFilter.later),
                ),
                _SidebarNavTile(
                  icon: Icons.task_alt_rounded,
                  label: '已完成',
                  count: _countForFilter(TimelineNavFilter.completed),
                  badgeColor: const Color(0xFF10B981),
                  selected: _navFilter == TimelineNavFilter.completed,
                  onTap: () =>
                      setState(() => _navFilter = TimelineNavFilter.completed),
                ),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Text(
                    '消息来源',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _SourceChip(
                        label: '全部',
                        selected: _sourceFilter == null,
                        onTap: () => setState(() => _sourceFilter = null),
                      ),
                      _SourceChip(
                        label: 'QQ',
                        dotColor: TaskSource.qq.color,
                        selected: _sourceFilter == TaskSource.qq,
                        onTap: () =>
                            setState(() => _sourceFilter = TaskSource.qq),
                      ),
                      _SourceChip(
                        label: '微信',
                        dotColor: TaskSource.wechat.color,
                        selected: _sourceFilter == TaskSource.wechat,
                        onTap: () =>
                            setState(() => _sourceFilter = TaskSource.wechat),
                      ),
                      _SourceChip(
                        label: '手动',
                        dotColor: TaskSource.manual.color,
                        selected: _sourceFilter == TaskSource.manual,
                        onTap: () =>
                            setState(() => _sourceFilter = TaskSource.manual),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: InkWell(
                    onTap: () => _openSettings(context, initialTab: 1),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: (_settings.enableAi &&
                                _settings.aiApiKey.isNotEmpty)
                            ? const Color(0xFF7C3AED).withValues(alpha: 0.1)
                            : (isDark
                                ? const Color(0xFF1A1F2B)
                                : const Color(0xFFF8FAFC)),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            (_settings.enableAi &&
                                    _settings.aiApiKey.isNotEmpty)
                                ? Icons.auto_awesome_rounded
                                : Icons.bolt_rounded,
                            size: 16,
                            color: (_settings.enableAi &&
                                    _settings.aiApiKey.isNotEmpty)
                                ? const Color(0xFF7C3AED)
                                : theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (_settings.enableAi &&
                                          _settings.aiApiKey.isNotEmpty)
                                      ? '规则 + AI 智能提炼'
                                      : '纯本地规则引擎',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  (_settings.enableAi &&
                                          _settings.aiApiKey.isNotEmpty)
                                      ? _settings.aiModel
                                      : '点击配置大模型 API',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Divider(height: 1, color: borderColor),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () => _openSettings(context),
                          icon: const Icon(Icons.tune_rounded, size: 16),
                          label: const Text('设置与屏蔽群',
                              style: TextStyle(fontSize: 12.5)),
                        ),
                      ),
                      IconButton(
                        tooltip: isDark ? '切换浅色模式' : '切换深色模式',
                        onPressed: () {
                          _updateSettings(
                            _settings.copyWith(darkMode: !_settings.darkMode),
                          );
                        },
                        icon: Icon(
                          isDark
                              ? Icons.light_mode_outlined
                              : Icons.dark_mode_outlined,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(26, 18, 24, 14),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF14171F)
                        : const Color(0xFFF6F7F9),
                    border: Border(bottom: BorderSide(color: borderColor)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _navTitle(_navFilter),
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${DateHelpers.formatFullHeaderDate(DateTime.now())}${_lastSyncTime != null ? '  ·  上次同步 ${DateHelpers.formatDateTime(_lastSyncTime!)}' : ''}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          SizedBox(
                            width: 220,
                            height: 36,
                            child: TextField(
                              controller: _searchCtrl,
                              onChanged: (v) => setState(() => _searchQuery = v),
                              style: const TextStyle(fontSize: 13),
                              decoration: InputDecoration(
                                hintText: '搜索任务、群名、课程…',
                                prefixIcon:
                                    const Icon(Icons.search_rounded, size: 17),
                                suffixIcon: _searchQuery.isNotEmpty
                                    ? IconButton(
                                        padding: EdgeInsets.zero,
                                        icon: const Icon(Icons.close_rounded,
                                            size: 15),
                                        onPressed: () {
                                          _searchCtrl.clear();
                                          setState(() => _searchQuery = '');
                                        },
                                      )
                                    : null,
                                filled: true,
                                fillColor: isDark
                                    ? const Color(0xFF1B202C)
                                    : Colors.white,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 0,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide(color: borderColor),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide(color: borderColor),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: () => _openNewTask(context),
                            icon: const Icon(Icons.add_rounded, size: 17),
                            label: const Text('新建'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton.icon(
                            onPressed: _syncing ? null : _runSync,
                            icon: _syncing
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded, size: 17),
                            label: Text(_syncing ? '同步中…' : '同步最新消息'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_syncing) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary
                                .withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                _syncProgress,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: theme.colorScheme.primary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else if (_lastSyncSummary.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          _lastSyncSummary,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: TimelineView(
                    groups: timelineGroups,
                    selectedTaskId: _selectedTaskId,
                    onSelectTask: (t) => setState(() {
                      _selectedTaskId = _selectedTaskId == t.id ? null : t.id;
                    }),
                    onToggleComplete: _toggleComplete,
                    onSyncPressed: _runSync,
                  ),
                ),
              ],
            ),
          ),
          if (selected != null)
            TaskInspector(
              task: selected,
              onClose: () => setState(() => _selectedTaskId = null),
              onUpdate: _updateTask,
              onDelete: () => _deleteTask(selected),
              onBlockGroup: _blockGroup,
            ),
        ],
      ),
      ),
    );
  }

  void _openSettings(BuildContext context, {int initialTab = 0}) {
    showDialog<void>(
      context: context,
      builder: (_) => SettingsDialog(
        initialSettings: _settings,
        initialTab: initialTab,
        onSave: _updateSettings,
      ),
    );
  }

  void _openNewTask(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => NewTaskDialog(onCreate: _addManualTask),
    );
  }
}

class _ChannelDotRow extends StatelessWidget {
  final String label;
  final bool online;
  final String info;

  const _ChannelDotRow({
    required this.label,
    required this.online,
    required this.info,
  });

  @override
  Widget build(BuildContext context) {
    final dotColor = online ? const Color(0xFF10B981) : const Color(0xFF94A3B8);
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Text(
          label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            info,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }
}

class _SidebarNavTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final int count;
  final Color? badgeColor;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarNavTile({
    required this.icon,
    required this.label,
    required this.count,
    this.badgeColor,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = selected
        ? theme.colorScheme.primary.withValues(alpha: isDark ? 0.2 : 0.1)
        : Colors.transparent;
    final fg = selected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurface;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            children: [
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ),
              if (count > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: (badgeColor ?? theme.colorScheme.onSurfaceVariant)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: badgeColor ?? theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  final String label;
  final Color? dotColor;
  final bool selected;
  final VoidCallback onTap;

  const _SourceChip({
    required this.label,
    this.dotColor,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary
                  .withValues(alpha: isDark ? 0.25 : 0.12)
              : (isDark ? const Color(0xFF1A1F2B) : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? theme.colorScheme.primary : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
