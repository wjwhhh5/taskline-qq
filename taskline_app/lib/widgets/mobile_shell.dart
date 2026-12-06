import 'package:flutter/material.dart';

import '../models/task_models.dart';
import '../services/android_qq_bridge.dart';
import '../services/llm_extractor.dart';
import '../utils/date_helpers.dart';
import 'new_task_dialog.dart';

class MobileShell extends StatefulWidget {
  final List<TodoTask> tasks;
  final List<CapturedQqNotification> inbox;
  final AppSettings settings;
  final bool notificationPermissionGranted;
  final bool extracting;
  final String extractStatus;
  final TimelineNavFilter navFilter;
  final ValueChanged<TimelineNavFilter> onNavFilterChanged;
  final ValueChanged<TodoTask> onToggleComplete;
  final ValueChanged<TodoTask> onUpdateTask;
  final ValueChanged<TodoTask> onDeleteTask;
  final ValueChanged<TodoTask> onAddManualTask;
  final ValueChanged<String> onBlockGroup;
  final ValueChanged<AppSettings> onSaveSettings;
  final VoidCallback onRefreshPermission;
  final VoidCallback onOpenPermissionSettings;
  final Future<void> Function(List<CapturedQqNotification> targetItems)
      onExtractNotifications;
  final Future<void> Function(String chatName, String text)
      onIngestManualQqText;
  final VoidCallback onSimulateQqNotification;
  final VoidCallback onClearProcessedInbox;

