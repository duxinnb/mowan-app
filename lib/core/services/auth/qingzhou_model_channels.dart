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

  static const String _prefsKey = 'qingzhou_model_channels_v2';

  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  Map<String, String> _map = const <String, String>{};
  List<String> _channelOrder = const <String>[];
  Map<String, int> _channelOrderIndex = const <String, int>{};
  bool _loadedPrefs = false;
  bool _fetching = false;
  DateTime? _lastFetchedAt;

  Map<String, String> get mapping => _map;
  List<String> get channelOrder => _channelOrder;

  String? channelOf(String modelId) => _map[modelId];

  int orderIndexOf(String channel) => _channelOrderIndex[channel] ?? 999999;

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

  void _applyState(Map<String, String> nextMap, List<String> nextOrder) {
    _map = Map<String, String>.unmodifiable(nextMap);
    _channelOrder = List<String>.unmodifiable(nextOrder);
    _channelOrderIndex = Map<String, int>.unmodifiable({
      for (var i = 0; i < nextOrder.length; i++) nextOrder[i]: i,
    });
    revision.value++;
  }

  /// Updates the in-memory and persisted mapping from raw `/api/pub/models` or
  /// `/api/user/models` JSON list items. Pass [preserveOrder] = true when the
  /// source list is already in website channel sort order (`/api/pub/models`).
  Future<void> updateFromRawList(
    List<dynamic> rawList, {
    bool preserveOrder = false,
  }) async {
    final nextMap = <String, String>{..._map};
    final nextOrder = <String>[];
    final seenOrder = <String>{};
    for (final item in rawList) {
      if (item is! Map) continue;
      final id = (item['name'] ?? item['id'] ?? item['model'] ?? '')
          .toString()
          .trim();
      final rawChannel = (item['provider_name'] ?? '').toString().trim();
      if (id.isEmpty || rawChannel.isEmpty) continue;
      final normalized = normalizeChannelName(rawChannel);
      if (normalized.isNotEmpty) {
        nextMap[id] = normalized;
        if (preserveOrder && seenOrder.add(normalized)) {
          nextOrder.add(normalized);
        }
      }
    }
    if (nextMap.isEmpty) return;
    final finalOrder = preserveOrder && nextOrder.isNotEmpty
        ? nextOrder
        : (_channelOrder.isNotEmpty
              ? _channelOrder
              : nextMap.values.toSet().toList());
    _applyState(nextMap, finalOrder);
    if (preserveOrder) {
      _lastFetchedAt = DateTime.now();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({'map': nextMap, 'order': finalOrder}),
      );
    } catch (_) {}
  }

  /// Loads cached channel mapping & website sort order from SharedPreferences
  /// and lazily refreshes from `https://token.duxinapi.cn/api/pub/models`
  /// (which returns channels in the exact website sort order).
  Future<void> ensureLoaded({bool forceRefresh = false}) async {
    if (!_loadedPrefs) {
      _loadedPrefs = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_prefsKey);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final rawMap = decoded['map'];
            final rawOrder = decoded['order'];
            final loadedMap = <String, String>{};
            if (rawMap is Map) {
              for (final e in rawMap.entries) {
                final k = e.key?.toString().trim() ?? '';
                final v = e.value?.toString().trim() ?? '';
                if (k.isNotEmpty && v.isNotEmpty) loadedMap[k] = v;
              }
            }
            final loadedOrder = <String>[];
            if (rawOrder is List) {
              for (final x in rawOrder) {
                final s = x?.toString().trim() ?? '';
                if (s.isNotEmpty) loadedOrder.add(s);
              }
            }
            if (loadedMap.isNotEmpty) {
              _applyState(loadedMap, loadedOrder);
            }
          }
        }
      } catch (_) {}
    }

    final stale =
        _lastFetchedAt == null ||
        DateTime.now().difference(_lastFetchedAt!) > const Duration(minutes: 10);
    if (!forceRefresh && _map.isNotEmpty && _channelOrder.isNotEmpty && !stale) {
      return;
    }
    if (_fetching) return;
    _fetching = true;
    try {
      // /api/pub/models returns models in the website's exact channel sort order.
      final res = await http
          .get(
            Uri.https('token.duxinapi.cn', '/api/pub/models'),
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
        if (list is List && list.isNotEmpty) {
          await updateFromRawList(list, preserveOrder: true);
          return;
        }
      }
      // Fallback to /api/user/models if /api/pub/models is unavailable.
      final fallback = await http
          .get(
            Uri.https('token.duxinapi.cn', '/api/user/models'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 12));
      if (fallback.statusCode >= 200 && fallback.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(fallback.bodyBytes));
        final list = decoded is List
            ? decoded
            : (decoded is Map
                  ? (decoded['items'] ?? decoded['models'] ?? decoded['data'])
                  : null);
        if (list is List) {
          await updateFromRawList(list, preserveOrder: false);
        }
      }
    } catch (_) {
    } finally {
      _fetching = false;
    }
  }
}
