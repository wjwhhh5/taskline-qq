import 'dart:io';

import 'package:flutter/material.dart';
import 'package:prism_ui/common_button.dart' as prism;
import 'package:prism_ui/navigation_dock.dart' as prism;
import 'package:prism_ui/segmented_control.dart' as prism;
import 'package:prism_ui/switch.dart' as prism;
import 'package:flutter/services.dart';

import '../models/task_models.dart';
import '../models/glass_settings.dart';
import 'glass_settings_page.dart';
import 'expressive_theme.dart';
import '../services/android_qq_bridge.dart';
import '../services/llm_extractor.dart';
import '../utils/date_helpers.dart';
import 'new_task_dialog.dart';
import 'surface_style.dart';

class MobileShell extends StatefulWidget {
  final List<TodoTask> tasks;
  final List<CapturedQqNotification> inbox;
  final AppSettings settings;
  final bool notificationPermissionGranted;
  final bool postNotificationPermissionGranted;
  final bool exactAlarmPermissionGranted;
  final int scheduledReminderCount;
  final KeepAliveStatus keepAliveStatus;
  final bool? showKeepAliveOverride;
  final VoidCallback? onRequestIgnoreBatteryOptimizations;
  final VoidCallback? onOpenOemAutoStartSettings;
  final VoidCallback? onOpenAppDetailsSettings;
  final ValueChanged<bool>? onToggleKeepAlive;
  final bool extracting;
  final String extractStatus;
  final TimelineNavFilter navFilter;
  final TaskSource? sourceFilter;
  final ValueChanged<TimelineNavFilter> onNavFilterChanged;
  final ValueChanged<TaskSource?> onSourceFilterChanged;
  final ValueChanged<TodoTask> onToggleComplete;
  final ValueChanged<TodoTask> onUpdateTask;
  final ValueChanged<TodoTask> onDeleteTask;
  final ValueChanged<TodoTask> onAddManualTask;
  final ValueChanged<String> onBlockGroup;
  final ValueChanged<AppSettings> onSaveSettings;
  final VoidCallback onRefreshPermission;
  final VoidCallback onOpenPermissionSettings;
  final VoidCallback onRequestPostNotificationPermission;
  final VoidCallback onOpenAppNotificationSettings;
  final VoidCallback onOpenExactAlarmSettings;
  final VoidCallback onSendTestNotification;
  final VoidCallback onScheduleTestReminder;
  final Future<void> Function(List<CapturedQqNotification> targetItems)
      onExtractNotifications;
  final Future<void> Function(String chatName, String text, [TaskSource source])
      onIngestManualQqText;
  final VoidCallback onSimulateQqNotification;
  final VoidCallback onSimulateWechatNotification;
  final VoidCallback onClearProcessedInbox;
  final bool cloudSyncing;
  final String lastCloudSyncNote;
  final Future<void> Function(String code, String? customUrl)
      onClaimCloudPairCode;
  final Future<void> Function() onSyncWithCloud;
  final VoidCallback onDisconnectCloudSync;

