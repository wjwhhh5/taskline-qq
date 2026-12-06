import 'dart:convert';
import 'dart:io';

import '../models/task_models.dart';

class CloudSyncResult {
  final List<TodoTask> mergedTasks;
  final Set<String> dismissedFingerprints;
  final List<String> blockedGroupKeywords;
  final int newlyPulledFromPc;

  const CloudSyncResult({
    required this.mergedTasks,
    required this.dismissedFingerprints,
    required this.blockedGroupKeywords,
    required this.newlyPulledFromPc,
  });
}

class CloudSyncService {
  static const String _userAgent = 'TaskLineApp/1.0';

  static String _normalizeBase(String url) {
    final trimmed = url.trim().replaceAll(RegExp(r'/+$'), '');
    return trimmed.isEmpty ? AppSettings.defaultCloudSyncUrl : trimmed;
  }

  /// Claims a one-time 6-digit pairing code shown on the PC collector /setup page.
  static Future<String> claimPairingCode({
    required String code,
    String? cloudUrl,
  }) async {
    final cleanCode = code.replaceAll(RegExp(r'\D'), '');
    if (cleanCode.length != 6) {
      throw Exception('请输入电脑端显示的 6 位数字配对码');
    }
    final base = _normalizeBase(cloudUrl ?? AppSettings.defaultCloudSyncUrl);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(Uri.parse('$base/api/pair/claim'));
      req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      req.add(utf8.encode(jsonEncode({'code': cleanCode})));

      final res = await req.close().timeout(const Duration(seconds: 20));
      final body = await res.transform(utf8.decoder).join();
      final decoded = _tryDecodeMap(body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final err = (decoded['error'] as String?) ?? 'HTTP ${res.statusCode}';
        throw Exception(err);
      }
      final token = (decoded['token'] as String?)?.trim() ?? '';
      if (token.length < 6) {
        throw Exception('云端返回的配对密钥无效');
      }
      return token;
    } finally {
      client.close();
    }
  }

  /// Bidirectional last-write-wins sync with PC collector via Cloudflare Workers + KV.
  /// Pulls missed PC tasks (e.g. muted groups / offline hours) and pushes mobile edits back.
  static Future<CloudSyncResult> syncWithCloud({
    required AppSettings settings,
    required List<TodoTask> localTasks,
    required Set<String> dismissedFingerprints,
  }) async {
    if (!settings.isCloudPaired) {
      throw Exception('尚未配对电脑端，请先输入 6 位配对码');
    }

    final base = _normalizeBase(settings.cloudSyncUrl);
    final token = settings.cloudSyncToken.trim();
    final localIds = localTasks.map((t) => t.id).toSet();
    final localFps = localTasks
        .map((t) => t.fingerprint)
        .where((f) => f.isNotEmpty)
        .toSet();

    final payload = {
      'tasks': localTasks.map((t) => t.toJson()).toList(),
      'dismissedFingerprints': dismissedFingerprints.toList(),
      'blockedGroupKeywords': settings.blockedGroupKeywords,
      'lastSyncAt': DateTime.now().toIso8601String(),
    };

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(Uri.parse('$base/api/sync'));
      req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      req.add(utf8.encode(jsonEncode(payload)));

      final res = await req.close().timeout(const Duration(seconds: 25));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final decoded = _tryDecodeMap(body);
        throw Exception(decoded['error'] ?? '云端同步失败 (HTTP ${res.statusCode})');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final mergedDismissed = <String>{
        ...dismissedFingerprints,
        ...(data['dismissedFingerprints'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty),
      };
      final mergedBlocked = <String>{
        ...settings.blockedGroupKeywords,
        ...(data['blockedGroupKeywords'] as List<dynamic>? ?? [])
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty),
      }.toList();

      final rawTasks = (data['tasks'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>();
      final mergedTasks = <TodoTask>[];
      var newlyPulled = 0;

      for (final raw in rawTasks) {
        final task = TodoTask.fromJson(raw);
        if (task.id.isEmpty || task.title.trim().isEmpty) continue;
        if (task.fingerprint.isNotEmpty &&
            mergedDismissed.contains(task.fingerprint)) {
          continue;
        }
        final isNewFromRemote = !localIds.contains(task.id) &&
            (task.fingerprint.isEmpty || !localFps.contains(task.fingerprint));
        if (isNewFromRemote && !task.isCompleted) {
          newlyPulled++;
        }
        mergedTasks.add(task);
      }

      return CloudSyncResult(
        mergedTasks: mergedTasks,
        dismissedFingerprints: mergedDismissed,
        blockedGroupKeywords: mergedBlocked,
        newlyPulledFromPc: newlyPulled,
      );
    } finally {
      client.close();
    }
  }

  static Map<String, dynamic> _tryDecodeMap(String body) {
    try {
      final parsed = jsonDecode(body);
      return parsed is Map<String, dynamic> ? parsed : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }
}
