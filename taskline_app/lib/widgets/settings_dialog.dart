import 'package:flutter/material.dart';

import '../models/task_models.dart';
import '../services/llm_extractor.dart';
import '../services/sync_service.dart';

class SettingsDialog extends StatefulWidget {
  final AppSettings initialSettings;
  final int initialTab;
  final ValueChanged<AppSettings> onSave;

  const SettingsDialog({
    super.key,
    required this.initialSettings,
    this.initialTab = 0,
    required this.onSave,
  });

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  late TextEditingController _qqUrlCtrl;
  late TextEditingController _qqTokenCtrl;
  late TextEditingController _wxCliCtrl;
  late TextEditingController _aiUrlCtrl;
  late TextEditingController _aiKeyCtrl;
  late TextEditingController _aiModelCtrl;
  late TextEditingController _newBlockCtrl;

  late int _scanDays;
  late int _courseLongScanDays;
  late bool _enableAi;
  late List<String> _blocked;
  bool _obscureKey = true;

  bool _testingHealth = false;
  ChannelHealth? _health;

  bool _testingAi = false;
  String? _aiTestMsg;
  bool _aiTestOk = false;

  @override
  void initState() {
    super.initState();
    final s = widget.initialSettings;
    _tabCtrl = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    _qqUrlCtrl = TextEditingController(text: s.qqApiUrl);
    _qqTokenCtrl = TextEditingController(text: s.qqApiToken);
    _wxCliCtrl = TextEditingController(text: s.wxCliPath);
    _aiUrlCtrl = TextEditingController(text: s.aiBaseUrl);
    _aiKeyCtrl = TextEditingController(text: s.aiApiKey);
    _aiModelCtrl = TextEditingController(text: s.aiModel);
    _newBlockCtrl = TextEditingController();
    _scanDays = s.scanDays;
    _courseLongScanDays = s.courseLongScanDays;
    _enableAi = s.enableAi;
    _blocked = List<String>.from(s.blockedGroupKeywords);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _qqUrlCtrl.dispose();
    _qqTokenCtrl.dispose();
    _wxCliCtrl.dispose();
    _aiUrlCtrl.dispose();
    _aiKeyCtrl.dispose();
    _aiModelCtrl.dispose();
    _newBlockCtrl.dispose();
    super.dispose();
  }

  AppSettings _buildDraft() {
    return widget.initialSettings.copyWith(
      qqApiUrl: _qqUrlCtrl.text.trim(),
      qqApiToken: _qqTokenCtrl.text.trim(),
      wxCliPath: _wxCliCtrl.text.trim(),
      scanDays: _scanDays,
      courseLongScanDays: _courseLongScanDays,
      enableAi: _enableAi,
      aiBaseUrl: _aiUrlCtrl.text.trim(),
      aiApiKey: _aiKeyCtrl.text.trim(),
      aiModel: _aiModelCtrl.text.trim(),
      blockedGroupKeywords: _blocked,
    );
  }

  Future<void> _checkChannels() async {
    setState(() => _testingHealth = true);
    final health = await SyncService().checkHealth(_buildDraft());
    if (!mounted) return;
    setState(() {
      _health = health;
      _testingHealth = false;
    });
  }

