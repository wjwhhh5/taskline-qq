import 'dart:convert';
import 'dart:io';

import '../models/task_models.dart';
import 'llm_extractor.dart';
import 'rule_extractor.dart';

class SyncResult {
  final List<TodoTask> newlyAdded;
  final int qqGroupCount;
  final int wechatGroupCount;
  final int candidateCount;
  final bool usedAi;
  final String summary;
  final String? warning;

  const SyncResult({
    required this.newlyAdded,
    required this.qqGroupCount,
    required this.wechatGroupCount,
    required this.candidateCount,
    required this.usedAi,
    required this.summary,
    this.warning,
  });
}

class SyncService {
  Future<ChannelHealth> checkHealth(AppSettings settings) async {
    bool qqOnline = false;
    String qqInfo = '未连接';
    bool wxReady = false;
    String wxInfo = '未检测到 wx-cli';

    // 1. Check QQ NapCat OneBot 11
    try {
      final res = await _qqPost(settings, 'get_login_info', {});
      final data = res['data'] as Map<String, dynamic>?;
      if (data != null && data['user_id'] != null) {
        qqOnline = true;
        final nick = data['nickname'] ?? '';
        qqInfo = '在线 · ${nick.toString().isNotEmpty ? nick : data['user_id']}';
      }
    } catch (e) {
      qqOnline = false;
      qqInfo = '离线（检查 NapCat 3000 端口）';
    }

    // 2. Check WeChat wx-cli
    try {
      final wxBin = _resolveWxCliPath(settings.wxCliPath);
      final wxFile = File(wxBin);
      if (await wxFile.exists()) {
        final proc = await Process.run(
          wxBin,
          ['status'],
          environment: _processEnv,
        ).timeout(const Duration(seconds: 6));
        final out = '${proc.stdout}\n${proc.stderr}';
        if (proc.exitCode == 0 && out.contains('key ✅')) {
          wxReady = true;
          wxInfo = '只读就绪（20 DBs）';
        } else if (proc.exitCode == 0) {
          wxReady = true;
          wxInfo = '已连接';
        } else {
          wxInfo = '状态异常';
        }
      }
    } catch (_) {
      wxReady = false;
      wxInfo = '调用失败';
    }

    return ChannelHealth(
      qqOnline: qqOnline,
      qqInfo: qqInfo,
      wechatReady: wxReady,
      wechatInfo: wxInfo,
    );
  }

  Future<SyncResult> syncAll({
    required AppSettings settings,
    required List<TodoTask> existingTasks,
    required Set<String> dismissedFingerprints,
    required void Function(String status) onProgress,
  }) async {
    final candidates = <CandidateMessage>[];
    final warnings = <String>[];
    int qqGroupCount = 0;
    int wechatGroupCount = 0;

    // 1. Collect QQ messages
    onProgress('正在连接 QQ NapCat 并拉取群列表…');
    try {
      final qqRes = await _collectQq(settings, onProgress);
      candidates.addAll(qqRes.messages);
      qqGroupCount = qqRes.groupCount;
    } catch (e) {
      warnings.add('QQ 采集跳过：$e');
    }

    // 2. Collect WeChat messages
    onProgress('正在通过 wx-cli 扫描微信会话与非噪声群…');
    try {
      final wxRes = await _collectWechat(settings, onProgress);
      candidates.addAll(wxRes.messages);
      wechatGroupCount = wxRes.groupCount;
    } catch (e) {
      warnings.add('微信采集跳过：$e');
    }

    // 3. Extract tasks (Hybrid: Optional AI + Local Rules)
    bool usedAi = false;
    List<TodoTask> newlyAdded = [];

    if (settings.enableAi && settings.aiApiKey.trim().isNotEmpty) {
      onProgress('正在调用 ${settings.aiModel} 智能提炼新增待办…');
      try {
        newlyAdded = await LlmExtractor.extractTasks(
          settings: settings,
          candidates: candidates,
          existingTasks: existingTasks,
          dismissedFingerprints: dismissedFingerprints,
        );
        usedAi = true;
      } catch (e) {
        warnings.add('AI 提炼失败，已自动回退本地规则引擎：$e');
        onProgress('AI 接口异常，切换回本地规则引擎…');
        newlyAdded = RuleExtractor.extractTasks(
          candidates,
          existingTasks: existingTasks,
          dismissedFingerprints: dismissedFingerprints,
        );
      }
    } else {
      onProgress('正在使用本地规则引擎解析日期与去重…');
      newlyAdded = RuleExtractor.extractTasks(
        candidates,
        existingTasks: existingTasks,
        dismissedFingerprints: dismissedFingerprints,
      );
    }

    final modeText = usedAi ? 'AI 提炼 (${settings.aiModel})' : '本地规则引擎';
    final summary =
        '已扫描 QQ $qqGroupCount 群 + 微信 $wechatGroupCount 群 · 命中 ${candidates.length} 条候选 · 新增 ${newlyAdded.length} 条待办（$modeText）';

    return SyncResult(
      newlyAdded: newlyAdded,
      qqGroupCount: qqGroupCount,
      wechatGroupCount: wechatGroupCount,
      candidateCount: candidates.length,
      usedAi: usedAi,
      summary: summary,
      warning: warnings.isEmpty ? null : warnings.join('；'),
    );
  }

