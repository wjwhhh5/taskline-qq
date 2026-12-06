import '../models/task_models.dart';

class CandidateMessage {
  final TaskSource source;
  final String chatName;
  final String chatId;
  final String sender;
  final DateTime timestamp;
  final String text;
  final bool isAtAll;

  const CandidateMessage({
    required this.source,
    required this.chatName,
    required this.chatId,
    required this.sender,
    required this.timestamp,
    required this.text,
    this.isAtAll = false,
  });

  String get fingerprint {
    final day =
        '${timestamp.year}${timestamp.month.toString().padLeft(2, '0')}${timestamp.day.toString().padLeft(2, '0')}';
    final normalized = text
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll('@全体成员', '')
        .replaceAll('@所有人', '');
    final head =
        normalized.length > 28 ? normalized.substring(0, 28) : normalized;
    return '${source.name}:$chatId:$day:$head';
  }
}

class ParsedDeadline {
  final DateTime? date;
  final String label;

  const ParsedDeadline(this.date, this.label);
}

class RuleExtractor {
  static const List<String> actionKeywords = [
    '作业',
    '截止',
    '提交',
    'ddl',
    'DDL',
    '考试',
    '实验',
    '预习报告',
    '实验报告',
    '报名',
    '填写',
    '收集',
    '表格',
    '答辩',
    '汇报',
    '上传',
    '缴费',
    '医保',
    '准考证',
    '四六级',
    '取件',
    '快递',
    '面试',
    '简历',
    '网申',
    '缓考',
    '预审核',
    '毕设',
    '结题',
    '中期',
    '大创',
    '打卡',
    '值班',
  ];

  static const List<String> strongNoisePatterns = [
    '晚点名',
    '晚签到',
    '今天踢不踢',
    '拼喜茶',
    '跑腿订单',
    '买一送一',
    '交换人生',
    '避雷',
    '真买真送',
    '上厕所',
    '大 A 赌',
    '天才交易员',
    '去中心化社交软件',
    '跨国马拉松',
    '登录操作通知',
    '不是中国大陆的账号',
    '代画',
    '找工图',
  ];

  static bool isCandidateActionable(CandidateMessage msg) {
    final t = msg.text.trim();
    if (t.length < 4) return false;
    for (final noise in strongNoisePatterns) {
      if (t.contains(noise)) return false;
    }
    // Express delivery service notifications are always actionable.
    if (msg.chatName.contains('驿收发') ||
        msg.chatName.contains('快递') ||
        msg.chatName.contains('菜鸟') ||
        msg.chatName.contains('丰巢')) {
      return t.contains('取件') || t.contains('到达') || t.contains('驿站');
    }
    final hasAction = actionKeywords.any((k) => t.contains(k));
    if (!hasAction) return false;

    // Require either @all, teacher/monitor-like phrasing, or explicit deadline/action verb.
    final hasDeadlineSignal = RegExp(
      r'(今天|明天|后天|本周|下周|周[一二三四五六日天]|截止|之前|前交|元旦|\d{1,2}月\d{1,2}[日号]?|\d{1,2}\.\d{1,2}|通知|记得|务必|抓紧|尽快|不要忘|取件)',
    ).hasMatch(t);

    return msg.isAtAll || hasDeadlineSignal;
  }

  static ParsedDeadline parseDeadline(String text, DateTime refTime) {
    final baseDay = DateTime(refTime.year, refTime.month, refTime.day);

    // 1. Explicit YYYY年M月D日 or M月D日 / M月D号
    final cnDate = RegExp(r'(?:(\d{4})年)?(\d{1,2})月(\d{1,2})[日号]?')
        .firstMatch(text);
    if (cnDate != null) {
      final year = cnDate.group(1) != null
          ? int.parse(cnDate.group(1)!)
          : refTime.year;
      final month = int.parse(cnDate.group(2)!);
      final day = int.parse(cnDate.group(3)!);
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        final dt = DateTime(year, month, day, 18, 0);
        return ParsedDeadline(dt, '$month月$day日');
      }
    }

    // 2. 元旦前
    if (text.contains('元旦')) {
      final dt = DateTime(refTime.year, 12, 31, 18, 0);
      return ParsedDeadline(dt, '元旦假期前');
    }

    // 3. 今天 / 今晚
    if (text.contains('今天') || text.contains('今晚')) {
      final dt = DateTime(baseDay.year, baseDay.month, baseDay.day, 21, 0);
      return ParsedDeadline(dt, '${dt.month}月${dt.day}日');
    }

