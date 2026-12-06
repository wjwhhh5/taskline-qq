import 'package:flutter/material.dart';

import '../models/task_models.dart';

enum TimelineNavFilter { all, urgentTwoDays, thisWeek, later, completed }

class TimelineDayGroup {
  final String key;
  final DateTime? day;
  final String dateTitle;
  final String weekdayLabel;
  final String relativeBadge;
  final Color accentColor;
  final List<TodoTask> tasks;

  const TimelineDayGroup({
    required this.key,
    required this.day,
    required this.dateTitle,
    required this.weekdayLabel,
    required this.relativeBadge,
    required this.accentColor,
    required this.tasks,
  });
}

class DateHelpers {
  static const List<String> _weekdays = [
    '',
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  static String weekday(DateTime dt) => _weekdays[dt.weekday];

  static String formatShortDate(DateTime dt) =>
      '${dt.month}月${dt.day}日';

  static String formatDateTime(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$m-$d $hh:$mm';
  }

  static String formatFullHeaderDate(DateTime dt) =>
      '${dt.year}年${dt.month}月${dt.day}日 ${weekday(dt)}';

  static DateTime dayOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  static int dayDiffFromToday(DateTime dt) {
    final today = dayOnly(DateTime.now());
    return dayOnly(dt).difference(today).inDays;
  }

  static String countdownText(DateTime? dueDate, String fallback) {
    if (dueDate == null) return fallback;
    final diff = dayDiffFromToday(dueDate);
    if (diff < 0) return '已过 ${-diff} 天';
    if (diff == 0) return '今天';
    if (diff == 1) return '明天';
    if (diff == 2) return '后天';
    if (diff <= 14) return '$diff 天后';
    return '${dueDate.month}月${dueDate.day}日';
  }

  static Color accentForDate(DateTime? dueDate) {
    if (dueDate == null) return const Color(0xFF64748B);
    final diff = dayDiffFromToday(dueDate);
    if (diff < 0) return const Color(0xFFDC2626);
    if (diff == 0) return const Color(0xFFE5484D);
    if (diff == 1) return const Color(0xFFF76B15);
    if (diff <= 7) return const Color(0xFFD97706);
    if (diff <= 14) return const Color(0xFF2563EB);
    return const Color(0xFF0D9488);
  }

  /// Groups filtered tasks chronologically along a date timeline.
  static List<TimelineDayGroup> groupIntoTimeline(List<TodoTask> tasks) {
    final datedMap = <String, List<TodoTask>>{};
    final datedKeys = <String, DateTime>{};
    final ongoing = <TodoTask>[];

    for (final t in tasks) {
      if (t.dueDate == null) {
        ongoing.add(t);
      } else {
        final d = dayOnly(t.dueDate!);
        final k =
            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        datedMap.putIfAbsent(k, () => []).add(t);
        datedKeys[k] = d;
      }
    }

    final sortedKeys = datedKeys.keys.toList()
      ..sort((a, b) => datedKeys[a]!.compareTo(datedKeys[b]!));

    final groups = <TimelineDayGroup>[];
    for (final k in sortedKeys) {
      final d = datedKeys[k]!;
      final items = datedMap[k]!
        ..sort((a, b) {
          if (a.isCompleted != b.isCompleted) {
            return a.isCompleted ? 1 : -1;
          }
          final pCmp = a.priority.index.compareTo(b.priority.index);
          if (pCmp != 0) return pCmp;
          return (a.dueDate ?? a.messageTime)
              .compareTo(b.dueDate ?? b.messageTime);
        });

      groups.add(TimelineDayGroup(
        key: k,
        day: d,
        dateTitle: '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}',
        weekdayLabel: weekday(d),
        relativeBadge: countdownText(d, ''),
        accentColor: accentForDate(d),
        tasks: items,
      ));
    }

    if (ongoing.isNotEmpty) {
      ongoing.sort((a, b) => b.messageTime.compareTo(a.messageTime));
      groups.add(TimelineDayGroup(
        key: 'ongoing',
        day: null,
        dateTitle: '持续跟进',
        weekdayLabel: '无固定截止',
        relativeBadge: '日常 / 长期',
        accentColor: const Color(0xFF64748B),
        tasks: ongoing,
      ));
    }

    return groups;
  }
}
