import 'package:flutter/material.dart';

import '../models/task_models.dart';
import '../utils/date_helpers.dart';

class TaskInspector extends StatefulWidget {
  final TodoTask task;
  final VoidCallback onClose;
  final ValueChanged<TodoTask> onUpdate;
  final VoidCallback onDelete;
  final ValueChanged<String> onBlockGroup;

  const TaskInspector({
    super.key,
    required this.task,
    required this.onClose,
    required this.onUpdate,
    required this.onDelete,
    required this.onBlockGroup,
  });

  @override
  State<TaskInspector> createState() => _TaskInspectorState();
}

class _TaskInspectorState extends State<TaskInspector> {
  late TextEditingController _titleCtrl;
  late TextEditingController _summaryCtrl;
  late TextEditingController _notesCtrl;
  late TextEditingController _dueLabelCtrl;

  @override
  void initState() {
    super.initState();
    _initControllers(widget.task);
  }

  @override
  void didUpdateWidget(covariant TaskInspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.task.id != widget.task.id) {
      _titleCtrl.dispose();
      _summaryCtrl.dispose();
      _notesCtrl.dispose();
      _dueLabelCtrl.dispose();
      _initControllers(widget.task);
    }
  }

  void _initControllers(TodoTask t) {
    _titleCtrl = TextEditingController(text: t.title);
    _summaryCtrl = TextEditingController(text: t.summary);
    _notesCtrl = TextEditingController(text: t.notes);
    _dueLabelCtrl = TextEditingController(text: t.dueLabel);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _summaryCtrl.dispose();
    _notesCtrl.dispose();
    _dueLabelCtrl.dispose();
    super.dispose();
  }

  void _commitTextEdits() {
    widget.onUpdate(widget.task.copyWith(
      title: _titleCtrl.text.trim().isEmpty
          ? widget.task.title
          : _titleCtrl.text.trim(),
      summary: _summaryCtrl.text.trim(),
      notes: _notesCtrl.text.trim(),
      dueLabel: _dueLabelCtrl.text.trim().isEmpty
          ? widget.task.dueLabel
          : _dueLabelCtrl.text.trim(),
    ));
  }

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: widget.task.dueDate ?? now,
      firstDate: now.subtract(const Duration(days: 60)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null) {
      final newDt = DateTime(picked.year, picked.month, picked.day, 18, 0);
      final label = '${picked.month}月${picked.day}日';
      _dueLabelCtrl.text = label;
      widget.onUpdate(widget.task.copyWith(
        dueDate: newDt,
        dueLabel: label,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final t = widget.task;

    final panelBg = isDark ? const Color(0xFF151922) : Colors.white;
    final dividerColor =
        isDark ? const Color(0xFF262C3B) : const Color(0xFFE6EAF0);

    return Container(
      width: 370,
      decoration: BoxDecoration(
        color: panelBg,
        border: Border(left: BorderSide(color: dividerColor)),
      ),
      child: Column(
        children: [
          // Top bar
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: dividerColor)),
            ),
            child: Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: isDark
                        ? t.source.color.withValues(alpha: 0.2)
                        : t.source.softColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${t.source.label} 来源详情',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: t.source.color,
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '关闭详情',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),

          // Scrollable content
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                // Complete toggle button
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () {
                          widget.onUpdate(t.copyWith(
                            isCompleted: !t.isCompleted,
                            completedAt: !t.isCompleted ? DateTime.now() : null,
                            clearCompletedAt: t.isCompleted,
                          ));
                        },
                        icon: Icon(
                          t.isCompleted
                              ? Icons.replay_rounded
                              : Icons.check_circle_outline_rounded,
                          size: 18,
                        ),
                        label: Text(t.isCompleted ? '标记为未完成' : '标记已完成'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                _FieldLabel('任务标题'),
                TextField(
                  controller: _titleCtrl,
                  maxLines: 2,
                  minLines: 1,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: _inputDeco(isDark, '输入任务标题'),
                  onEditingComplete: _commitTextEdits,
                  onTapOutside: (_) => _commitTextEdits(),
                ),
                const SizedBox(height: 14),

                _FieldLabel('截止时间与时间线位置'),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _dueLabelCtrl,
                        style: const TextStyle(fontSize: 13),
                        decoration: _inputDeco(isDark, '如 12月4日 18:00'),
                        onEditingComplete: _commitTextEdits,
                        onTapOutside: (_) => _commitTextEdits(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _pickDueDate,
                      icon: const Icon(Icons.calendar_today_rounded, size: 14),
                      label: Text(
                        t.dueDate != null
                            ? DateHelpers.formatShortDate(t.dueDate!)
                            : '选日期',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    if (t.dueDate != null)
                      IconButton(
                        tooltip: '改为无固定截止（持续跟进）',
                        onPressed: () {
                          _dueLabelCtrl.text = '持续跟进';
                          widget.onUpdate(t.copyWith(
                            clearDueDate: true,
                            dueLabel: '持续跟进',
                          ));
                        },
                        icon: const Icon(Icons.event_busy_rounded, size: 17),
                      ),
                  ],
                ),
                const SizedBox(height: 14),

                _FieldLabel('优先级'),
                SegmentedButton<TaskPriority>(
                  segments: TaskPriority.values
                      .map((p) => ButtonSegment(
                            value: p,
                            label: Text(p.label, style: const TextStyle(fontSize: 12)),
                          ))
                      .toList(),
                  selected: {t.priority},
                  onSelectionChanged: (set) {
                    widget.onUpdate(t.copyWith(priority: set.first));
                  },
                ),
                const SizedBox(height: 14),

                _FieldLabel('分类标签'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: TaskCategory.values.map((c) {
                    final selected = c == t.category;
                    return ChoiceChip(
                      label: Text(c.label, style: const TextStyle(fontSize: 12)),
                      selected: selected,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) =>
                          widget.onUpdate(t.copyWith(category: c)),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),

                _FieldLabel('任务说明'),
                TextField(
                  controller: _summaryCtrl,
                  maxLines: 4,
                  minLines: 2,
                  style: const TextStyle(fontSize: 13, height: 1.45),
                  decoration: _inputDeco(isDark, '具体要求、提交方式、地点等'),
                  onEditingComplete: _commitTextEdits,
                  onTapOutside: (_) => _commitTextEdits(),
                ),
                const SizedBox(height: 14),

                _FieldLabel('个人备注'),
                TextField(
                  controller: _notesCtrl,
                  maxLines: 3,
                  minLines: 1,
                  style: const TextStyle(fontSize: 13),
                  decoration: _inputDeco(isDark, '添加自己的进度记录或备注…'),
                  onEditingComplete: _commitTextEdits,
                  onTapOutside: (_) => _commitTextEdits(),
                ),

                const SizedBox(height: 20),
                Divider(color: dividerColor),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Icon(
                      Icons.forum_outlined,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '原始聊天记录依据 (${t.evidences.length})',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (t.evidences.isEmpty)
                  Text(
                    '此任务为手动创建，无关联聊天记录。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                else
                  ...t.evidences.map((ev) => Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1E2433)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: dividerColor),
                        ),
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
                                    overflow: TextOverflow.ellipsis,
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
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.5,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      )),
              ],
            ),
          ),

          // Footer quick actions
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: dividerColor)),
            ),
            child: Row(
              children: [
                if (t.source != TaskSource.manual && t.chatName.isNotEmpty)
                  TextButton.icon(
                    onPressed: () {
                      final primaryChat = t.chatName.split(' / ').first.trim();
                      widget.onBlockGroup(primaryChat);
                    },
                    icon: const Icon(Icons.block_rounded, size: 16),
                    label: const Text('屏蔽此群', style: TextStyle(fontSize: 12.5)),
                  ),
                const Spacer(),
                TextButton.icon(
                  onPressed: widget.onDelete,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFE5484D),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text('删除', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDeco(bool isDark, String hint) {
    return InputDecoration(
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: isDark ? const Color(0xFF1E2433) : const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF2D3548) : const Color(0xFFE2E8F0),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF2D3548) : const Color(0xFFE2E8F0),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