    // 4. 明天 / 明晚
    if (text.contains('明天') || text.contains('明晚')) {
      final dt = baseDay.add(const Duration(days: 1, hours: 18));
      return ParsedDeadline(dt, '${dt.month}月${dt.day}日');
    }

    // 5. 后天
    if (text.contains('后天')) {
      final dt = baseDay.add(const Duration(days: 2, hours: 18));
      return ParsedDeadline(dt, '${dt.month}月${dt.day}日');
    }

    // 6. 本周X / 这周X / 下周X
    final weekMatch =
        RegExp(r'(本周|这周|下周)([一二三四五六日天])').firstMatch(text);
    if (weekMatch != null) {
      final isNext = weekMatch.group(1) == '下周';
      final targetWd = _chineseWeekday(weekMatch.group(2)!);
      if (targetWd != null) {
        var diff = targetWd - baseDay.weekday;
        if (isNext) {
          diff += 7;
        } else if (diff < 0) {
          diff += 7;
        }
        final dt = baseDay.add(Duration(days: diff, hours: 18));
        return ParsedDeadline(dt, '${dt.month}月${dt.day}日');
      }
    }

    // 7. Standalone 周X (within upcoming 7 days from refTime)
    final singleWeek = RegExp(r'周([一二三四五六日天])').firstMatch(text);
    if (singleWeek != null) {
      final targetWd = _chineseWeekday(singleWeek.group(1)!);
      if (targetWd != null) {
        var diff = targetWd - baseDay.weekday;
        if (diff <= 0) diff += 7;
        final dt = baseDay.add(Duration(days: diff, hours: 18));
        return ParsedDeadline(dt, '${dt.month}月${dt.day}日');
      }
    }

    // 8. Express delivery defaults to message day
    if (text.contains('取件')) {
      final dt = DateTime(baseDay.year, baseDay.month, baseDay.day, 21, 0);
      return ParsedDeadline(dt, '${dt.month}月${dt.day}日取件');
    }