  Future<_ChannelBatch> _collectQq(
    AppSettings settings,
    void Function(String) onProgress,
  ) async {
    final groupResp = await _qqPost(settings, 'get_group_list', {});
    final rawGroups = (groupResp['data'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();

    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final cutoff = nowSec - settings.scanDays * 86400;
    final longCutoff = nowSec - settings.courseLongScanDays * 86400;

    final activeGroups = rawGroups.where((g) {
      final name = (g['group_name'] ?? '').toString();
      return !_isBlocked(name, settings.blockedGroupKeywords);
    }).toList();

    onProgress('正在并发扫描 ${activeGroups.length} 个 QQ 活跃群聊…');
    final results = <CandidateMessage>[];

    // Fetch group histories in concurrent batches of 10
    const batchSize = 10;
    for (var i = 0; i < activeGroups.length; i += batchSize) {
      final slice = activeGroups.skip(i).take(batchSize).toList();
      final batchOut = await Future.wait(slice.map((g) async {
        final gid = g['group_id'].toString();
        final gname = (g['group_name'] ?? gid).toString();
        final isCourse = RegExp(
                r'(2026|24|课程|实验|教务|劳动|物理|材料|大创|UG|热统|数电|传感器)')
            .hasMatch(gname);
        final out = <CandidateMessage>[];
        try {
          final hist = await _qqPost(settings, 'get_group_msg_history', {
            'group_id': int.tryParse(gid) ?? gid,
            'count': 35,
          });
          final msgs = ((hist['data'] as Map<String, dynamic>?)?['messages']
                  as List<dynamic>? ??
              []);
          for (final raw in msgs.whereType<Map<String, dynamic>>()) {
            final ts = (raw['time'] as num?)?.toInt() ?? 0;
            if (ts < (isCourse ? longCutoff : cutoff)) continue;
            final extracted = _extractQqSegments(raw['message']);
            if (extracted.text.length < 4) continue;
            final senderMap = raw['sender'] as Map<String, dynamic>? ?? {};
            final card = (senderMap['card'] ?? '').toString().trim();
            final nick = (senderMap['nickname'] ?? '').toString().trim();
            final sender =
                card.isNotEmpty ? card : (nick.isNotEmpty ? nick : '${raw['user_id']}');

            if (ts >= cutoff) {
              out.add(CandidateMessage(
                source: TaskSource.qq,
                chatName: gname,
                chatId: gid,
                sender: sender,
                timestamp: DateTime.fromMillisecondsSinceEpoch(ts * 1000),
                text: extracted.text,
                isAtAll: extracted.isAtAll,
              ));
            } else if (isCourse &&
                RegExp(r'(12月|期末|截止|之前|元旦|结课|大作业|答辩)')
                    .hasMatch(extracted.text)) {
              out.add(CandidateMessage(
                source: TaskSource.qq,
                chatName: gname,
                chatId: gid,
                sender: sender,
                timestamp: DateTime.fromMillisecondsSinceEpoch(ts * 1000),
                text: extracted.text,
                isAtAll: extracted.isAtAll,
              ));
            }
          }
        } catch (_) {}
        return out;
      }));

      for (final list in batchOut) {
        results.addAll(list);
      }
    }

    // Also scan recent QQ private contacts
    try {
      final rc = await _qqPost(settings, 'get_recent_contact', {'count': 15});
      final items = (rc['data'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>();
      for (final item in items) {
        if (item['chatType'] != 1) continue;
        final uid = item['peerUin']?.toString() ?? '';
        final name = (item['peerName'] ?? uid).toString();
        if (uid.isEmpty) continue;
        try {
          final ph = await _qqPost(settings, 'get_friend_msg_history', {
            'user_id': int.tryParse(uid) ?? uid,
            'count': 12,
          });
          final pmsgs = ((ph['data'] as Map<String, dynamic>?)?['messages']
                  as List<dynamic>? ??
              []);
          for (final raw in pmsgs.whereType<Map<String, dynamic>>()) {
            final ts = (raw['time'] as num?)?.toInt() ?? 0;
            if (ts < cutoff) continue;
            final extracted = _extractQqSegments(raw['message']);
            if (extracted.text.length < 4) continue;
            final senderMap = raw['sender'] as Map<String, dynamic>? ?? {};
            final sender = (senderMap['nickname'] ?? name).toString();
            results.add(CandidateMessage(
              source: TaskSource.qq,
              chatName: name,
              chatId: uid,
              sender: sender,
              timestamp: DateTime.fromMillisecondsSinceEpoch(ts * 1000),
              text: extracted.text,
            ));
          }
        } catch (_) {}
      }
    } catch (_) {}

    return _ChannelBatch(messages: results, groupCount: activeGroups.length);
  }

  Future<_ChannelBatch> _collectWechat(
    AppSettings settings,
    void Function(String) onProgress,
  ) async {
    final results = <CandidateMessage>[];
    final cutoffMs = DateTime.now()
        .subtract(Duration(days: settings.scanDays))
        .millisecondsSinceEpoch;

    // 1. Fetch recent 150 sessions to discover active non-noise groups & express accounts
    final wxBin = _resolveWxCliPath(settings.wxCliPath);
    final sessProc = await Process.run(
      wxBin,
      ['sessions', '--no-server', '--limit', '150', '--format', 'json'],
      environment: _processEnv,
    ).timeout(const Duration(seconds: 15));

    if (sessProc.exitCode != 0) {
      throw Exception('wx-cli sessions 失败：${sessProc.stderr}');
    }

    final sessRaw = jsonDecode(sessProc.stdout.toString());
    final sessItems = (sessRaw is List
            ? sessRaw
            : (sessRaw['items'] ?? sessRaw['sessions'] ?? []))
        as List<dynamic>;

    final activeGroups = <Map<String, String>>[];
    for (final s in sessItems.whereType<Map<String, dynamic>>()) {
      final uname = (s['username'] ?? '').toString();
      final dname = (s['display_name'] ?? uname).toString();
      final tsSec = (s['last_timestamp'] ?? s['sort_timestamp'] ?? 0) as num;
      final tsMs = tsSec.toInt() * 1000;
      if (tsMs < cutoffMs) continue;

      // Express delivery / package official account summary
      if (dname.contains('驿收发') ||
          dname.contains('快递') ||
          dname.contains('菜鸟') ||
          dname.contains('丰巢')) {
        final summary = (s['summary'] ?? s['last_message'] ?? '').toString();
        if (summary.isNotEmpty) {
          results.add(CandidateMessage(
            source: TaskSource.wechat,
            chatName: dname.replaceAll(RegExp(r'（[^）]+）'), '').trim(),
            chatId: uname,
            sender: dname.replaceAll(RegExp(r'（[^）]+）'), '').trim(),
            timestamp: DateTime.fromMillisecondsSinceEpoch(tsMs),
            text: summary,
          ));
        }
        continue;
      }

      if (uname.contains('@chatroom')) {
        if (_isBlocked(dname, settings.blockedGroupKeywords)) continue;
        activeGroups.add({
          'username': uname,
          'name': dname.replaceAll(RegExp(r'（[^）]+）'), '').trim(),
        });
      }
    }

    // 2. Query each active non-noise WeChat group individually (avoids spam-group truncation!)
    onProgress('正在逐群扫描 ${activeGroups.length} 个微信非噪声群聊…');
    for (final g in activeGroups) {
      try {
        final q = await Process.run(
          wxBin,
          [
            'query',
            g['username']!,
            '--no-server',
            '--since',
            '${settings.scanDays}d',
            '--limit',
            '20',
            '--format',
            'json',
          ],
          environment: _processEnv,
        ).timeout(const Duration(seconds: 10));

        if (q.exitCode != 0) continue;
        final decoded = jsonDecode(q.stdout.toString()) as Map<String, dynamic>;
        final items = (decoded['items'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>();
        for (final m in items) {
          final text = _extractWechatContent(m);
          if (text.length < 4) continue;
          final tsSec = (m['create_time'] as num?)?.toInt() ?? 0;
          final sender = (m['sender_display_name'] ?? m['sender'] ?? '')
              .toString()
              .replaceAll(RegExp(r'（[^）]+）'), '')
              .trim();
          results.add(CandidateMessage(
            source: TaskSource.wechat,
            chatName: g['name']!,
            chatId: g['username']!,
            sender: sender.isEmpty ? g['name']! : sender,
            timestamp: DateTime.fromMillisecondsSinceEpoch(tsSec * 1000),
            text: text,
            isAtAll: text.contains('@所有人') || text.contains('@全体成员'),
          ));
        }
      } catch (_) {}
    }

    // 3. Scan WeChat private timeline
    onProgress('正在扫描微信近 ${settings.scanDays} 天私聊消息…');
    try {
      final p = await Process.run(
        wxBin,
        [
          'timeline',
          '--no-server',
          '--since',
          '${settings.scanDays}d',
          '--chat-type',
          'private',
          '--limit',
          '300',
          '--format',
          'json',
        ],
        environment: _processEnv,
      ).timeout(const Duration(seconds: 15));

      if (p.exitCode == 0) {
        final decoded = jsonDecode(p.stdout.toString()) as Map<String, dynamic>;
        final items = (decoded['items'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>();
        for (final m in items) {
          final rawTalker = (m['talker'] ?? '').toString();
          if (rawTalker.startsWith('gh_') || rawTalker.contains('@openim')) {
            continue;
          }
          final talkerName = (m['talker_display_name'] ?? rawTalker)
              .toString()
              .replaceAll(RegExp(r'（[^）]+）'), '')
              .trim();
          if (_isBlocked(talkerName, settings.blockedGroupKeywords)) continue;
          final snippet = (m['snippet'] ?? '').toString().trim();
          if (snippet.length < 4) continue;
          final tsSec = (m['create_time'] as num?)?.toInt() ?? 0;
          final sender = (m['sender_display_name'] ?? m['sender'] ?? '')
              .toString()
              .replaceAll(RegExp(r'（[^）]+）'), '')
              .trim();
          results.add(CandidateMessage(
            source: TaskSource.wechat,
            chatName: talkerName,
            chatId: rawTalker,
            sender: sender,
            timestamp: DateTime.fromMillisecondsSinceEpoch(tsSec * 1000),
            text: snippet,
          ));
        }
      }
    } catch (_) {}

    return _ChannelBatch(messages: results, groupCount: activeGroups.length);
  }

  Future<Map<String, dynamic>> _qqPost(
    AppSettings settings,
    String endpoint,
    Map<String, dynamic> payload,
  ) async {
    var base = settings.qqApiUrl.trim();
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.postUrl(Uri.parse('$base/$endpoint'));
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      if (settings.qqApiToken.trim().isNotEmpty) {
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${settings.qqApiToken.trim()}',
        );
      }
      req.add(utf8.encode(jsonEncode(payload)));
      final res = await req.close().timeout(const Duration(seconds: 10));
      final body = await res.transform(utf8.decoder).join();
      return jsonDecode(body) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  _ExtractedQqText _extractQqSegments(dynamic message) {
    final buf = StringBuffer();
    bool isAtAll = false;
    if (message is List) {
      for (final seg in message.whereType<Map<String, dynamic>>()) {
        final t = seg['type'];
        final d = seg['data'] as Map<String, dynamic>? ?? {};
        if (t == 'text') {
          buf.write(d['text'] ?? '');
        } else if (t == 'at') {
          final qq = d['qq']?.toString() ?? '';
          if (qq == 'all') {
            isAtAll = true;
            buf.write('@全体成员 ');
          }
        } else if (t == 'file') {
          buf.write('[文件:${d['file'] ?? d['name'] ?? ''}]');
        } else if (t == 'json') {
          final raw = (d['data'] ?? '').toString();
          if (raw.contains('腾讯文档') ||
              raw.contains('接龙') ||
              raw.contains('作业') ||
              raw.contains('群公告')) {
            buf.write('[卡片/文档]');
          }
        }
      }
    } else if (message is String) {
      buf.write(message);
    }
    return _ExtractedQqText(buf.toString().trim(), isAtAll);
  }

  String _extractWechatContent(Map<String, dynamic> m) {
    final snippet = m['snippet'];
    if (snippet is String && snippet.trim().isNotEmpty) {
      return snippet.trim();
    }
    final content = m['content'];
    if (content is String) return content.trim();
    if (content is Map<String, dynamic>) {
      if (content['Text'] is String) return (content['Text'] as String).trim();
      if (content['Text'] is Map && content['Text']['text'] is String) {
        return (content['Text']['text'] as String).trim();
      }
      if (content['File'] is Map && content['File']['title'] is String) {
        return '[文件] ${content['File']['title']}';
      }
      if (content['Link'] is Map && content['Link']['title'] is String) {
        return '[链接] ${content['Link']['title']}';
      }
    }
    return '';
  }

  bool _isBlocked(String name, List<String> blockedKeywords) {
    for (final k in blockedKeywords) {
      if (k.trim().isNotEmpty && name.contains(k.trim())) {
        return true;
      }
    }
    return false;
  }

  String _resolveWxCliPath(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.startsWith('~/')) {
      final home = Platform.environment['HOME'] ?? '';
      if (home.isNotEmpty) return '$home${trimmed.substring(1)}';
    }
    return trimmed;
  }

  Map<String, String> get _processEnv {
    final home = Platform.environment['HOME'] ?? '';
    return {
      ...Platform.environment,
      'PATH':
          '${home.isNotEmpty ? '$home/.local/bin:' : ''}/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin',
    };
  }
}

class _ChannelBatch {
  final List<CandidateMessage> messages;
  final int groupCount;
  const _ChannelBatch({required this.messages, required this.groupCount});
}

class _ExtractedQqText {
  final String text;
  final bool isAtAll;
  const _ExtractedQqText(this.text, this.isAtAll);
}
