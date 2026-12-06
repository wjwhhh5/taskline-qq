import 'package:flutter/material.dart';

import '../models/task_models.dart';
import '../utils/date_helpers.dart';

class NewTaskDialog extends StatefulWidget {
  final ValueChanged<TodoTask> onCreate;

  const NewTaskDialog({super.key, required this.onCreate});

  @override
  State<NewTaskDialog> createState() => _NewTaskDialogState();
}

class _NewTaskDialogState extends State<NewTaskDialog> {
  final _titleCtrl = TextEditingController();
  final _summaryCtrl = TextEditingController();
  DateTime? _dueDate = DateTime.now().add(const Duration(days: 1));
  TaskCategory _category = TaskCategory.homework;
  TaskPriority _priority = TaskPriority.normal;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _summaryCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? now,
      firstDate: now.subtract(const Duration(days: 7)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() => _dueDate = DateTime(picked.year, picked.month, picked.day, 18, 0));
    }
  }

  void _submit() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) return;
    final now = DateTime.now();
    final dueLabel = _dueDate != null
        ? '${_dueDate!.month}月${_dueDate!.day}日'
        : '持续跟进';

    widget.onCreate(TodoTask(
      id: 'manual_${now.millisecondsSinceEpoch}',
      title: title,
      summary: _summaryCtrl.text.trim(),
      source: TaskSource.manual,
      chatName: '手动添加',
      chatId: 'manual',
      sender: '我',
      dueDate: _dueDate,
      dueLabel: dueLabel,
      messageTime: now,
      category: _category,
      priority: _priority,
      fingerprint: 'manual:${now.millisecondsSinceEpoch}',
    ));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 460,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '新建时间线待办',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _titleCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '任务标题',
                  hintText: '例如：打印四六级准考证',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _summaryCtrl,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(
                  labelText: '补充说明（可选）',
                  hintText: '地点、提交方式或备注…',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today_rounded, size: 15),
                    label: Text(
                      _dueDate != null
                          ? '截止：${DateHelpers.formatShortDate(_dueDate!)}'
                          : '无固定截止日期',
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_dueDate != null)
                    TextButton(
                      onPressed: () => setState(() => _dueDate = null),
                      child: const Text('改为持续跟进'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<TaskPriority>(
                segments: TaskPriority.values
                    .map((p) => ButtonSegment(
                          value: p,
                          label: Text(p.label, style: const TextStyle(fontSize: 12)),
                        ))
                    .toList(),
                selected: {_priority},
                onSelectionChanged: (s) => setState(() => _priority = s.first),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: TaskCategory.values
                    .map((c) => ChoiceChip(
                          label: Text(c.label, style: const TextStyle(fontSize: 12)),
                          selected: c == _category,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() => _category = c),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _submit,
                    child: const Text('添加到时间线'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
