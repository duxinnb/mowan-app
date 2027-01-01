import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Caches the mapping from model ID -> gateway channel name (`provider_name`)
/// returned by `https://token.duxinapi.cn/api/user/models`, so the model
/// selector can display quick channel filter chips without splitting the
/// provider list into dozens of providers.
final class QingzhouModelChannels {
  QingzhouModelChannels._();
  static final QingzhouModelChannels instance = QingzhouModelChannels._();

  static const String _prefsKey = 'qingzhou_model_channels_v1';

  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  Map<String, String> _map = const <String, String>{};
  bool _loadedPrefs = false;
  bool _fetching = false;
  DateTime? _lastFetchedAt;

  Map<String, String> get mapping => _map;

  String? channelOf(String modelId) => _map[modelId];

  static String normalizeChannelName(String raw) {
    var s = raw
        .replaceAll('［', '[')
        .replaceAll('］', ']')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    // Normalize "[ 渠3]Google" -> "[渠3] Google"
    s = s.replaceAll(RegExp(r'\[\s+'), '[');
    s = s.replaceAll(RegExp(r'\s+\]'), ']');
    s = s.replaceAllMapped(RegExp(r'\]([^\s])'), (m) => '] ${m.group(1)}');
    return s;
  }

  /// Updates the in-memory and persisted mapping from raw `/api/user/models`
  /// JSON list items.
  Future<void> updateFromRawList(List<dynamic> rawList) async {
    final next = <String, String>{};
    for (final item in rawList) {
      if (item is! Map) continue;
      final id = (item['name'] ?? item['id'] ?? item['model'] ?? '')
          .toString()
          .trim();
      final rawChannel = (item['provider_name'] ?? '').toString().trim();
      if (id.isEmpty || rawChannel.isEmpty) continue;
      final normalized = normalizeChannelName(rawChannel);
      if (normalized.isNotEmpty) {
        next[id] = normalized;
      }
    }
    if (next.isEmpty) return;
    _map = Map<String, String>.unmodifiable(next);
    _lastFetchedAt = DateTime.now();
    revision.value++;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(next));
    } catch (_) {}
  }

  /// Loads cached channel mapping from SharedPreferences and lazily refreshes
  /// from `https://token.duxinapi.cn/api/user/models` if empty or stale.
  Future<void> ensureLoaded({bool forceRefresh = false}) async {
    if (!_loadedPrefs) {
      _loadedPrefs = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_prefsKey);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final loaded = <String, String>{};
            for (final e in decoded.entries) {
              final k = e.key?.toString().trim() ?? '';
              final v = e.value?.toString().trim() ?? '';
              if (k.isNotEmpty && v.isNotEmpty) loaded[k] = v;
            }
            if (loaded.isNotEmpty) {
              _map = Map<String, String>.unmodifiable(loaded);
              revision.value++;
            }
          }
        }
      } catch (_) {}
    }

    final stale =
        _lastFetchedAt == null ||
        DateTime.now().difference(_lastFetchedAt!) > const Duration(minutes: 10);
    if (!forceRefresh && _map.isNotEmpty && !stale) return;
    if (_fetching) return;
    _fetching = true;
    try {
      final res = await http
          .get(
            Uri.https('token.duxinapi.cn', '/api/user/models'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final list = decoded is List
            ? decoded
            : (decoded is Map
                  ? (decoded['items'] ?? decoded['models'] ?? decoded['data'])
                  : null);
        if (list is List) {
          await updateFromRawList(list);
        }
      }
    } catch (_) {
    } finally {
      _fetching = false;
    }
  }
}
