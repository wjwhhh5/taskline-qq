import 'dart:convert';
import 'dart:io';

import '../models/task_models.dart';
import 'android_qq_bridge.dart';
import 'seed_data.dart';

class StorageService {
  static const String _buildDefaultDeepSeekKey =
      String.fromEnvironment('DEFAULT_DEEPSEEK_KEY');
  static const bool _isShareBuild = bool.fromEnvironment('SHARE_BUILD');
  String? _resolvedPath;

  Future<String> _getStoragePath() async {
    if (_resolvedPath != null) return _resolvedPath!;
    if (Platform.isAndroid) {
      final dir = await AndroidQqBridge.getAppDataDir();
      if (dir != null && dir.isNotEmpty) {
        _resolvedPath = '$dir/taskline_state.json';
        return _resolvedPath!;
      }
      _resolvedPath = '${Directory.systemTemp.path}/taskline_state.json';
      return _resolvedPath!;
    }
    final home = Platform.environment['HOME'] ?? Directory.current.path;
    _resolvedPath = '$home/Documents/任务提取/data/taskline_state.json';
    return _resolvedPath!;
  }

  Future<AppStateSnapshot> load() async {
    final path = await _getStoragePath();
    final file = File(path);
    try {
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final map = jsonDecode(raw) as Map<String, dynamic>;
          var snap = AppStateSnapshot.fromJson(map);
          if (snap.settings.aiApiKey.trim().isEmpty &&
              _buildDefaultDeepSeekKey.isNotEmpty) {
            snap = AppStateSnapshot(
              tasks: snap.tasks,
              dismissedFingerprints: snap.dismissedFingerprints,
              settings: snap.settings.copyWith(
                enableAi: true,
                aiBaseUrl: 'https://api.deepseek.com/v1',
                aiModel: 'deepseek-chat',
                aiApiKey: _buildDefaultDeepSeekKey,
              ),
              lastSyncTime: snap.lastSyncTime,
              lastSyncSummary: snap.lastSyncSummary,
              capturedInbox: snap.capturedInbox,
            );
            await save(snap);
          }
          return snap;
        }
      }
    } catch (_) {
      // Fall back to seeded snapshot if state file is corrupted.
    }

    final List<TodoTask> initialTasks;
    if (_isShareBuild) {
      final now = DateTime.now();
      final tomorrow =
          DateTime(now.year, now.month, now.day).add(const Duration(days: 1, hours: 20));
      initialTasks = [
        TodoTask(
          id: 'welcome_step_1',
          title: '第 1 步：开启「QQ 通知使用权」自动抓取群作业',
          summary:
              '点击顶部「去授权」或底部「DeepSeek → 系统设置」，打开「拾务 QQ 通知监听」，并确认手机 QQ 已开启「通知显示消息内容」。',
          source: TaskSource.manual,
          chatName: '使用指南',
          chatId: 'guide',
          sender: '拾务 QQ',
          dueDate: DateTime(now.year, now.month, now.day, 22, 0),
          dueLabel: '新手引导',
          messageTime: now,
          category: TaskCategory.notice,
          priority: TaskPriority.urgent,
          fingerprint: 'welcome:step1',
        ),
        TodoTask(
          id: 'welcome_step_2',
          title: '第 2 步：去「QQ 捕获池」点一下模拟通知或粘贴 QQ 通知',
          summary:
              '已内置 DeepSeek 智能提炼，无需配置 Key。切换到下方「QQ 捕获池」可模拟群通知或粘贴真实 QQ 通知，体验 2 秒自动排入时间线！',
          source: TaskSource.qq,
          chatName: '功能演示',
          chatId: 'demo',
          sender: 'DeepSeek 引擎',
          dueDate: tomorrow,
          dueLabel: '体验样例',
          messageTime: now,
          category: TaskCategory.homework,
          priority: TaskPriority.normal,
          extractedByAi: true,
          fingerprint: 'welcome:step2',
        ),
      ];
    } else {
      final allSeeds = buildInitialSeedTasks();
      initialTasks = Platform.isAndroid
          ? allSeeds.where((t) => t.source == TaskSource.qq).toList()
          : allSeeds;
    }

    final initial = AppStateSnapshot(
      tasks: initialTasks,
      dismissedFingerprints: <String>{},
      settings: AppSettings(
        enableAi: Platform.isAndroid || _buildDefaultDeepSeekKey.isNotEmpty,
        aiBaseUrl: 'https://api.deepseek.com/v1',
        aiModel: 'deepseek-chat',
        aiApiKey: _buildDefaultDeepSeekKey,
      ),
      lastSyncTime: DateTime(2026, 12, 3, 18, 29),
      lastSyncSummary: Platform.isAndroid
          ? '已预载近期 QQ 课程待办；授权 QQ 通知监听并填入 DeepSeek Key 即可实时提取新消息'
          : '已载入 2026-12-03 首次双端验证结果（QQ 118 群 + 微信 21 非噪声群）',
    );
    await save(initial);
    return initial;
  }

  Future<void> save(AppStateSnapshot snapshot) async {
    final path = await _getStoragePath();
    final file = File(path);
    final parent = file.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    const encoder = JsonEncoder.withIndent('  ');
    await file.writeAsString(encoder.convert(snapshot.toJson()));
  }
}
