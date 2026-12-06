import 'dart:convert';
import 'dart:io';
import 'dart:math';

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

  static String _generateDeviceToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(12, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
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
          var needsSave = false;
          var updatedSettings = snap.settings;
          if (updatedSettings.deviceAiToken.trim().length < 6) {
            updatedSettings =
                updatedSettings.copyWith(deviceAiToken: _generateDeviceToken());
            needsSave = true;
          }
          if (updatedSettings.aiApiKey.trim().isEmpty &&
              _buildDefaultDeepSeekKey.isNotEmpty) {
            updatedSettings = updatedSettings.copyWith(
              enableAi: true,
              aiBaseUrl: 'https://api.deepseek.com/v1',
              aiModel: 'deepseek-chat',
              aiApiKey: _buildDefaultDeepSeekKey,
            );
            needsSave = true;
          }
          if (needsSave) {
            snap = AppStateSnapshot(
              tasks: snap.tasks,
              dismissedFingerprints: snap.dismissedFingerprints,
              settings: updatedSettings,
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
          title: '第 1 步：开启「QQ / 微信通知使用权」自动抓取群作业',
          summary:
              '点击顶部「去授权」或底部「DeepSeek → 系统设置」，打开「拾务 QQ/微信通知监听」，并确认手机 QQ 与微信均已开启通知显示详情。',
          source: TaskSource.manual,
          chatName: '使用指南',
          chatId: 'guide',
          sender: '拾务',
          dueDate: DateTime(now.year, now.month, now.day, 22, 0),
          dueLabel: '新手引导',
          messageTime: now,
          category: TaskCategory.notice,
          priority: TaskPriority.urgent,
          fingerprint: 'welcome:step1',
        ),
        TodoTask(
          id: 'welcome_step_2',
          title: '第 2 步：去「通知捕获池」模拟或粘贴 QQ / 微信通知',
          summary:
              '切换到下方「通知捕获池」可模拟 QQ 或微信群通知，或粘贴真实通知，体验自动提炼排入时间线与截止提醒！',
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
          ? allSeeds
              .where((t) =>
                  t.source == TaskSource.qq || t.source == TaskSource.wechat)
              .toList()
          : allSeeds;
    }

    final initial = AppStateSnapshot(
      tasks: initialTasks,
      dismissedFingerprints: <String>{},
      settings: AppSettings(
        enableAi: true,
        useCloudAi: true,
        aiBaseUrl: 'https://api.deepseek.com/v1',
        aiModel: 'deepseek-chat',
        aiApiKey: _buildDefaultDeepSeekKey,
        deviceAiToken: _generateDeviceToken(),
      ),
      lastSyncTime: DateTime(2026, 12, 3, 18, 29),
      lastSyncSummary: Platform.isAndroid
          ? '已开启免 Key 云端安全 AI；授权通知监听即可实时提取，也可在设置里联动电脑查漏补缺'
          : '已载入近期双端待办记录',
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