  const MobileShell({
    super.key,
    required this.tasks,
    required this.inbox,
    required this.settings,
    required this.notificationPermissionGranted,
    required this.extracting,
    required this.extractStatus,
    required this.navFilter,
    required this.onNavFilterChanged,
    required this.onToggleComplete,
    required this.onUpdateTask,
    required this.onDeleteTask,
    required this.onAddManualTask,
    required this.onBlockGroup,
    required this.onSaveSettings,
    required this.onRefreshPermission,
    required this.onOpenPermissionSettings,
    required this.onExtractNotifications,
    required this.onIngestManualQqText,
    required this.onSimulateQqNotification,
    required this.onClearProcessedInbox,
  });

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> {
  int _tabIndex = 0;
  String _searchQuery = '';
  bool _showSearch = false;
  final _searchCtrl = TextEditingController();

  // Settings tab local controllers
  late TextEditingController _apiKeyCtrl;
  late TextEditingController _baseUrlCtrl;
  late TextEditingController _modelCtrl;
  late TextEditingController _blockCtrl;
  bool _obscureKey = true;
  bool _testingApi = false;
  String? _apiTestMsg;
  bool _apiTestOk = false;

  @override
  void initState() {
    super.initState();
    _apiKeyCtrl = TextEditingController(text: widget.settings.aiApiKey);
    _baseUrlCtrl = TextEditingController(text: widget.settings.aiBaseUrl);
    _modelCtrl = TextEditingController(text: widget.settings.aiModel);
    _blockCtrl = TextEditingController();
  }

  @override
  void didUpdateWidget(covariant MobileShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.aiApiKey != widget.settings.aiApiKey &&
        _apiKeyCtrl.text != widget.settings.aiApiKey) {
      _apiKeyCtrl.text = widget.settings.aiApiKey;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _apiKeyCtrl.dispose();
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _blockCtrl.dispose();
    super.dispose();
  }

  List<TodoTask> get _filteredTasks {
    return widget.tasks.where((t) {
      if (widget.navFilter == TimelineNavFilter.completed) {
        if (!t.isCompleted) return false;
      } else {
        if (t.isCompleted) return false;
      }
      if (widget.navFilter == TimelineNavFilter.urgentTwoDays) {
        if (t.dueDate == null ||
            DateHelpers.dayDiffFromToday(t.dueDate!) > 1) {
          return false;
        }
      } else if (widget.navFilter == TimelineNavFilter.thisWeek) {
        if (t.dueDate == null ||
            DateHelpers.dayDiffFromToday(t.dueDate!) > 7) {
          return false;
        }
      } else if (widget.navFilter == TimelineNavFilter.later) {
        if (t.dueDate != null &&
            DateHelpers.dayDiffFromToday(t.dueDate!) <= 7) {
          return false;
        }
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        final blob =
            '${t.title} ${t.summary} ${t.chatName} ${t.sender}'.toLowerCase();
        if (!blob.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  int _countFor(TimelineNavFilter f) {
    return widget.tasks.where((t) {
      if (f == TimelineNavFilter.completed) return t.isCompleted;
      if (t.isCompleted) return false;
      switch (f) {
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

  int get _unprocessedInboxCount =>
      widget.inbox.where((e) => !e.processed).length;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasKey = widget.settings.aiApiKey.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: _showSearch && _tabIndex == 0
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: '搜索 QQ 群、课程或任务…',
                  border: InputBorder.none,
                ),
                onChanged: (v) => setState(() => _searchQuery = v),
              )
            : Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1677FF), Color(0xFF0EA5E9)],
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.timeline_rounded,
                      color: Colors.white,
                      size: 17,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    _tabIndex == 0
                        ? '拾务 · QQ 时间线'
                        : (_tabIndex == 1 ? 'QQ 通知捕获池' : 'DeepSeek 与权限'),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
        actions: [
          if (_tabIndex == 0)
            IconButton(
              icon: Icon(_showSearch ? Icons.close_rounded : Icons.search_rounded),
              onPressed: () {
                setState(() {
                  _showSearch = !_showSearch;
                  if (!_showSearch) {
                    _searchCtrl.clear();
                    _searchQuery = '';
                  }
                });
              },
            ),
          if (_tabIndex == 0)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: ActionChip(
                avatar: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.notificationPermissionGranted
                        ? const Color(0xFF10B981)
                        : const Color(0xFFF59E0B),
                  ),
                ),
                label: Text(
                  widget.notificationPermissionGranted ? 'QQ监听中' : '去授权',
                  style: const TextStyle(fontSize: 11.5),
                ),
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  if (widget.notificationPermissionGranted) {
                    setState(() => _tabIndex = 1);
                  } else {
                    widget.onOpenPermissionSettings();
                  }
                },
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (widget.extracting)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              color: theme.colorScheme.primary.withValues(alpha: 0.12),
              child: Row(
                children: [
                  SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.extractStatus.isEmpty
                          ? 'DeepSeek 正在提炼待办…'
                          : widget.extractStatus,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: IndexedStack(
              index: _tabIndex,
              children: [
                _buildTimelineTab(context, hasKey),
                _buildInboxTab(context, hasKey),
                _buildSettingsTab(context),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              onPressed: () => _openPasteQqDialog(context),
              icon: const Icon(Icons.auto_awesome_rounded, size: 19),
              label: const Text('粘贴 QQ 通知'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) {
          setState(() => _tabIndex = i);
          if (i == 1 || i == 2) widget.onRefreshPermission();
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.view_timeline_outlined),
            selectedIcon: Icon(Icons.view_timeline_rounded),
            label: '时间线',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _unprocessedInboxCount > 0,
              label: Text('$_unprocessedInboxCount'),
              child: const Icon(Icons.notifications_active_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: _unprocessedInboxCount > 0,
              label: Text('$_unprocessedInboxCount'),
              child: const Icon(Icons.notifications_active_rounded),
            ),
            label: 'QQ 捕获池',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: !hasKey || !widget.notificationPermissionGranted,
              child: const Icon(Icons.tune_outlined),
            ),
            selectedIcon: const Icon(Icons.tune_rounded),
            label: 'DeepSeek',
          ),
        ],
      ),
    );
  }

  // ==================== TAB 0: TIMELINE ====================
  Widget _buildTimelineTab(BuildContext context, bool hasKey) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final groups = DateHelpers.groupIntoTimeline(_filteredTasks);

    return Column(
      children: [
        // Setup reminder banners
        if (!widget.notificationPermissionGranted)
          _SetupBanner(
            color: const Color(0xFF1677FF),
            icon: Icons.notifications_active_rounded,
            title: '开启「通知使用权」自动抓取手机 QQ 群通知',
            subtitle: '只读取状态栏文本，不登录 QQ、不碰聊天库',
            actionLabel: '去开启',
            onTap: widget.onOpenPermissionSettings,
          ),
        if (!hasKey)
          _SetupBanner(
            color: const Color(0xFF7C3AED),
            icon: Icons.key_rounded,
            title: '填入你的 DeepSeek API Key 开启 AI 智能提炼',
            subtitle: '默认已预填 DeepSeek 接口与 14 天日历对照表',
            actionLabel: '去填写',
            onTap: () => setState(() => _tabIndex = 2),
          ),

        // Horizontal timeline filter bar
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            children: [
              _FilterPill(
                label: '全部 (${_countFor(TimelineNavFilter.all)})',
                selected: widget.navFilter == TimelineNavFilter.all,
                onTap: () => widget.onNavFilterChanged(TimelineNavFilter.all),
              ),
              _FilterPill(
                label: '今明紧急 (${_countFor(TimelineNavFilter.urgentTwoDays)})',
                selected: widget.navFilter == TimelineNavFilter.urgentTwoDays,
                accent: const Color(0xFFE5484D),
                onTap: () =>
                    widget.onNavFilterChanged(TimelineNavFilter.urgentTwoDays),
              ),
              _FilterPill(
                label: '本周 (${_countFor(TimelineNavFilter.thisWeek)})',
                selected: widget.navFilter == TimelineNavFilter.thisWeek,
                accent: const Color(0xFFD97706),
                onTap: () =>
                    widget.onNavFilterChanged(TimelineNavFilter.thisWeek),
              ),
              _FilterPill(
                label: '本月/后续 (${_countFor(TimelineNavFilter.later)})',
                selected: widget.navFilter == TimelineNavFilter.later,
                onTap: () => widget.onNavFilterChanged(TimelineNavFilter.later),
              ),
              _FilterPill(
                label: '已完成 (${_countFor(TimelineNavFilter.completed)})',
                selected: widget.navFilter == TimelineNavFilter.completed,
                accent: const Color(0xFF10B981),
                onTap: () =>
                    widget.onNavFilterChanged(TimelineNavFilter.completed),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: ActionChip(
                  avatar: const Icon(Icons.add_rounded, size: 15),
                  label: const Text('手动新建', style: TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    showDialog<void>(
                      context: context,
                      builder: (_) =>
                          NewTaskDialog(onCreate: widget.onAddManualTask),
                    );
                  },
                ),
              ),
            ],
          ),
        ),

        // Chronological vertical timeline
        Expanded(
          child: groups.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.timeline_rounded,
                        size: 46,
                        color: theme.colorScheme.onSurfaceVariant
                            .withValues(alpha: 0.45),
                      ),
                      const SizedBox(height: 10),
                      const Text('当前区间暂无 QQ 待办事项',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: () => setState(() => _tabIndex = 1),
                        icon: const Icon(Icons.notifications_rounded, size: 17),
                        label: const Text('前往 QQ 捕获池测试'),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 8, 14, 90),
                  itemCount: groups.length,
                  itemBuilder: (context, idx) {
                    final g = groups[idx];
                    final isFirst = idx == 0;
                    final isLast = idx == groups.length - 1;
                    final railColor = isDark
                        ? const Color(0xFF2D3340)
                        : const Color(0xFFE2E8F0);
                    return IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Left compact date column
                          SizedBox(
                            width: 64,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 6, right: 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    g.dateTitle,
                                    style: TextStyle(
                                      fontSize: g.day == null ? 12.5 : 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    g.weekdayLabel,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          g.accentColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      g.relativeBadge,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: g.accentColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // Rail
                          SizedBox(
                            width: 18,
                            child: Column(
                              children: [
                                Container(
                                  width: 2,
                                  height: 11,
                                  color: isFirst
                                      ? Colors.transparent
                                      : railColor,
                                ),
                                Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: g.accentColor,
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    width: 2,
                                    color:
                                        isLast ? Colors.transparent : railColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          // Cards
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: Column(
                                children: [
                                  for (var i = 0; i < g.tasks.length; i++) ...[
                                    _MobileTaskCard(
                                      task: g.tasks[i],
                                      isDark: isDark,
                                      onToggle: () =>
                                          widget.onToggleComplete(g.tasks[i]),
                                      onTap: () =>
                                          _openTaskSheet(context, g.tasks[i]),
                                    ),
                                    if (i < g.tasks.length - 1)
                                      const SizedBox(height: 8),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ==================== TAB 1: QQ INBOX ====================
  Widget _buildInboxTab(BuildContext context, bool hasKey) {
    final theme = Theme.of(context);
    final unprocessed = widget.inbox.where((e) => !e.processed).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        widget.notificationPermissionGranted
                            ? Icons.check_circle_rounded
                            : Icons.warning_amber_rounded,
                        color: widget.notificationPermissionGranted
                            ? const Color(0xFF10B981)
                            : const Color(0xFFF59E0B),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.notificationPermissionGranted
                              ? 'QQ 通知栏监听运行中'
                              : '尚未开启 QQ 通知监听权限',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: widget.notificationPermissionGranted
                            ? widget.onRefreshPermission
                            : widget.onOpenPermissionSettings,
                        child: Text(
                          widget.notificationPermissionGranted ? '刷新' : '去授权',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '已捕获 ${widget.inbox.length} 条 QQ 通知（${unprocessed.length} 条待提炼）。收到 QQ 群通知时将自动入池并${hasKey ? '由 DeepSeek 提炼' : '等待你填入 DeepSeek Key'}。',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: widget.extracting || unprocessed.isEmpty
                            ? null
                            : () => widget.onExtractNotifications(unprocessed),
                        icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                        label: Text(
                          'DeepSeek 提炼 (${unprocessed.length})',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _openPasteQqDialog(context),
                        icon: const Icon(Icons.content_paste_rounded, size: 15),
                        label:
                            const Text('粘贴通知', style: TextStyle(fontSize: 12.5)),
                      ),
                      OutlinedButton.icon(
                        onPressed: widget.onSimulateQqNotification,
                        icon: const Icon(Icons.science_outlined, size: 15),
                        label: const Text('模拟一条群通知',
                            style: TextStyle(fontSize: 12.5)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.inbox.any((e) => e.processed))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text(
                  '近期捕获记录',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: widget.onClearProcessedInbox,
                  child: const Text('清理已提炼', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
        Expanded(
          child: widget.inbox.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.mark_chat_unread_outlined,
                          size: 44,
                          color: theme.colorScheme.onSurfaceVariant
                              .withValues(alpha: 0.45),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          '还没有捕获到新的 QQ 通知',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '开启通知使用权后，手机 QQ 弹出群消息就会出现在这里；你也可以先点上方「模拟一条群通知」或「粘贴通知」立即测试 DeepSeek 提炼！',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                  itemCount: widget.inbox.length,
                  itemBuilder: (context, i) {
                    final item = widget.inbox[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${item.chatName}${item.sender.isNotEmpty && item.sender != item.chatName ? ' · ${item.sender}' : ''}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  DateHelpers.formatDateTime(item.timestamp),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.content,
                              style: const TextStyle(fontSize: 13, height: 1.4),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                if (item.isAtAll)
                                  _MiniBadge(
                                    text: '@全体成员',
                                    color: const Color(0xFFE5484D),
                                  ),
                                if (item.hasAttachment) ...[
                                  const SizedBox(width: 6),
                                  _MiniBadge(
                                    text: '含图片/文件',
                                    color: const Color(0xFFF59E0B),
                                  ),
                                ],
                                const SizedBox(width: 6),
                                _MiniBadge(
                                  text: item.processed
                                      ? (item.extractResultNote ?? '已处理')
                                      : '待提炼',
                                  color: item.processed
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFF1677FF),
                                ),
                                const Spacer(),
                                if (!item.processed)
                                  TextButton(
                                    onPressed: widget.extracting
                                        ? null
                                        : () =>
                                            widget.onExtractNotifications([item]),
                                    child: const Text('提炼此条',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ==================== TAB 2: DEEPSEEK & SETTINGS ====================
  Widget _buildSettingsTab(BuildContext context) {
    final theme = Theme.of(context);
    final blocked = widget.settings.blockedGroupKeywords;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        // DeepSeek API Card
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded,
                        size: 19, color: Color(0xFF7C3AED)),
                    SizedBox(width: 8),
                    Text(
                      'DeepSeek API 配置',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '密钥仅保存在你本机内部存储，直接请求 DeepSeek 官方接口，不经过任何第三方中转服务器。',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _apiKeyCtrl,
                  obscureText: _obscureKey,
                  decoration: InputDecoration(
                    labelText: 'DeepSeek API Key',
                    hintText: 'sk-xxxxxxxxxxxxxxxx',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureKey
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 19,
                      ),
                      onPressed: () =>
                          setState(() => _obscureKey = !_obscureKey),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _baseUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'API Base URL',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _modelCtrl,
                        decoration: const InputDecoration(
                          labelText: '模型名称',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      label: const Text('deepseek-chat',
                          style: TextStyle(fontSize: 11.5)),
                      onPressed: () {
                        setState(() {
                          _baseUrlCtrl.text = 'https://api.deepseek.com/v1';
                          _modelCtrl.text = 'deepseek-chat';
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('收到新 QQ 通知后自动调用 DeepSeek 提炼',
                      style: TextStyle(fontSize: 13.5)),
                  subtitle: const Text(
                    '会先自动过滤屏蔽群和无意义闲聊，节省 Token',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: widget.settings.autoExtractOnQqNotification,
                  onChanged: (v) {
                    widget.onSaveSettings(widget.settings.copyWith(
                      autoExtractOnQqNotification: v,
                      enableAi: true,
                      aiApiKey: _apiKeyCtrl.text.trim(),
                      aiBaseUrl: _baseUrlCtrl.text.trim(),
                      aiModel: _modelCtrl.text.trim(),
                    ));
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: _testingApi ? null : _saveAndTestDeepSeek,
                      icon: _testingApi
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.check_rounded, size: 17),
                      label: const Text('保存并测试连接'),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: _saveOnly,
                      child: const Text('仅保存'),
                    ),
                  ],
                ),
                if (_apiTestMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _apiTestMsg!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: _apiTestOk
                          ? const Color(0xFF10B981)
                          : const Color(0xFFE5484D),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),

        // Android Permission & QQ Setup Guide Card
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.security_rounded,
                        size: 19, color: Color(0xFF1677FF)),
                    SizedBox(width: 8),
                    Text(
                      'Android 权限与 QQ 配合指南',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.notificationPermissionGranted
                            ? '✅ 已开启「拾务 QQ 通知监听」权限'
                            : '⚠️ 未开启通知使用权，目前无法自动捕获 QQ 通知',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: widget.onOpenPermissionSettings,
                      child: const Text('系统设置'),
                    ),
                  ],
                ),
                const Divider(height: 22),
                Text(
                  '为保证 QQ 课程群通知不被漏掉，建议确认以下 3 项：\n'
                  '1. 手机 QQ → 设置 → 消息通知 → 打开「通知显示消息内容」；\n'
                  '2. 把 3～5 个核心班级/教务群取消免打扰（普通免打扰群只要老师发 @全体成员 也会被捕获）；\n'
                  '3. 在手机系统「电池/省电管理」中将「拾务 QQ」设为允许后台运行。',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),

        // Blocked groups + theme card
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '屏蔽 QQ 噪声群关键词',
                      style:
                          TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: '切换浅色/深色',
                      onPressed: () => widget.onSaveSettings(
                        widget.settings
                            .copyWith(darkMode: !widget.settings.darkMode),
                      ),
                      icon: Icon(
                        widget.settings.darkMode
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                        size: 19,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _blockCtrl,
                        decoration: const InputDecoration(
                          hintText: '添加屏蔽群名关键词…',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () {
                        final kw = _blockCtrl.text.trim();
                        if (kw.isEmpty) return;
                        _blockCtrl.clear();
                        widget.onBlockGroup(kw);
                      },
                      child: const Text('屏蔽'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: blocked
                      .map((kw) => InputChip(
                            label: Text(kw, style: const TextStyle(fontSize: 11.5)),
                            visualDensity: VisualDensity.compact,
                            onDeleted: () {
                              final next = List<String>.from(blocked)
                                ..remove(kw);
                              widget.onSaveSettings(widget.settings
                                  .copyWith(blockedGroupKeywords: next));
                            },
                          ))
                      .toList(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _saveOnly() {
    widget.onSaveSettings(widget.settings.copyWith(
      enableAi: true,
      aiApiKey: _apiKeyCtrl.text.trim(),
      aiBaseUrl: _baseUrlCtrl.text.trim().isEmpty
          ? 'https://api.deepseek.com/v1'
          : _baseUrlCtrl.text.trim(),
      aiModel: _modelCtrl.text.trim().isEmpty
          ? 'deepseek-chat'
          : _modelCtrl.text.trim(),
    ));
  }

  Future<void> _saveAndTestDeepSeek() async {
    _saveOnly();
    final draft = widget.settings.copyWith(
      enableAi: true,
      aiApiKey: _apiKeyCtrl.text.trim(),
      aiBaseUrl: _baseUrlCtrl.text.trim().isEmpty
          ? 'https://api.deepseek.com/v1'
          : _baseUrlCtrl.text.trim(),
      aiModel: _modelCtrl.text.trim().isEmpty
          ? 'deepseek-chat'
          : _modelCtrl.text.trim(),
    );
    setState(() {
      _testingApi = true;
      _apiTestMsg = null;
    });
    try {
      final res = await LlmExtractor.testConnection(draft);
      if (!mounted) return;
      setState(() {
        _apiTestOk = true;
        _apiTestMsg = res;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _apiTestOk = false;
        _apiTestMsg = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _testingApi = false);
    }
  }

  void _openPasteQqDialog(BuildContext context) {
    final groupCtrl = TextEditingController(text: '课程通知群');
    final textCtrl = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          4,
          18,
          MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '粘贴 QQ 群通知 → DeepSeek 提炼',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: groupCtrl,
              decoration: const InputDecoration(
                labelText: '来源群名（可选）',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: textCtrl,
              maxLines: 5,
              minLines: 3,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'QQ 通知正文',
                hintText: '长按复制 QQ 群里的作业/实验/考试通知粘贴到这里…',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  final txt = textCtrl.text.trim();
                  if (txt.isEmpty) return;
                  Navigator.of(ctx).pop();
                  widget.onIngestManualQqText(
                    groupCtrl.text.trim().isEmpty
                        ? 'QQ 粘贴导入'
                        : groupCtrl.text.trim(),
                    txt,
                  );
                },
                icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                label: const Text('立即用 DeepSeek 提炼到时间线'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openTaskSheet(BuildContext context, TodoTask task) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.62,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) => ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            children: [
              Row(
                children: [
                  _MiniBadge(text: task.source.label, color: task.source.color),
                  const SizedBox(width: 6),
                  _MiniBadge(
                    text: task.dueLabel,
                    color: DateHelpers.accentForDate(task.dueDate),
                  ),
                  if (task.extractedByAi) ...[
                    const SizedBox(width: 6),
                    _MiniBadge(
                        text: 'DeepSeek 提炼', color: const Color(0xFF7C3AED)),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Text(
                task.title,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              if (task.summary.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  task.summary,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        widget.onToggleComplete(task);
                        Navigator.of(ctx).pop();
                      },
                      icon: Icon(
                        task.isCompleted
                            ? Icons.replay_rounded
                            : Icons.check_circle_outline_rounded,
                        size: 18,
                      ),
                      label: Text(task.isCompleted ? '标为未完成' : '标记已完成'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      widget.onBlockGroup(task.chatName.split(' / ').first);
                    },
                    child: const Text('屏蔽此群'),
                  ),
                  IconButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      widget.onDeleteTask(task);
                    },
                    icon: const Icon(Icons.delete_outline_rounded,
                        color: Color(0xFFE5484D)),
                  ),
                ],
              ),
              const Divider(height: 28),
              const Text(
                'QQ 原始聊天依据',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (task.evidences.isEmpty)
                Text(
                  '手动创建任务，无原始消息。',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else
                ...task.evidences.map((ev) => Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${ev.chatName} · ${ev.sender}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  DateHelpers.formatDateTime(ev.timestamp),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            SelectableText(
                              ev.content,
                              style: const TextStyle(fontSize: 13, height: 1.5),
                            ),
                          ],
                        ),
                      ),
                    )),
            ],
          ),
        );
      },
    );
  }
}

class _MobileTaskCard extends StatelessWidget {
  final TodoTask task;
  final bool isDark;
  final VoidCallback onToggle;
  final VoidCallback onTap;

  const _MobileTaskCard({
    required this.task,
    required this.isDark,
    required this.onToggle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent =
        task.isCompleted ? const Color(0xFF94A3B8) : task.priority.color;
    return Material(
      color: isDark ? const Color(0xFF181C26) : Colors.white,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color:
                  isDark ? const Color(0xFF262C3B) : const Color(0xFFE6EAF0),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(width: 4, color: accent),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            onTap: onToggle,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 1, right: 9),
                              child: Container(
                                width: 21,
                                height: 21,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: task.isCompleted
                                      ? const Color(0xFF10B981)
                                      : Colors.transparent,
                                  border: Border.all(
                                    color: task.isCompleted
                                        ? const Color(0xFF10B981)
                                        : accent,
                                    width: 1.8,
                                  ),
                                ),
                                child: task.isCompleted
                                    ? const Icon(Icons.check_rounded,
                                        size: 13, color: Colors.white)
                                    : null,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  task.title,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    decoration: task.isCompleted
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                if (task.summary.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    task.summary,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.4,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 7),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    _MiniBadge(
                                      text: task.dueLabel,
                                      color: DateHelpers.accentForDate(
                                          task.dueDate),
                                    ),
                                    if (task.extractedByAi)
                                      _MiniBadge(
                                        text: 'DeepSeek',
                                        color: const Color(0xFF7C3AED),
                                      ),
                                    Text(
                                      task.chatName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SetupBanner extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onTap;

  const _SetupBanner({
    required this.color,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(foregroundColor: color),
            child: Text(actionLabel,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color? accent;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = accent ?? Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: selected,
        selectedColor: c.withValues(alpha: 0.16),
        visualDensity: VisualDensity.compact,
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  final String text;
  final Color color;

  const _MiniBadge({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