    return const ParsedDeadline(null, '待确认时间');
  }

  static int? _chineseWeekday(String ch) {
    const map = {
      '一': DateTime.monday,
      '二': DateTime.tuesday,
      '三': DateTime.wednesday,
      '四': DateTime.thursday,
      '五': DateTime.friday,
      '六': DateTime.saturday,
      '日': DateTime.sunday,
      '天': DateTime.sunday,
    };
    return map[ch];
  }

  static TaskCategory classifyCategory(String chatName, String text) {
    final all = '$chatName $text';
    if (all.contains('取件') || all.contains('快递') || all.contains('驿收发')) {
      return TaskCategory.life;
    }
    if (all.contains('实习') || all.contains('简历') || all.contains('面试') || all.contains('网申')) {
      return TaskCategory.internship;
    }
    if (all.contains('实验') || all.contains('预习报告')) {
      return TaskCategory.lab;
    }
    if (all.contains('作业') || all.contains('大作业') || all.contains('视频修改')) {
      return TaskCategory.homework;
    }
    if (all.contains('四六级') ||
        all.contains('考试') ||
        all.contains('准考证') ||
        all.contains('预审核') ||
        all.contains('缓考')) {
      return TaskCategory.exam;
    }
    if (all.contains('医保') || all.contains('缴费') || all.contains('通知')) {
      return TaskCategory.notice;
    }
    if (all.contains('志愿') || all.contains('活动') || all.contains('归昼') || all.contains('沙龙')) {
      return TaskCategory.event;
    }
    return TaskCategory.other;
  }

  static TaskPriority classifyPriority(DateTime? dueDate, String text) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (dueDate != null) {
      final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
      final diff = dueDay.difference(today).inDays;
      if (diff <= 1 && diff >= -2) return TaskPriority.urgent;
      if (diff <= 7) return TaskPriority.normal;
    }
    if (text.contains('务必') || text.contains('紧急') || text.contains('截止')) {
      return TaskPriority.normal;
    }
    return TaskPriority.low;
  }

  static String buildTitle(CandidateMessage msg) {
    var clean = msg.text
        .replaceAll('@全体成员', '')
        .replaceAll('@所有人', '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (msg.chatName.contains('驿收发') || msg.chatName.contains('快递')) {
      return '${msg.chatName} · 取件通知';
    }
    // Extract first concise sentence
    final firstSentence = clean.split(RegExp(r'[。！!\n]')).first.trim();
    final titleCore = firstSentence.isNotEmpty ? firstSentence : clean;
    final shortened =
        titleCore.length > 34 ? '${titleCore.substring(0, 34)}…' : titleCore;
    return shortened;
  }

  static List<TodoTask> extractTasks(
    List<CandidateMessage> candidates, {
    required List<TodoTask> existingTasks,
    required Set<String> dismissedFingerprints,
  }) {
    final now = DateTime.now();
    final cutoffPast = DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: 2));

    final existingFingerprints = existingTasks.map((t) => t.fingerprint).toSet();
    final newTasks = <TodoTask>[];

    for (final msg in candidates) {
      if (!isCandidateActionable(msg)) continue;
      final fp = msg.fingerprint;
      if (existingFingerprints.contains(fp) || dismissedFingerprints.contains(fp)) {
        continue;
      }

      // Skip already-covered tasks by checking if an existing task already holds
      // matching chatId and close timestamp or text overlap.
      if (_isCoveredByExisting(msg, existingTasks)) {
        continue;
      }

      final deadline = parseDeadline(msg.text, msg.timestamp);
      // Skip clearly outdated events (due > 2 days ago)
      if (deadline.date != null && deadline.date!.isBefore(cutoffPast)) {
        continue;
      }

      final category = classifyCategory(msg.chatName, msg.text);
      final priority = classifyPriority(deadline.date, msg.text);
      final title = buildTitle(msg);

      final cleanSummary = msg.text
          .replaceAll('@全体成员', '')
          .replaceAll('@所有人', '')
          .trim();

      newTasks.add(
        TodoTask(
          id: 'rule_${msg.timestamp.millisecondsSinceEpoch}_${fp.hashCode.abs()}',
          title: title,
          summary: cleanSummary.length > 180
              ? '${cleanSummary.substring(0, 180)}…'
              : cleanSummary,
          source: msg.source,
          chatName: msg.chatName,
          chatId: msg.chatId,
          sender: msg.sender,
          dueDate: deadline.date,
          dueLabel: deadline.label,
          messageTime: msg.timestamp,
          category: category,
          priority: priority,
          extractedByAi: false,
          fingerprint: fp,
          evidences: [
            RawMessageEvidence(
              source: msg.source,
              chatName: msg.chatName,
              chatId: msg.chatId,
              sender: msg.sender,
              timestamp: msg.timestamp,
              content: msg.text,
            ),
          ],
        ),
      );
      existingFingerprints.add(fp);
    }

    return newTasks;
  }

  static bool _isCoveredByExisting(
      CandidateMessage msg, List<TodoTask> existingTasks) {
    final normMsg = msg.text.replaceAll(RegExp(r'\s+'), '');
    for (final t in existingTasks) {
      for (final ev in t.evidences) {
        final sameChat = ev.chatId == msg.chatId ||
            t.chatId == msg.chatId ||
            (ev.chatName.isNotEmpty && ev.chatName == msg.chatName);
        if (!sameChat) continue;
        final diffMinutes =
            ev.timestamp.difference(msg.timestamp).inMinutes.abs();
        if (diffMinutes <= 15) {
          return true;
        }
        final normEv = ev.content.replaceAll(RegExp(r'\s+'), '');
        if (normMsg.length >= 12 &&
            normEv.length >= 12 &&
            (normMsg.contains(normEv.substring(0, 12)) ||
                normEv.contains(normMsg.substring(0, 12)))) {
          return true;
        }
      }
      // Match same chat + high keyword overlap with existing curated task
      if (t.chatId == msg.chatId || t.chatName.contains(msg.chatName)) {
        final keyTokens = [
          '热统',
          '数电作业',
          'UG',
          '三维造型',
          '近代物理实验',
          '志愿值班',
          '选做',
          '医保',
          '四六级',
          '毕业预审核',
          '学位预审核',
          '科普视频',
          '传感器实验报告',
          '驿收发',
          '简历',
          '网申',
          '归昼',
        ];
        for (final token in keyTokens) {
          if (msg.text.contains(token) &&
              (t.title.contains(token) || t.summary.contains(token))) {
            // Only treat as duplicate if message was sent before or around the task's messageTime
            if (!msg.timestamp
                .isAfter(t.messageTime.add(const Duration(hours: 2)))) {
              return true;
            }
          }
        }
      }
    }
    return false;
  }
}
