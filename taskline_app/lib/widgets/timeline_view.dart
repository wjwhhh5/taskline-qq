import 'package:flutter/material.dart';

import '../models/task_models.dart';
import '../utils/date_helpers.dart';

class TimelineView extends StatelessWidget {
  final List<TimelineDayGroup> groups;
  final String? selectedTaskId;
  final ValueChanged<TodoTask> onSelectTask;
  final ValueChanged<TodoTask> onToggleComplete;
  final VoidCallback onSyncPressed;

  const TimelineView({
    super.key,
    required this.groups,
    required this.selectedTaskId,
    required this.onSelectTask,
    required this.onToggleComplete,
    required this.onSyncPressed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (groups.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.timeline_rounded,
                size: 32,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '当前筛选条件下暂无待办事项',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '点击右上角「同步最新消息」或切换左侧筛选视图',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.tonalIcon(
              onPressed: onSyncPressed,
              icon: const Icon(Icons.sync_rounded, size: 18),
              label: const Text('立即同步 QQ & 微信'),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 36),
      itemCount: groups.length,
      itemBuilder: (context, index) {
        final group = groups[index];
        final isLast = index == groups.length - 1;
        return _TimelineDaySection(
          group: group,
          isFirst: index == 0,
          isLast: isLast,
          isDark: isDark,
          selectedTaskId: selectedTaskId,
          onSelectTask: onSelectTask,
          onToggleComplete: onToggleComplete,
        );
      },
    );
  }
}

class _TimelineDaySection extends StatelessWidget {
  final TimelineDayGroup group;
  final bool isFirst;
  final bool isLast;
  final bool isDark;
  final String? selectedTaskId;
  final ValueChanged<TodoTask> onSelectTask;
  final ValueChanged<TodoTask> onToggleComplete;

  const _TimelineDaySection({
    required this.group,
    required this.isFirst,
    required this.isLast,
    required this.isDark,
    required this.selectedTaskId,
    required this.onSelectTask,
    required this.onToggleComplete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final railColor = isDark
        ? const Color(0xFF2D3340)
        : const Color(0xFFE2E8F0);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left Date Column
          SizedBox(
            width: 98,
            child: Padding(
              padding: const EdgeInsets.only(top: 6, right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    group.dateTitle,
                    style: TextStyle(
                      fontSize: group.day == null ? 15 : 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    group.weekdayLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: group.accentColor.withValues(
                        alpha: isDark ? 0.22 : 0.12,
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      group.relativeBadge,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: group.accentColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Center Vertical Timeline Rail + Glowing Node
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Container(
                  width: 2,
                  height: 12,
                  color: isFirst ? Colors.transparent : railColor,
                ),
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: group.accentColor,
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF14171F)
                          : const Color(0xFFF6F7F9),
                      width: 2.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: group.accentColor.withValues(alpha: 0.35),
                        blurRadius: 8,
                        spreadRadius: 1,
                      ),
                    ],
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

          const SizedBox(width: 12),

          // Right Task Cards Column
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < group.tasks.length; i++) ...[
                    _TimelineTaskCard(
                      task: group.tasks[i],
                      isSelected: group.tasks[i].id == selectedTaskId,
                      isDark: isDark,
                      onTap: () => onSelectTask(group.tasks[i]),
                      onToggle: () => onToggleComplete(group.tasks[i]),
                    ),
                    if (i < group.tasks.length - 1) const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineTaskCard extends StatefulWidget {
  final TodoTask task;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;
  final VoidCallback onToggle;

  const _TimelineTaskCard({
    required this.task,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
    required this.onToggle,
  });

  @override
  State<_TimelineTaskCard> createState() => _TimelineTaskCardState();
}

class _TimelineTaskCardState extends State<_TimelineTaskCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = widget.task;

    final cardBg = widget.isDark
        ? (widget.isSelected
            ? const Color(0xFF212838)
            : _hovered
                ? const Color(0xFF1C212D)
                : const Color(0xFF181C26))
        : (widget.isSelected
            ? const Color(0xFFF3F7FF)
            : Colors.white);

    final borderColor = widget.isSelected
        ? theme.colorScheme.primary
        : (_hovered
            ? (widget.isDark
                ? const Color(0xFF3A4356)
                : const Color(0xFFCBD5E1))
            : (widget.isDark
                ? const Color(0xFF262C3B)
                : const Color(0xFFE6EAF0)));

    final accentColor = t.isCompleted
        ? const Color(0xFF94A3B8)
        : t.priority.color;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: borderColor,
              width: widget.isSelected ? 1.5 : 1,
            ),
            boxShadow: [
              if (!widget.isDark)
                BoxShadow(
                  color: Colors.black.withValues(alpha: _hovered ? 0.06 : 0.03),
                  blurRadius: _hovered ? 12 : 6,
                  offset: const Offset(0, 2),
                ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Subtle priority bar
                  Container(width: 4, color: accentColor),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Interactive checkbox
                          Padding(
                            padding: const EdgeInsets.only(top: 1, right: 12),
                            child: InkWell(
                              onTap: widget.onToggle,
                              borderRadius: BorderRadius.circular(20),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: t.isCompleted
                                      ? const Color(0xFF10B981)
                                      : Colors.transparent,
                                  border: Border.all(
                                    color: t.isCompleted
                                        ? const Color(0xFF10B981)
                                        : accentColor.withValues(alpha: 0.75),
                                    width: 1.8,
                                  ),
                                ),
                                child: t.isCompleted
                                    ? const Icon(
                                        Icons.check_rounded,
                                        size: 14,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          ),

                          // Content column
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        t.title,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          height: 1.3,
                                          decoration: t.isCompleted
                                              ? TextDecoration.lineThrough
                                              : null,
                                          color: t.isCompleted
                                              ? theme.colorScheme.onSurfaceVariant
                                              : theme.colorScheme.onSurface,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _DueChip(
                                      label: t.dueLabel,
                                      color: t.isCompleted
                                          ? const Color(0xFF94A3B8)
                                          : DateHelpers.accentForDate(t.dueDate),
                                      isDark: widget.isDark,
                                    ),
                                  ],
                                ),
                                if (t.summary.isNotEmpty) ...[
                                  const SizedBox(height: 5),
                                  Text(
                                    t.summary,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 1.45,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 9),
                                Wrap(
                                  spacing: 7,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    // Platform pill
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: widget.isDark
                                            ? t.source.color
                                                .withValues(alpha: 0.2)
                                            : t.source.softColor,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(
                                              color: t.source.color,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            t.source.label,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: t.source.color,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),

                                    // Category pill
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: widget.isDark
                                            ? const Color(0xFF252B3B)
                                            : const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            t.category.icon,
                                            size: 12,
                                            color: theme
                                                .colorScheme.onSurfaceVariant,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            t.category.label,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: theme
                                                  .colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),

                                    if (t.extractedByAi)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF7C3AED)
                                              .withValues(alpha: 0.12),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.auto_awesome_rounded,
                                              size: 11,
                                              color: Color(0xFF7C3AED),
                                            ),
                                            SizedBox(width: 3),
                                            Text(
                                              'AI 提炼',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFF7C3AED),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),

                                    // Source group + message time
                                    Text(
                                      '${t.chatName} · ${DateHelpers.formatDateTime(t.messageTime)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: theme
                                            .colorScheme.onSurfaceVariant
                                            .withValues(alpha: 0.8),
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

class _DueChip extends StatelessWidget {
  final String label;
  final Color color;
  final bool isDark;

  const _DueChip({
    required this.label,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
