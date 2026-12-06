import 'dart:convert';
import 'dart:io';

import '../models/task_models.dart';
import 'android_qq_bridge.dart';
import 'rule_extractor.dart';

class LlmExtractor {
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

  /// Generates a compact 14-day calendar lookup table so the LLM never
  /// miscalculates relative Chinese dates like "下周三", "本周五", "明天".
  static String _buildCalendarHint(DateTime now) {
    final base = DateTime(now.year, now.month, now.day);
    final entries = <String>[];
    for (var i = 0; i < 14; i++) {
      final d = base.add(Duration(days: i));
      final tag = i == 0 ? '(今天)' : (i == 1 ? '(明天)' : '');
      entries.add(
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${_weekdays[d.weekday]}$tag',
      );
    }
    return entries.join('，');
  }

  /// Quick connectivity check for DeepSeek / OpenAI-compatible Chat Completions API.
  static Future<String> testConnection(AppSettings settings) async {
    if (settings.aiApiKey.trim().isEmpty) {
      throw Exception('请先填写 DeepSeek API Key');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = _chatCompletionsUri(settings.aiBaseUrl);
      final req = await client.postUrl(uri);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${settings.aiApiKey.trim()}',
      );
      req.add(utf8.encode(jsonEncode({
        'model': settings.aiModel.trim(),
        'messages': [
          {'role': 'user', 'content': '请仅回复 OK'},
        ],
        'max_tokens': 16,
      })));

      final res = await req.close().timeout(const Duration(seconds: 20));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}: ${_clip(body, 180)}');
      }
      final parsed = jsonDecode(body) as Map<String, dynamic>;
      final choices = parsed['choices'] as List<dynamic>? ?? [];
      final reply = choices.isNotEmpty
          ? ((choices.first as Map<String, dynamic>)['message']?['content'] ??
              '')
          : '';
      return '连接成功 (${settings.aiModel})：${reply.toString().trim()}';
    } finally {
      client.close();
    }
  }

  /// Extracts structured timeline tasks from Android QQ notifications or pasted QQ text
  /// using DeepSeek (or any OpenAI-compatible API).
  static Future<List<TodoTask>> extractFromQqNotifications({
    required AppSettings settings,
    required List<CapturedQqNotification> notifications,
    required List<TodoTask> existingTasks,
    required Set<String> dismissedFingerprints,
  }) async {
    if (notifications.isEmpty) return [];
    final candidates = notifications
        .map((n) => CandidateMessage(
              source: TaskSource.qq,
              chatName: n.chatName,
              chatId: n.chatName,
              sender: n.sender.isNotEmpty ? n.sender : n.chatName,
              timestamp: n.timestamp,
              text: n.content,
              isAtAll: n.isAtAll,
            ))
        .toList();

    return _callLlmOnCandidates(
      settings: settings,
      candidates: candidates,
      existingTasks: existingTasks,
      dismissedFingerprints: dismissedFingerprints,
      includeAttachmentHint: true,
    );
  }

  /// Sends pre-filtered candidate messages (desktop sync) to the configured LLM.
  static Future<List<TodoTask>> extractTasks({
    required AppSettings settings,
    required List<CandidateMessage> candidates,
    required List<TodoTask> existingTasks,
    required Set<String> dismissedFingerprints,
  }) async {
    final filtered = candidates
        .where((c) =>
            RuleExtractor.isCandidateActionable(c) &&
            !dismissedFingerprints.contains(c.fingerprint))
        .take(50)
        .toList();

    if (filtered.isEmpty) return [];
    return _callLlmOnCandidates(
      settings: settings,
      candidates: filtered,
      existingTasks: existingTasks,
      dismissedFingerprints: dismissedFingerprints,
      includeAttachmentHint: false,
    );
  }

  static Future<List<TodoTask>> _callLlmOnCandidates({
    required AppSettings settings,
    required List<CandidateMessage> candidates,
    required List<TodoTask> existingTasks,
    required Set<String> dismissedFingerprints,
    required bool includeAttachmentHint,
  }) async {
    if (settings.aiApiKey.trim().isEmpty) {
      throw Exception('尚未填写 DeepSeek API Key');
    }

    final now = DateTime.now();
    final calendarHint = _buildCalendarHint(now);

    final existingTitles = existingTasks
        .where((t) => !t.isCompleted)
        .take(30)
        .map((t) => '- ${t.title}（来源：${t.chatName}，截止：${t.dueLabel}）')
        .join('\n');

    final msgPayload = <Map<String, dynamic>>[];
    for (var i = 0; i < candidates.length; i++) {
      final m = candidates[i];
      msgPayload.add({
        'idx': i,
        'chat': m.chatName,
        'sender': m.sender,
        'time': m.timestamp.toIso8601String().substring(0, 16),
        'isAtAll': m.isAtAll,
        'text': _clip(m.text, 400),
      });
    }

    final attachmentRule = includeAttachmentHint
        ? '\n4. 如果某条 QQ 群通知包含 `@全体成员` 且内容仅为 `[图片]` 或 `[文件]`（通知栏看不到原图/附件），请生成一条提醒卡片（例如「查看【群名】发布的图片/文件通知」），优先级设为 normal，提醒用户去 QQ 核对。'
        : '';

    final systemPrompt = '''你是面向大学生的 QQ 待办时间线提炼助手。
未来14天日期对照表（请严格按此换算“明天/本周五/下周三”等相对时间）：
$calendarHint

请从提供的 QQ 通知消息中，提炼出**需要用户关注或行动的新待办/作业/实验/考试/报名/截止日程**。

规则：
1. 严格忽略闲聊、广告、拼单、无意义表情，以及「已有待办列表」中已经涵盖的同一件事。
2. 同一件事的多条提醒请合并为 1 条任务；如果新消息是改期或补充要求，请提取为更新任务。
3. 如果全都是无关闲聊，请返回 {"tasks": []}。$attachmentRule
5. 必须严格输出合法 JSON 对象，格式如下（不要输出多余解释）：
{
  "tasks": [
    {
      "title": "简明任务标题（不超过28字，包含课程或事项名）",
      "summary": "具体要求、地点、提交方式等（不超过120字）",
      "dueDate": "YYYY-MM-DDTHH:MM 或 null",
      "dueLabel": "简短截止标签，如 明天 18:00 / 12月12日 / 持续跟进",
      "category": "homework|lab|exam|internship|life|event|notice|other",
      "priority": "urgent|normal|low",
      "sourceIndices": [0]
    }
  ]
}''';

    final userPrompt = '''已有待办列表（请勿重复提取相同事项）：
${existingTitles.isEmpty ? '（无）' : existingTitles}

待分析的 QQ 消息：
${jsonEncode(msgPayload)}''';

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final uri = _chatCompletionsUri(settings.aiBaseUrl);
      final req = await client.postUrl(uri);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${settings.aiApiKey.trim()}',
      );
      req.add(utf8.encode(jsonEncode({
        'model': settings.aiModel.trim(),
        'temperature': 0.15,
        'response_format': {'type': 'json_object'},
        'messages': [
          {'role': 'system', 'content': systemPrompt},
          {'role': 'user', 'content': userPrompt},
        ],
      })));

      final res = await req.close().timeout(const Duration(seconds: 45));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('AI 接口返回 ${res.statusCode}: ${_clip(body, 160)}');
      }

      final parsed = jsonDecode(body) as Map<String, dynamic>;
      final content = ((parsed['choices'] as List<dynamic>).first
              as Map<String, dynamic>)['message']['content']
          .toString();

      final jsonStr = _extractJsonObject(content);
      final obj = jsonDecode(jsonStr) as Map<String, dynamic>;
      final rawList = (obj['tasks'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>();

      final result = <TodoTask>[];
      for (final item in rawList) {
        final indices = (item['sourceIndices'] as List<dynamic>? ?? [])
            .map((e) => int.tryParse(e.toString()) ?? -1)
            .where((i) => i >= 0 && i < candidates.length)
            .toList();
        final primary =
            indices.isNotEmpty ? candidates[indices.first] : candidates.first;
        final evidences = (indices.isNotEmpty ? indices : [0])
            .map((i) => candidates[i])
            .map((m) => RawMessageEvidence(
                  source: m.source,
                  chatName: m.chatName,
                  chatId: m.chatId,
                  sender: m.sender,
                  timestamp: m.timestamp,
                  content: m.text,
                ))
            .toList();

        final title = (item['title'] as String? ?? '').trim();
        if (title.isEmpty) continue;
        final dueRaw = item['dueDate'] as String?;
        final dueDate = (dueRaw != null && dueRaw != 'null')
            ? DateTime.tryParse(dueRaw)
            : null;

        final fp = 'ai:${primary.fingerprint}:${title.hashCode.abs()}';
        if (dismissedFingerprints.contains(fp)) continue;

        result.add(
          TodoTask(
            id: 'ai_${DateTime.now().millisecondsSinceEpoch}_${result.length}',
            title: title,
            summary: (item['summary'] as String? ?? '').trim(),
            source: primary.source,
            chatName: primary.chatName,
            chatId: primary.chatId,
            sender: primary.sender,
            dueDate: dueDate,
            dueLabel: (item['dueLabel'] as String? ?? '待确认时间').trim(),
            messageTime: primary.timestamp,
            category: TaskCategoryX.fromName(item['category'] as String?),
            priority: TaskPriorityX.fromName(item['priority'] as String?),
            extractedByAi: true,
            fingerprint: fp,
            evidences: evidences,
          ),
        );
      }
      return result;
    } finally {
      client.close();
    }
  }

  static Uri _chatCompletionsUri(String baseUrl) {
    var trimmed = baseUrl.trim();
    if (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.endsWith('/chat/completions')) {
      return Uri.parse(trimmed);
    }
    return Uri.parse('$trimmed/chat/completions');
  }

  static String _extractJsonObject(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start != -1 && end > start) {
      return raw.substring(start, end + 1);
    }
    return raw;
  }

  static String _clip(String text, int maxLen) =>
      text.length <= maxLen ? text : '${text.substring(0, maxLen)}…';
}