  const MobileShell({
    super.key,
    required this.tasks,
    required this.inbox,
    required this.settings,
    required this.notificationPermissionGranted,
    this.postNotificationPermissionGranted = true,
    this.exactAlarmPermissionGranted = true,
    this.scheduledReminderCount = 0,
    this.keepAliveStatus = const KeepAliveStatus(),
    this.showKeepAliveOverride,
    this.onRequestIgnoreBatteryOptimizations,
    this.onOpenOemAutoStartSettings,
    this.onOpenAppDetailsSettings,
    this.onToggleKeepAlive,
    required this.extracting,
    required this.extractStatus,
    required this.navFilter,
    this.sourceFilter,
    required this.onNavFilterChanged,
    required this.onSourceFilterChanged,
    required this.onToggleComplete,
    required this.onUpdateTask,
    required this.onDeleteTask,
    required this.onAddManualTask,
    required this.onBlockGroup,
    required this.onSaveSettings,
    required this.onRefreshPermission,
    required this.onOpenPermissionSettings,
    required this.onRequestPostNotificationPermission,
    required this.onOpenAppNotificationSettings,
    required this.onOpenExactAlarmSettings,
    required this.onSendTestNotification,
    required this.onScheduleTestReminder,
    required this.onExtractNotifications,
    required this.onIngestManualQqText,
    required this.onSimulateQqNotification,
    required this.onSimulateWechatNotification,
    required this.onClearProcessedInbox,
    this.cloudSyncing = false,
    this.lastCloudSyncNote = '',
    required this.onClaimCloudPairCode,
    required this.onSyncWithCloud,
    required this.onDisconnectCloudSync,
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
  late TextEditingController _pairCodeCtrl;
  late TextEditingController _cloudUrlCtrl;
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
    _pairCodeCtrl = TextEditingController();
    _cloudUrlCtrl = TextEditingController(text: widget.settings.cloudSyncUrl);
  }

  @override
  void didUpdateWidget(covariant MobileShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.aiApiKey != widget.settings.aiApiKey &&
        _apiKeyCtrl.text != widget.settings.aiApiKey) {
      _apiKeyCtrl.text = widget.settings.aiApiKey;
    }
    if (oldWidget.settings.cloudSyncUrl != widget.settings.cloudSyncUrl &&
        _cloudUrlCtrl.text != widget.settings.cloudSyncUrl) {
      _cloudUrlCtrl.text = widget.settings.cloudSyncUrl;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _apiKeyCtrl.dispose();
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _blockCtrl.dispose();
    _pairCodeCtrl.dispose();
    _cloudUrlCtrl.dispose();
    super.dispose();
  }

  List<TodoTask> get _filteredTasks {
    return widget.tasks.where((t) {
      if (widget.navFilter == TimelineNavFilter.completed) {
        if (!t.isCompleted) return false;
      } else {
        if (t.isCompleted) return false;
      }
      if (widget.sourceFilter != null && t.source != widget.sourceFilter) {
        return false;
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

  bool get _showKeepAlive =>
      widget.showKeepAliveOverride ?? Platform.isAndroid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final uiStyle = widget.settings.uiStyle;
    final isGlass = uiStyle == UiStyle.liquidGlass;
    final hasAi = widget.settings.hasAiCapability;
    return TaskLineBackdrop(
      wallpaper: true,
      style: uiStyle,
      isDark: isDark,
      child: Scaffold(
        backgroundColor: isGlass ? Colors.transparent : theme.colorScheme.surface,
        extendBody: isGlass,
        appBar: AppBar(
          systemOverlayStyle:
              (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
                  .copyWith(statusBarColor: Colors.transparent),
          backgroundColor: isGlass ? Colors.transparent : null,
          scrolledUnderElevation: isGlass ? 0 : null,
          forceMaterialTransparency: isGlass,
          flexibleSpace: isGlass
              ? SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    child: TaskLineGlassPane(
                      radius: BorderRadius.circular(22),
                      child: const SizedBox.expand(),
                    ),
                  ),
                )
              : null,
          titleSpacing: isGlass ? 18 : null,
          title: _showSearch && _tabIndex == 0
              ? TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: '搜索 QQ / 微信群、课程或任务…',
                    border: InputBorder.none,
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                )
              : Text(
                  _tabIndex == 0 ? '时间线' : (_tabIndex == 1 ? '捕获池' : '设置'),
                  style: isGlass ? const TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ) : null,
                ),
          actions: [
            if (_tabIndex == 0 && widget.settings.isCloudPaired)
              IconButton(
                tooltip: '从电脑端查漏补缺同步',
                onPressed: widget.cloudSyncing ? null : widget.onSyncWithCloud,
                icon: widget.cloudSyncing
                    ? SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: theme.colorScheme.primary,
                        ),
                      )
                    : const Icon(Icons.cloud_sync_outlined, size: 21),
              ),
            if (_tabIndex == 0)
              IconButton(
                tooltip: _showSearch ? '关闭搜索' : '搜索任务',
                icon: Icon(
                  _showSearch ? Icons.close_rounded : Icons.search_rounded,
                ),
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
                child: _ActionChip(
                  glass: isGlass,
                  icon: Icon(Icons.circle, size: 8, color: widget.notificationPermissionGranted
                      ? const Color(0xFF10B981) : const Color(0xFFF59E0B)),
                  label: widget.notificationPermissionGranted ? '监听中' : '去授权',
                  onPressed: () {
                    if (widget.notificationPermissionGranted) {
                      setState(() => _tabIndex = 1);
                    } else {
                      _handleOpenNotificationPermission(context);
                    }
                  },
                ),
              ),
          ],
        ),
        body: Column(
          children: [
            if (widget.extracting || widget.cloudSyncing)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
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
                        widget.extracting
                            ? (widget.extractStatus.isEmpty
                                  ? 'AI 正在提炼待办…'
                                  : widget.extractStatus)
                            : '正在与电脑端云同步查漏补缺…',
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
                  _buildTimelineTab(context, hasAi),
                  _buildInboxTab(context, hasAi),
                  _buildSettingsTab(context),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: _tabIndex == 0
            ? _buildPasteAction(context, isGlass)
            : null,
        bottomNavigationBar: isGlass
            ? LiquidGlassDock(
                selectedIndex: _tabIndex,
                unreadInboxCount: _unprocessedInboxCount,
                settingsAlertDot:
                    !hasAi ||
                    !widget.notificationPermissionGranted ||
                    !widget.postNotificationPermissionGranted ||
                    (_showKeepAlive &&
                        !widget.keepAliveStatus.batteryOptimizedExempt),
                onSelect: (i) {
                  setState(() => _tabIndex = i);
                  if (i == 1 || i == 2) widget.onRefreshPermission();
                },
              )
            : NavigationBar(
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
                    label: '捕获池',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible:
                          !hasAi ||
                          !widget.notificationPermissionGranted ||
                          !widget.postNotificationPermissionGranted ||
                          (_showKeepAlive &&
                              !widget.keepAliveStatus.batteryOptimizedExempt),
                      child: const Icon(Icons.tune_outlined),
                    ),
                    selectedIcon: const Icon(Icons.tune_rounded),
                    label: '设置',
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildPasteAction(BuildContext context, bool isGlass) {
    const icon = Icon(Icons.auto_awesome_rounded, size: 19);
    const label = Text('粘贴通知');
    void open() => _openPasteQqDialog(context);

    if (!isGlass) {
      return FloatingActionButton.extended(
        onPressed: open,
        icon: icon,
        label: label,
      );
    }

    return prism.ElasticButton(
      child: FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
        onPressed: open,
        icon: icon,
        label: label,
      ),
    );
  }

  // ==================== TAB 0: TIMELINE ====================
  Widget _buildTimelineTab(BuildContext context, bool hasAi) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final uiStyle = widget.settings.uiStyle;
    final isGlass = uiStyle == UiStyle.liquidGlass;
    final groups = DateHelpers.groupIntoTimeline(_filteredTasks);

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            children: [
              // Setup reminder banners
              if (!widget.notificationPermissionGranted)
                _SetupBanner(
                  uiStyle: uiStyle,
                  color: const Color(0xFF1677FF),
                  icon: Icons.notifications_active_rounded,
                  title: '自动捕获群通知',
                  subtitle: _shouldShowRestrictedGuide
                      ? '开启通知使用权，遇到「受限设置」可查看指引。'
                      : '开启通知使用权即可读取 QQ 和微信的通知。',
                  actionLabel: '去开启',
                  onTap: () => _handleOpenNotificationPermission(context),
                ),
              if (!widget.postNotificationPermissionGranted)
                _SetupBanner(
                  uiStyle: uiStyle,
                  color: const Color(0xFFD97706),
                  icon: Icons.notification_important_rounded,
                  title: '接收新任务与截止提醒',
                  subtitle: '允许拾务发送系统通知。',
                  actionLabel: '去允许',
                  onTap: widget.onRequestPostNotificationPermission,
                ),
              if (_showKeepAlive &&
                  !widget.keepAliveStatus.batteryOptimizedExempt)
                _SetupBanner(
                  uiStyle: uiStyle,
                  color: const Color(0xFF059669),
                  icon: Icons.shield_outlined,
                  title: '锁屏后继续接收通知',
                  subtitle: '允许后台运行，减少通知和提醒中断。',
                  actionLabel: '一键防杀',
                  onTap: widget.onRequestIgnoreBatteryOptimizations ?? () {},
                ),
              if (!hasAi)
                _SetupBanner(
                  uiStyle: uiStyle,
                  color: const Color(0xFF7C3AED),
                  icon: Icons.key_rounded,
                  title: '开启内置免费云端 AI 或填写 DeepSeek Key',
                  subtitle: '支持免 Key 云端提炼（本地先脱敏）或个人 Key 直连',
                  actionLabel: '去设置',
                  onTap: () => setState(() => _tabIndex = 2),
                ),

              // Horizontal timeline filter bar
              SizedBox(
                height: isGlass ? 48 : 54,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: isGlass ? 6 : 3,
                  ),
                  children: [
                    _FilterPill(
                      uiStyle: uiStyle,
                      first: true,
                      label: '全部 (${_countFor(TimelineNavFilter.all)})',
                      selected: widget.navFilter == TimelineNavFilter.all,
                      onTap: () =>
                          widget.onNavFilterChanged(TimelineNavFilter.all),
                    ),
                    _FilterPill(
                      uiStyle: uiStyle,
                      label:
                          '今明紧急 (${_countFor(TimelineNavFilter.urgentTwoDays)})',
                      selected:
                          widget.navFilter == TimelineNavFilter.urgentTwoDays,
                      accent: const Color(0xFFE5484D),
                      onTap: () => widget.onNavFilterChanged(
                        TimelineNavFilter.urgentTwoDays,
                      ),
                    ),
                    _FilterPill(
                      uiStyle: uiStyle,
                      label: '本周 (${_countFor(TimelineNavFilter.thisWeek)})',
                      selected: widget.navFilter == TimelineNavFilter.thisWeek,
                      accent: const Color(0xFFD97706),
                      onTap: () =>
                          widget.onNavFilterChanged(TimelineNavFilter.thisWeek),
                    ),
                    _FilterPill(
                      uiStyle: uiStyle,
                      label: '本月/后续 (${_countFor(TimelineNavFilter.later)})',
                      selected: widget.navFilter == TimelineNavFilter.later,
                      onTap: () =>
                          widget.onNavFilterChanged(TimelineNavFilter.later),
                    ),
                    _FilterPill(
                      uiStyle: uiStyle,
                      last: true,
                      label: '已完成 (${_countFor(TimelineNavFilter.completed)})',
                      selected: widget.navFilter == TimelineNavFilter.completed,
                      accent: const Color(0xFF10B981),
                      onTap: () => widget.onNavFilterChanged(
                        TimelineNavFilter.completed,
                      ),
                    ),
                  ],
                ),
              ),

              // Source filter bar (All / QQ / WeChat)
              SizedBox(
                height: isGlass ? 36 : 48,
                child: Row(
                  children: [
                    Expanded(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.only(left: 14),
                        children: [
                          _FilterPill(
                            uiStyle: uiStyle,
                            first: true,
                            label: '全部来源',
                            selected: widget.sourceFilter == null,
                            onTap: () => widget.onSourceFilterChanged(null),
                          ),
                          _FilterPill(
                            uiStyle: uiStyle,
                            label: 'QQ',
                            selected: widget.sourceFilter == TaskSource.qq,
                            accent: TaskSource.qq.color,
                            onTap: () =>
                                widget.onSourceFilterChanged(TaskSource.qq),
                          ),
                          _FilterPill(
                            uiStyle: uiStyle,
                            last: true,
                            label: '微信',
                            selected: widget.sourceFilter == TaskSource.wechat,
                            accent: TaskSource.wechat.color,
                            onTap: () =>
                                widget.onSourceFilterChanged(TaskSource.wechat),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 4, right: 14),
                      child: _ActionChip(
                        glass: isGlass,
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: '手动新建',
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => NewTaskDialog(
                            onCreate: widget.onAddManualTask,
                            glass: isGlass,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Chronological vertical timeline
            ],
          ),
        ),
        if (groups.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 110),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.timeline_rounded,
                      size: 46,
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.45,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      '当前区间暂无待办事项',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: () => setState(() => _tabIndex = 1),
                      icon: const Icon(Icons.notifications_rounded, size: 17),
                      label: const Text('前往通知捕获池测试'),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(12, 8, 14, isGlass ? 136 : 90),
            sliver: SliverList.builder(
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
                        width: 54,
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
                                  color: g.accentColor.withValues(alpha: 0.14),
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
                              color: isFirst ? Colors.transparent : railColor,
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
                                color: isLast ? Colors.transparent : railColor,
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
                                  uiStyle: uiStyle,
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
  Widget _buildInboxTab(BuildContext context, bool hasAi) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final uiStyle = widget.settings.uiStyle;
    final isGlass = uiStyle == UiStyle.liquidGlass;
    final unprocessed = widget.inbox.where((e) => !e.processed).toList();

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: AdaptiveSurface(
                  style: uiStyle,
                  isDark: isDark,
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
                                  ? 'QQ / 微信通知栏监听运行中'
                                  : '尚未开启 QQ / 微信通知监听权限',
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
                              widget.notificationPermissionGranted
                                  ? '刷新'
                                  : '去授权',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '已捕获 ${widget.inbox.length} 条 QQ / 微信通知（${unprocessed.length} 条待提炼）。收到群或私聊通知时将自动入池并${hasAi ? '由 AI 智能提炼' : '由本地规则提炼'}。',
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (ctx, constraints) {
                          final canExtract = unprocessed.isNotEmpty;
                          void paste() => _openPasteQqDialog(context);
                          final extract = widget.extracting || !canExtract
                              ? null
                              : () =>
                                    widget.onExtractNotifications(unprocessed);
                          final pasteLabel = const Text('粘贴通知');
                          final extractLabel = Text(
                            'AI 提炼 (${unprocessed.length})',
                          );
                          const pasteIcon = Icon(
                            Icons.content_paste_rounded,
                            size: 18,
                          );
                          const extractIcon = Icon(
                            Icons.auto_awesome_rounded,
                            size: 18,
                          );
                          final primary = canExtract
                              ? FilledButton.icon(
                                  onPressed: extract,
                                  icon: extractIcon,
                                  label: extractLabel,
                                )
                              : FilledButton.icon(
                                  onPressed: paste,
                                  icon: pasteIcon,
                                  label: pasteLabel,
                                );
                          final secondary = canExtract
                              ? OutlinedButton.icon(
                                  onPressed: paste,
                                  icon: pasteIcon,
                                  label: pasteLabel,
                                )
                              : OutlinedButton.icon(
                                  onPressed: null,
                                  icon: extractIcon,
                                  label: extractLabel,
                                );
                          final width =
                              constraints.maxWidth <
                                  260 * MediaQuery.textScalerOf(ctx).scale(1)
                              ? constraints.maxWidth
                              : (constraints.maxWidth - 8) / 2;
                          return Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              SizedBox(width: width, child: primary),
                              SizedBox(width: width, child: secondary),
                              SizedBox(
                                width: width,
                                child: TextButton.icon(
                                  onPressed: widget.onSimulateQqNotification,
                                  icon: const Icon(
                                    Icons.science_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('模拟 QQ 通知'),
                                ),
                              ),
                              SizedBox(
                                width: width,
                                child: TextButton.icon(
                                  onPressed:
                                      widget.onSimulateWechatNotification,
                                  icon: const Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('模拟微信通知'),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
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
                        child: const Text(
                          '清理已提炼',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (widget.inbox.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 110),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.mark_chat_unread_outlined,
                        size: 44,
                        color: theme.colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.45,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        '暂无捕获记录',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '可粘贴一条通知，或模拟 QQ、微信消息体验提炼。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(14, 4, 14, isGlass ? 104 : 24),
            sliver: SliverList.builder(
              itemCount: widget.inbox.length,
              itemBuilder: (context, i) {
                final item = widget.inbox[i];
                return AdaptiveSurface(
                  style: uiStyle,
                  isDark: isDark,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _MiniBadge(
                            text: item.sourceLabel,
                            color: item.isWechat
                                ? TaskSource.wechat.color
                                : TaskSource.qq.color,
                          ),
                          const SizedBox(width: 6),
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
                                  : () => widget.onExtractNotifications([item]),
                              child: const Text(
                                '提炼此条',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                        ],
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

  // ==================== TAB 2: SETTINGS, UI STYLE & PC LINKAGE ====================
  Future<void> _openGlassSettings() async {
    final result = await Navigator.of(context).push<GlassSettings>(
      MaterialPageRoute(builder: (_) => GlassSettingsPage(initial: widget.settings.glassSettings)),
    );
    if (result != null && mounted) {
      widget.onSaveSettings(widget.settings.copyWith(glassSettings: result));
    }
  }

  Widget _buildSettingsTab(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final uiStyle = widget.settings.uiStyle;
    final isGlass = uiStyle == UiStyle.liquidGlass;
    final blocked = widget.settings.blockedGroupKeywords;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 14, 16, isGlass ? 110 : 32),
      children: [
        AdaptiveSurface(
          style: uiStyle,
          isDark: isDark,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isGlass ? Icons.blur_on_rounded : Icons.palette_outlined,
                    size: 19,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '界面风格与外观',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (isGlass)
                    SizedBox(
                      width: 128,
                      child: prism.SegmentedControl<bool>(
                        segments: const [(false, '浅色'), (true, '深色')],
                        value: widget.settings.darkMode,
                        onChanged: (dark) => widget.onSaveSettings(
                          widget.settings.copyWith(darkMode: dark),
                        ),
                      ),
                    )
                  else
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment<bool>(
                          value: false,
                          icon: Icon(Icons.light_mode_outlined, size: 15),
                          label: Text('浅色', style: TextStyle(fontSize: 11.5)),
                        ),
                        ButtonSegment<bool>(
                          value: true,
                          icon: Icon(Icons.dark_mode_outlined, size: 15),
                          label: Text('深色', style: TextStyle(fontSize: 11.5)),
                        ),
                      ],
                      selected: {widget.settings.darkMode},
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.standard,
                      ),
                      onSelectionChanged: (sel) {
                        widget.onSaveSettings(
                          widget.settings.copyWith(darkMode: sel.first),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              UiStylePicker(
                current: uiStyle,
                isDark: isDark,
                onChanged: (nextStyle) {
                  widget.onSaveSettings(
                    widget.settings.copyWith(uiStyle: nextStyle),
                  );
                },
              ),
              if (isGlass) ...[
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('液态玻璃参数'), onPressed: _openGlassSettings,
                )),
              ],
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 1. Optional PC Collector Linkage ("查漏补缺")
        AdaptiveSurface(
          style: uiStyle,
          isDark: isDark,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.devices_rounded,
                      size: 19, color: Color(0xFF0EA5E9)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '联动电脑端（查漏补缺）',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                  _MiniBadge(
                    text: widget.settings.isCloudPaired ? '已联动电脑' : '独立运行中',
                    color: widget.settings.isCloudPaired
                        ? const Color(0xFF10B981)
                        : const Color(0xFF64748B),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '安卓端本身即可独立抓取实时通知；联动 Windows / Mac 采集器主要用于补齐免打扰群、历史消息或手机离线期间漏掉的通知，并自动同步勾选状态。',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              if (!widget.settings.isCloudPaired) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _pairCodeCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: const InputDecoration(
                          labelText: '输入电脑端 6 位配对码',
                          hintText: '例如 482916',
                          counterText: '',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: widget.cloudSyncing
                          ? null
                          : () async {
                              final code = _pairCodeCtrl.text.trim();
                              if (code.isEmpty) return;
                              await widget.onClaimCloudPairCode(
                                code,
                                _cloudUrlCtrl.text.trim(),
                              );
                              if (mounted && widget.settings.isCloudPaired) {
                                _pairCodeCtrl.clear();
                              }
                            },
                      icon: widget.cloudSyncing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.link_rounded, size: 17),
                      label: const Text('一键联动'),
                    ),
                  ],
                ),
              ] else ...[
                if (widget.lastCloudSyncNote.isNotEmpty) ...[
                  Text(
                    widget.lastCloudSyncNote,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed:
                          widget.cloudSyncing ? null : widget.onSyncWithCloud,
                      icon: widget.cloudSyncing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.cloud_sync_rounded, size: 17),
                      label: const Text('立即查漏补缺同步'),
                    ),
                    OutlinedButton.icon(
                      onPressed: widget.cloudSyncing
                          ? null
                          : widget.onDisconnectCloudSync,
                      icon: const Icon(Icons.link_off_rounded, size: 16),
                      label: const Text('解除联动'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 2. Cloud AI & DeepSeek API Card
        AdaptiveSurface(
          style: uiStyle,
          isDark: isDark,
          padding: const EdgeInsets.all(16),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_awesome_rounded,
                        size: 19, color: Color(0xFF7C3AED)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'AI 智能提炼配置',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                    ),
                    _MiniBadge(
                      text: widget.settings.aiApiKey.trim().isNotEmpty
                          ? '个人 Key'
                          : (widget.settings.useCloudAi ? '免费云端 AI' : '本机规则'),
                      color: const Color(0xFF7C3AED),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '已默认启用免费云端安全 AI（发送前自动在本机对手机号/身份证/邮箱打码，APK 不含明文密钥）；如需更高额度也可填写自己的 DeepSeek Key。',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                _SettingsSwitchTile(
                  isGlass: isGlass,
                  title: const Text('优先使用内置免费云端 AI（免填 Key）',
                      style: TextStyle(fontSize: 13.5)),
                  subtitle: const Text(
                    '留空个人 Key 时生效；云端超额或断网时自动回退本机规则',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: widget.settings.useCloudAi,
                  onChanged: (v) {
                    widget.onSaveSettings(
                      widget.settings.copyWith(useCloudAi: v, enableAi: true),
                    );
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _apiKeyCtrl,
                  obscureText: _obscureKey,
                  decoration: InputDecoration(
                    labelText: '个人 DeepSeek API Key（可选，留空免费用云端）',
                    hintText: '留空自动走免费云端 AI；或填 sk-...',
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
                _SettingsSwitchTile(
                  isGlass: isGlass,
                  title: const Text('收到新 QQ / 微信通知后自动 AI 提炼',
                      style: TextStyle(fontSize: 13.5)),
                  subtitle: const Text(
                    '会先自动过滤屏蔽群和无意义闲聊，节省额度',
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
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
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

        // Popup Notification & Deadline Reminder Card
        AdaptiveSurface(
          style: uiStyle,
          isDark: isDark,
          padding: const EdgeInsets.all(16),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              Row(
                children: [
                  const Icon(Icons.alarm_on_rounded,
                      size: 19, color: Color(0xFFD97706)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '弹窗提醒与截止前闹钟',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                    ),
                    _MiniBadge(
                      text: widget.settings.deadlineReminderEnabled
                          ? '已预约 ${widget.scheduledReminderCount} 条'
                          : '已关闭',
                      color: widget.settings.deadlineReminderEnabled
                          ? const Color(0xFF10B981)
                          : const Color(0xFF64748B),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.postNotificationPermissionGranted
                            ? '✅ 已开启系统通知弹窗权限'
                            : '⚠️ 未开启通知权限，后台提炼与截止闹钟将无法弹窗',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: widget.postNotificationPermissionGranted
                          ? widget.onOpenAppNotificationSettings
                          : widget.onRequestPostNotificationPermission,
                      child: Text(widget.postNotificationPermissionGranted
                          ? '通知设置'
                          : '立即开启'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _SettingsSwitchTile(
                  isGlass: isGlass,
                  title: const Text('后台提炼出新作业立刻弹通知',
                      style: TextStyle(fontSize: 13.5)),
                  subtitle: const Text(
                    '即使拾务在后台或已关闭，收到 QQ / 微信作业通知后也会自动调 DeepSeek 提炼并弹窗',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: widget.settings.notifyOnNewTask,
                  onChanged: (v) {
                    widget.onSaveSettings(
                      widget.settings.copyWith(notifyOnNewTask: v),
                    );
                  },
                ),
                _SettingsSwitchTile(
                  isGlass: isGlass,
                  title: const Text('作业截止前定时弹窗提醒',
                      style: TextStyle(fontSize: 13.5)),
                  subtitle: const Text(
                    '按截止时间自动注册系统定时闹钟，完成或删除任务后自动取消；重启手机自动恢复',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: widget.settings.deadlineReminderEnabled,
                  onChanged: (v) {
                    widget.onSaveSettings(
                      widget.settings.copyWith(deadlineReminderEnabled: v),
                    );
                  },
                ),
                if (widget.settings.deadlineReminderEnabled) ...[
                  const SizedBox(height: 6),
                  Text(
                    '提前多久弹窗提醒：',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: const [
                      (30, '提前 30 分钟'),
                      (60, '提前 1 小时'),
                      (120, '提前 2 小时'),
                      (360, '提前 6 小时'),
                      (1440, '提前 1 天'),
                    ].map((opt) {
                      final selected =
                          widget.settings.deadlineReminderMinutes == opt.$1;
                      return ChoiceChip(
                        label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                        selected: selected,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          widget.onSaveSettings(
                            widget.settings
                                .copyWith(deadlineReminderMinutes: opt.$1),
                          );
                        },
                      );
                    }).toList(),
                  ),
                  if (!widget.exactAlarmPermissionGranted) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '提示：未授予“精准闹钟”权限，定时提醒可能存在数分钟系统延迟。',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: widget.onOpenExactAlarmSettings,
                          child: const Text('开启精准闹钟',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: widget.onSendTestNotification,
                      icon: const Icon(Icons.notifications_active_outlined,
                          size: 16),
                      label: const Text('立即测试弹窗',
                          style: TextStyle(fontSize: 12.5)),
                    ),
                    OutlinedButton.icon(
                      onPressed: widget.onScheduleTestReminder,
                      icon: const Icon(Icons.timer_outlined, size: 16),
                      label: const Text('10 秒后定时测试',
                          style: TextStyle(fontSize: 12.5)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),

        if (_showKeepAlive) ...[
          // Keep-alive & Anti-kill Card
          AdaptiveSurface(
            style: uiStyle,
            isDark: isDark,
            padding: const EdgeInsets.all(16),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                Row(
                  children: [
                    const Icon(Icons.shield_rounded,
                        size: 19, color: Color(0xFF10B981)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '防杀后台与后台保活',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                    ),
                    _MiniBadge(
                      text: widget.keepAliveStatus.isReady
                          ? '保活已就绪'
                          : '建议完善保活',
                      color: widget.keepAliveStatus.isReady
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '安卓国产系统容易清理后台应用导致通知监听中断。开启常驻保活、电池优化白名单与自启动后，即使切换应用或锁屏也能持续捕获群作业。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                _SettingsSwitchTile(
                  isGlass: isGlass,
                  title: const Text('常驻前台保活服务',
                      style: TextStyle(fontSize: 13.5)),
                  subtitle: Text(
                    widget.settings.keepAliveEnabled
                        ? (widget.keepAliveStatus.foregroundServiceRunning
                            ? '静默常驻通知守护中，防止系统清理后台进程'
                            : '已启用常驻保活（极低打扰静默通知）')
                        : '已关闭，部分机型锁屏后可能回收通知监听',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  value: widget.settings.keepAliveEnabled,
                  onChanged: (v) {
                    if (widget.onToggleKeepAlive != null) {
                      widget.onToggleKeepAlive!(v);
                    } else {
                      widget.onSaveSettings(
                        widget.settings.copyWith(keepAliveEnabled: v),
                      );
                    }
                  },
                ),
                const Divider(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.keepAliveStatus.batteryOptimizedExempt
                            ? '✅ 已加入电池优化白名单（允许不受限后台运行）'
                            : '⚠️ 未豁免电池优化，息屏后可能被系统限制后台',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed:
                          widget.onRequestIgnoreBatteryOptimizations ?? () {},
                      child: const Text('一键忽略电池优化'),
                    ),
                  ],
                ),
                const Divider(height: 20),
                Text(
                  '已识别机型：${widget.keepAliveStatus.oemLabel}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.keepAliveStatus.oemGuide,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: widget.onOpenOemAutoStartSettings ?? () {},
                  icon: const Icon(Icons.settings_power_rounded, size: 17),
                  label: const Text('跳转自启动/耗电设置'),
                ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],

        // Android Permission & QQ Setup Guide Card
        AdaptiveSurface(
          style: uiStyle,
          isDark: isDark,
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
                      'Android 权限与 QQ / 微信配合指南',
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
                            ? '✅ 已开启「拾务 QQ/微信通知监听」权限'
                            : '⚠️ 未开启通知使用权，目前无法自动捕获 QQ / 微信通知',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: widget.notificationPermissionGranted
                          ? widget.onOpenPermissionSettings
                          : () => _handleOpenNotificationPermission(context),
                      child: const Text('系统设置'),
                    ),
                  ],
                ),
                if (_showKeepAlive) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () =>
                            _showRestrictedSettingsGuideSheet(context),
                        icon: const Icon(Icons.lock_open_rounded, size: 16),
                        label: const Text(
                          '遇到「受限设置」点此解锁',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _openAppDetailsSettings,
                        icon: const Icon(Icons.app_settings_alt_outlined,
                            size: 16),
                        label: const Text(
                          '直接打开应用信息',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                ],
                const Divider(height: 22),
                Text(
                  '为保证 QQ 和微信课程群通知不被漏掉，建议确认以下 5 项：\n'
                  '1. Android 13+ 直接下载安装包若遇「受限设置 / Restricted settings」，点上方「直接打开应用信息」→ 右上角 ⋮（或页面底部）→「允许受限设置」，再回「通知使用权」开启；\n'
                  '2. 手机 QQ → 设置 → 消息通知 → 打开「通知显示消息内容」；\n'
                  '3. 手机微信 → 我 → 设置 → 新消息通知 → 打开「通知显示消息详情」；\n'
                  '4. 核心班级/教务群取消免打扰（普通免打扰群发 @全体成员 / @所有人 也会被捕获）；\n'
                  '5. 在系统「耗电/电池管理」中将「拾务」设为允许后台运行与自启动。',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
        ),

        const SizedBox(height: 14),

        // Blocked groups card
        AdaptiveSurface(
          style: uiStyle,
          isDark: isDark,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
                Row(
                  children: [
                    const Text(
                      '屏蔽噪声群关键词（QQ / 微信通用）',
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

  bool get _shouldShowRestrictedGuide =>
      !widget.notificationPermissionGranted &&
      (widget.keepAliveStatus.likelyRestrictedSideload ||
          widget.keepAliveStatus.androidSdkInt >= 33);

  void _openAppDetailsSettings() {
    if (widget.onOpenAppDetailsSettings != null) {
      widget.onOpenAppDetailsSettings!();
    } else {
      AndroidQqBridge.openAppDetailsSettings();
    }
  }

  void _handleOpenNotificationPermission(BuildContext context) {
    if (_shouldShowRestrictedGuide) {
      _showRestrictedSettingsGuideSheet(context);
    } else {
      widget.onOpenPermissionSettings();
    }
  }

  Future<void> _showSheet(
    BuildContext context, {
    required WidgetBuilder builder,
  }) {
    final glass = widget.settings.uiStyle == UiStyle.liquidGlass;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: !glass,
      backgroundColor: glass ? Colors.transparent : null,
      elevation: glass ? 0 : null,
      barrierColor: glass ? const Color(0x500D172B) : null,
      builder: (ctx) {
        if (!glass) return builder(ctx);
        return TaskLineGlassPane(
          modal: true,
          radius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                button: true,
                label: MaterialLocalizations.of(ctx).modalBarrierDismissLabel,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.pop(ctx),
                  child: SizedBox(
                    width: 56,
                    height: 40,
                    child: Center(
                      child: Container(
                        width: 32,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Theme.of(ctx).colorScheme.onSurface
                              .withValues(alpha: .38),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Flexible(child: builder(ctx)),
            ],
          ),
        );
      },
    );
  }

  void _showRestrictedSettingsGuideSheet(BuildContext context) {
    _showSheet(
      context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final isDark = theme.brightness == Brightness.dark;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.lock_open_rounded,
                        size: 21, color: Color(0xFF1677FF)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '解除「受限设置」并开启通知使用权',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B)
                        .withValues(alpha: isDark ? 0.16 : 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    'Android 13+ 系统会自动限制浏览器 / 微信 / QQ 直接下载安装的 APK 开启「通知使用权」（与电脑 adb 刷入不同）。这是安卓系统安全规则，按以下 3 步 10 秒即可永久解除：',
                    style: TextStyle(
                      fontSize: 12.2,
                      height: 1.48,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _RestrictedStepRow(
                  index: '1',
                  title: '先点一次灰色开关（触发解锁入口）',
                  detail:
                      '点下方「打开通知使用权」→ 找到「拾务」→ 点一次灰色开关（弹出“受限设置 / Restricted settings”提示后点确定返回即可）。',
                ),
                const SizedBox(height: 10),
                _RestrictedStepRow(
                  index: '2',
                  title: '在「应用信息」中允许受限设置',
                  detail:
                      '点下方「直接打开应用信息」→ 点击右上角「⋮」菜单（部分 Android 15/16 机型在页面最底部）→ 点「允许受限设置 / Allow restricted settings」并验证指纹或锁屏密码。',
                ),
                const SizedBox(height: 10),
                _RestrictedStepRow(
                  index: '3',
                  title: '返回开启「拾务」开关',
                  detail:
                      '再次点下方「打开通知使用权」→ 此时「拾务」开关已可正常打开，允许后返回即可自动监听 QQ / 微信通知。',
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: widget.onOpenPermissionSettings,
                    icon: const Icon(Icons.notifications_active_rounded,
                        size: 18),
                    label: const Text('第 1 / 3 步：打开通知使用权'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: _openAppDetailsSettings,
                    icon: const Icon(Icons.app_settings_alt_rounded, size: 18),
                    label: const Text('第 2 步：直接打开「应用信息」'),
                  ),
                ),
                const SizedBox(height: 4),
                Center(
                  child: TextButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      widget.onRefreshPermission();
                    },
                    child: const Text('我已开启，刷新授权状态'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openPasteQqDialog(BuildContext context) {
    final groupCtrl = TextEditingController(text: '课程通知群');
    final textCtrl = TextEditingController();
    var selectedSource = TaskSource.qq;
    _showSheet(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SingleChildScrollView(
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
                '粘贴 QQ / 微信通知 → DeepSeek 提炼',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              if (widget.settings.uiStyle == UiStyle.liquidGlass)
                GlassChoiceBar<TaskSource>(
                  options: const [
                    (TaskSource.qq, 'QQ'),
                    (TaskSource.wechat, '微信'),
                  ],
                  selected: selectedSource,
                  onChanged: (v) => setSheetState(() => selectedSource = v),
                )
              else
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('QQ'),
                      selected: selectedSource == TaskSource.qq,
                      selectedColor: TaskSource.qq.color.withValues(
                        alpha: 0.16,
                      ),
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) =>
                          setSheetState(() => selectedSource = TaskSource.qq),
                    ),
                    ChoiceChip(
                      label: const Text('微信'),
                      selected: selectedSource == TaskSource.wechat,
                      selectedColor: TaskSource.wechat.color.withValues(
                        alpha: 0.16,
                      ),
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setSheetState(
                        () => selectedSource = TaskSource.wechat,
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 10),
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
                  labelText: '通知正文',
                  hintText: '长按复制 QQ 或微信群里的作业/实验/考试通知粘贴到这里…',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: textCtrl,
                  builder: (_, value, _) => FilledButton.icon(
                    onPressed: value.text.trim().isEmpty
                        ? null
                        : () {
                            final txt = textCtrl.text.trim();
                            if (txt.isEmpty) return;
                            Navigator.of(ctx).pop();
                            widget.onIngestManualQqText(
                              groupCtrl.text.trim().isEmpty
                                  ? '${selectedSource.label} 粘贴导入'
                                  : groupCtrl.text.trim(),
                              txt,
                              selectedSource,
                            );
                          },
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: const Text('立即用 DeepSeek 提炼到时间线'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openTaskSheet(BuildContext context, TodoTask task) {
    _showSheet(
      context,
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
                '原始聊天依据',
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
  final UiStyle uiStyle;
  final VoidCallback onToggle;
  final VoidCallback onTap;

  const _MobileTaskCard({
    required this.task,
    required this.isDark,
    required this.uiStyle,
    required this.onToggle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGlass = uiStyle == UiStyle.liquidGlass;
    final accent =
        task.isCompleted ? const Color(0xFF94A3B8) : task.priority.color;

    final innerContent = ClipRRect(
      borderRadius: BorderRadius.circular(isGlass ? 18 : 12),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: isGlass ? 3 : 4,
              margin: isGlass
                  ? const EdgeInsets.fromLTRB(2, 12, 0, 12)
                  : EdgeInsets.zero,
              decoration: BoxDecoration(
                color: isGlass && task.priority != TaskPriority.urgent
                    ? Colors.transparent
                    : accent,
                borderRadius: isGlass ? BorderRadius.circular(99) : null,
              ),
            ),
            Expanded(
              child: Padding(
                padding: isGlass
                    ? const EdgeInsets.fromLTRB(10, 12, 12, 12)
                    : const EdgeInsets.fromLTRB(10, 10, 12, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!isGlass)
                      Checkbox(
                        value: task.isCompleted,
                        semanticLabel: task.isCompleted ? '标为未完成' : '标记已完成',
                        onChanged: (_) => onToggle(),
                      )
                    else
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
                            style: (isGlass ? const TextStyle(fontSize: 15, fontWeight: FontWeight.w600) : theme.textTheme.titleMedium!).copyWith(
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
                                text: task.source.label,
                                color: task.source.color,
                              ),
                              _MiniBadge(
                                text: task.dueLabel,
                                color: DateHelpers.accentForDate(task.dueDate),
                              ),
                              if (task.extractedByAi)
                                _MiniBadge(
                                  text: 'AI',
                                  color: const Color(0xFF7C3AED),
                                ),
                              Text(
                                task.chatName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: theme.colorScheme.onSurfaceVariant,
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
    );

    return AdaptiveSurface(
      style: uiStyle,
      isDark: isDark,
      borderRadius: 15,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(isGlass ? 18 : 13),
          child: innerContent,
        ),
      ),
    );
  }
}

class _SetupBanner extends StatelessWidget {
  final UiStyle uiStyle;
  final Color color;
  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onTap;

  const _SetupBanner({
    this.uiStyle = UiStyle.flat,
    required this.color,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final glass = uiStyle == UiStyle.liquidGlass;
    final ink = glass
        ? GlassColors(isDark).accentInk(color)
        : scheme.onSecondaryContainer;
    return AdaptiveSurface(
      style: uiStyle,
      isDark: isDark,
      borderRadius: 13,
      accentTint: color,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
      child: Row(
        children: [
          Icon(icon, size: 19, color: ink),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: glass
                      ? TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        )
                      : Theme.of(context).textTheme.titleSmall
                            ?.copyWith(color: ink),
                ),
                Text(
                  subtitle,
                  style: glass
                      ? TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)
                      : Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: ink),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(foregroundColor: ink),
            child: Text(
              actionLabel,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.glass,
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final bool glass;
  final Widget icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (!glass) {
      return ActionChip(avatar: icon, label: Text(label), onPressed: onPressed);
    }
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: Theme.of(context).textTheme.labelMedium,
      ),
      icon: icon,
      label: Text(label),
      onPressed: onPressed,
    );
  }
}

class _FilterPill extends StatelessWidget {
  final UiStyle uiStyle;
  final String label;
  final bool selected;
  final Color? accent;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  const _FilterPill({
    this.uiStyle = UiStyle.flat,
    required this.label,
    required this.selected,
    this.accent,
    this.first = false,
    this.last = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGlass = uiStyle == UiStyle.liquidGlass;
    final color = accent ?? theme.colorScheme.primary;
    return Padding(
      padding: EdgeInsets.only(right: isGlass ? 6 : 2),
      child: isGlass
          ? Semantics(
              selected: selected,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: TaskLineGlassPane(
                  radius: BorderRadius.circular(28),
                  accent: selected ? color : null,
                  child: prism.TextButton(
                    style: prism.ButtonStyle.from(
                      foregroundColor: theme.colorScheme.onSurface,
                      backgroundColor: selected
                          ? color.withValues(alpha: .23)
                          : Colors.transparent,
                      minimumSize: const Size(44, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      textStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    onPressed: onTap,
                    child: Text(label),
                  ),
                ),
              ),
            )
          : ExpressiveFilterButton(
              label: label,
              selected: selected,
              first: first,
              last: last,
              onPressed: onTap,
            ),
    );
  }
}

class _SettingsSwitchTile extends StatelessWidget {
  final bool isGlass;
  final Widget title;
  final Widget subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingsSwitchTile({
    required this.isGlass,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (!isGlass) {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: title,
        subtitle: subtitle,
        value: value,
        onChanged: onChanged,
      );
    }
    return MergeSemantics(
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        title: title,
        subtitle: subtitle,
        onTap: () => onChanged(!value),
        trailing: prism.Switch(value: value, onChanged: onChanged),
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
          color: GlassColors(Theme.of(context).brightness == Brightness.dark).accentInk(color),
        ),
      ),
    );
  }
}

class _RestrictedStepRow extends StatelessWidget {
  final String index;
  final String title;
  final String detail;

  const _RestrictedStepRow({
    required this.index,
    required this.title,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          margin: const EdgeInsets.only(top: 1),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            index,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: TextStyle(
                  fontSize: 12.2,
                  height: 1.45,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