  Future<void> _testAi() async {
    setState(() {
      _testingAi = true;
      _aiTestMsg = null;
    });
    try {
      final msg = await LlmExtractor.testConnection(_buildDraft());
      if (!mounted) return;
      setState(() {
        _aiTestOk = true;
        _aiTestMsg = msg;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aiTestOk = false;
        _aiTestMsg = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _testingAi = false);
    }
  }

  void _applyAiPreset(String url, String model) {
    setState(() {
      _aiUrlCtrl.text = url;
      _aiModelCtrl.text = model;
    });
  }

  void _addBlockedKeyword() {
    final kw = _newBlockCtrl.text.trim();
    if (kw.isEmpty || _blocked.contains(kw)) return;
    setState(() {
      _blocked.insert(0, kw);
      _newBlockCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SizedBox(
        width: 620,
        height: 540,
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 14, 6),
              child: Row(
                children: [
                  const Icon(Icons.tune_rounded, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    '提取引擎与偏好设置',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
            ),

            TabBar(
              controller: _tabCtrl,
              tabs: const [
                Tab(text: '本地数据源'),
                Tab(text: 'AI 智能提炼'),
                Tab(text: '噪声群屏蔽'),
              ],
            ),

            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  _buildSourcesTab(theme),
                  _buildAiTab(theme),
                  _buildBlockedTab(theme),
                ],
              ),
            ),

            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Row(
                children: [
                  Text(
                    '所有配置保存在本地，仅在开启 AI 时发送预筛选候选消息',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      widget.onSave(_buildDraft());
                      Navigator.of(context).pop();
                    },
                    child: const Text('保存设置'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSourcesTab(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('QQ 本地接口（NapCat OneBot 11）',
            style: theme.textTheme.labelLarge
                ?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _qqUrlCtrl,
                decoration: const InputDecoration(
                  labelText: 'OneBot 11 HTTP 地址',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _qqTokenCtrl,
                decoration: const InputDecoration(
                  labelText: 'Bearer Token',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text('微信只读工具（wx-cli）',
            style: theme.textTheme.labelLarge
                ?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        TextField(
          controller: _wxCliCtrl,
          decoration: const InputDecoration(
            labelText: 'wx-cli 可执行文件路径',
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('常规扫描窗口：近 $_scanDays 天',
                      style: const TextStyle(fontSize: 13)),
                  Slider(
                    value: _scanDays.toDouble(),
                    min: 3,
                    max: 30,
                    divisions: 27,
                    label: '$_scanDays 天',
                    onChanged: (v) => setState(() => _scanDays = v.round()),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('课程群长周期回溯：近 $_courseLongScanDays 天',
                      style: const TextStyle(fontSize: 13)),
                  Slider(
                    value: _courseLongScanDays.toDouble(),
                    min: 15,
                    max: 90,
                    divisions: 15,
                    label: '$_courseLongScanDays 天',
                    onChanged: (v) =>
                        setState(() => _courseLongScanDays = v.round()),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _testingHealth ? null : _checkChannels,
              icon: _testingHealth
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.network_check_rounded, size: 16),
              label: const Text('检测本地通道状态'),
            ),
            const SizedBox(width: 14),
            if (_health != null)
              Expanded(
                child: Text(
                  'QQ: ${_health!.qqOnline ? "✅" : "❌"} ${_health!.qqInfo}  |  微信: ${_health!.wechatReady ? "✅" : "❌"} ${_health!.wechatInfo}',
                  style: const TextStyle(fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildAiTab(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(
            '启用大模型 API 智能提炼',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          subtitle: const Text(
            '关闭时纯离线使用本地规则引擎；开启后先由本地规则过滤掉噪声群，再把候选通知交由大模型合并归纳、精准解析截止时间。',
            style: TextStyle(fontSize: 12),
          ),
          value: _enableAi,
          onChanged: (v) => setState(() => _enableAi = v),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ActionChip(
              label: const Text('DeepSeek', style: TextStyle(fontSize: 12)),
              onPressed: () =>
                  _applyAiPreset('https://api.deepseek.com/v1', 'deepseek-chat'),
            ),
            ActionChip(
              label: const Text('Gemini (OpenAI兼容)',
                  style: TextStyle(fontSize: 12)),
              onPressed: () => _applyAiPreset(
                'https://generativelanguage.googleapis.com/v1beta/openai',
                'gemini-2.5-flash',
              ),
            ),
            ActionChip(
              label: const Text('硅基流动 SiliconFlow',
                  style: TextStyle(fontSize: 12)),
              onPressed: () => _applyAiPreset(
                'https://api.siliconflow.cn/v1',
                'Qwen/Qwen2.5-72B-Instruct',
              ),
            ),
            ActionChip(
              label: const Text('OpenAI', style: TextStyle(fontSize: 12)),
              onPressed: () =>
                  _applyAiPreset('https://api.openai.com/v1', 'gpt-4o-mini'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _aiUrlCtrl,
          decoration: const InputDecoration(
            labelText: 'API Base URL（OpenAI 兼容格式）',
            hintText: 'https://api.deepseek.com/v1',
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _aiKeyCtrl,
                obscureText: _obscureKey,
                decoration: InputDecoration(
                  labelText: 'API Key',
                  hintText: 'sk-...',
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureKey
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                    ),
                    onPressed: () =>
                        setState(() => _obscureKey = !_obscureKey),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _aiModelCtrl,
                decoration: const InputDecoration(
                  labelText: '模型名称',
                  hintText: 'deepseek-chat',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _testingAi ? null : _testAi,
              icon: _testingAi
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome_rounded, size: 16),
              label: const Text('测试 API 连接'),
            ),
            const SizedBox(width: 12),
            if (_aiTestMsg != null)
              Expanded(
                child: Text(
                  _aiTestMsg!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _aiTestOk
                        ? const Color(0xFF10B981)
                        : const Color(0xFFE5484D),
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildBlockedTab(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _newBlockCtrl,
                  decoration: const InputDecoration(
                    hintText: '输入要屏蔽的群名关键词（如：校圈、二手、游戏群）',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _addBlockedKeyword(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: _addBlockedKeyword,
                child: const Text('添加屏蔽'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () {
                  setState(() {
                    _blocked =
                        List<String>.from(AppSettings.defaultBlockedKeywords);
                  });
                },
                child: const Text('恢复默认'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '群名包含以下任意关键词时，同步将自动跳过（共 ${_blocked.length} 项）：',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 7,
                runSpacing: 7,
                children: _blocked
                    .map((kw) => InputChip(
                          label: Text(kw, style: const TextStyle(fontSize: 12)),
                          onDeleted: () => setState(() => _blocked.remove(kw)),
                          visualDensity: VisualDensity.compact,
                        ))
                    .toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
