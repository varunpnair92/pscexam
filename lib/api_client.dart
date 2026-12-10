import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

dynamic _decodeUtf8JsonIsolate(Uint8List bytes) {
  return jsonDecode(utf8.decode(bytes));
}

class _CachedResponseEntry {
  final http.Response response;
  final DateTime expiresAt;

  const _CachedResponseEntry(this.response, this.expiresAt);

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// Shared persistent HTTP client with bounded TTL caching (memory + lightweight
/// persistent cache across restarts), isolate JSON parsing for large payloads,
/// and in-flight request deduplication for read-only endpoints across the app.
class AppHttpClient {
  AppHttpClient._();

  static const int _maxEntries = 150;
  static const int _maxDiskEntries = 35;
  static const int _maxDiskEntryChars = 350000;
  static const String _diskIndexKey = 'http_cache_v2_keys';
  static const String _diskPrefix = 'http_cache_v2_';
  static const String _vaultPrefix = 'http_offline_vault_v1_';
  static const String _vaultPackKeyPrefix = 'http_offline_pack_keys_v1_';
  static const int _maxVaultBodyChars = 1500000;
  static const List<String> _vaultExcludedSegments = <String>[
    'device-session',
    'login',
    'logout',
    'register',
    'submit',
    'vote',
    'report-issue',
    'offline-section-pack',
    'syllabus-study/offline-pack',
    'fcm_token',
  ];
  static const List<String> _diskPersistPaths = <String>[
    'syllabus-study',
    'keyword-search-summary',
    'keywordtimeline',
    'keyword-full-details',
    'masterkeyword',
    'parent-keyword-points',
    'master-keyword-points',
    'kbkeyword',
    'qbkeyword',
  ];

  static bool _shouldPersistToDisk(Uri uri) {
    final path = uri.path.toLowerCase();
    for (final seg in _diskPersistPaths) {
      if (path.contains(seg)) return true;
    }
    return false;
  }

  static final http.Client client = http.Client();
  static final LinkedHashMap<String, _CachedResponseEntry> _cache =
      LinkedHashMap<String, _CachedResponseEntry>();
  static final Map<String, Future<http.Response>> _inFlight =
      <String, Future<http.Response>>{};
  static final Map<String, List<Map<String, dynamic>>> _routeHistory =
      <String, List<Map<String, dynamic>>>{};

  static bool _isReadOnlyVaultCandidate(Uri uri) {
    final p = uri.path.toLowerCase();
    for (final seg in _vaultExcludedSegments) {
      if (p.contains(seg)) return false;
    }
    return true;
  }

  static String _vaultStorageKey(String rawKey) {
    int h1 = 0x811c9dc5;
    int h2 = 0x01000193;
    for (int i = 0; i < rawKey.length; i++) {
      final c = rawKey.codeUnitAt(i);
      h1 = ((h1 ^ c) * 0x01000193) & 0x7fffffff;
      h2 = ((h2 + (c * (i + 1))) * 0x85ebca6b) & 0x7fffffff;
    }
    return '$_vaultPrefix${h1.toRadixString(16)}_${h2.toRadixString(16)}';
  }

  static void _recordRouteResponse(String reqKey, http.Response resp, Uri uri) {
    if (resp.statusCode != 200 || !_isReadOnlyVaultCandidate(uri)) return;
    final route = Get.currentRoute.trim();
    if (route.isEmpty) return;
    final list = _routeHistory.putIfAbsent(route, () => <Map<String, dynamic>>[]);
    list.removeWhere((e) => e['key'] == reqKey);
    list.add({'key': reqKey, 'resp': resp, 'uri': uri.toString()});
    if (list.length > 15) {
      list.removeAt(0);
    }
  }

  static Future<http.Response?> _getOfflineVaultResponse(
    String reqKey, {
    String? cacheFallbackKey,
  }) async {
    final prefs = await getPrefs();
    final vKey = _vaultStorageKey(reqKey);
    final raw = prefs.getString(vKey);
    if (raw != null && raw.isNotEmpty) {
      return http.Response(
        raw,
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (cacheFallbackKey != null) {
      final dKey = _diskStorageKey(cacheFallbackKey);
      final cachedRaw = prefs.getString(dKey);
      if (cachedRaw != null && cachedRaw.isNotEmpty) {
        final sep = cachedRaw.indexOf('|');
        if (sep > 0) {
          return http.Response(
            cachedRaw.substring(sep + 1),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
      }
    }
    return null;
  }

  /// Permanently pins all recent 200 GET/read-only-POST payloads for [routeName]
  /// (and optional [fallbackEndpointUrl]) into the permanent Offline Vault.
  static Future<int> pinRouteRequestsForOffline(
    String packId,
    String routeName, {
    String? fallbackEndpointUrl,
  }) async {
    final prefs = await getPrefs();
    final cleanPack = _vaultStorageKey(packId);
    final packListKey = '$_vaultPackKeyPrefix$cleanPack';
    final savedKeys = List<String>.from(prefs.getStringList(packListKey) ?? const <String>[]);

    Future<bool> storeEntry(String reqKey, http.Response resp) async {
      if (resp.statusCode != 200) return false;
      final bodyStr = utf8.decode(resp.bodyBytes);
      if (bodyStr.isEmpty || bodyStr.length > _maxVaultBodyChars) return false;
      final vKey = _vaultStorageKey(reqKey);
      await prefs.setString(vKey, bodyStr);
      if (!savedKeys.contains(vKey)) savedKeys.add(vKey);
      return true;
    }

    int count = 0;
    final cleanRoute = routeName.trim();
    final entries = List<Map<String, dynamic>>.from(
      _routeHistory[cleanRoute] ?? const <Map<String, dynamic>>[],
    );
    for (final e in entries) {
      if (await storeEntry(e['key'] as String, e['resp'] as http.Response)) {
        count++;
      }
    }

    final ep = (fallbackEndpointUrl ?? '').trim();
    if (ep.isNotEmpty) {
      final epUri = Uri.tryParse(ep);
      if (epUri != null && epUri.hasScheme && _isReadOnlyVaultCandidate(epUri)) {
        try {
          final resp = await client.get(epUri).timeout(const Duration(seconds: 20));
          final reqKey = _buildKey('GET', epUri, null, null);
          if (await storeEntry(reqKey, resp)) {
            count++;
          }
        } catch (_) {}
      }
    }

    await prefs.setStringList(packListKey, savedKeys);
    return count;
  }

  /// Removes pinned HTTP vault payloads owned by [packId].
  static Future<void> unpinOfflineVaultPack(String packId) async {
    final prefs = await getPrefs();
    final cleanPack = _vaultStorageKey(packId);
    final packListKey = '$_vaultPackKeyPrefix$cleanPack';
    final keys = prefs.getStringList(packListKey) ?? const <String>[];
    for (final vKey in keys) {
      await prefs.remove(vKey);
    }
    await prefs.remove(packListKey);
  }

  static SharedPreferences? _prefs;
  static Future<SharedPreferences>? _prefsLoading;

  static Future<SharedPreferences> getPrefs() async {
    final existing = _prefs;
    if (existing != null) return existing;
    _prefsLoading ??= SharedPreferences.getInstance().then((p) {
      _prefs = p;
      return p;
    });
    return _prefsLoading!;
  }

  static Future<void> init([SharedPreferences? preloaded]) async {
    if (preloaded != null) {
      _prefs = preloaded;
      return;
    }
    await getPrefs();
  }

  /// Decodes UTF-8 JSON bytes on a background isolate when payload exceeds 40 KB
  /// so scrolling and route transitions stay smooth on large books and exams.
  static Future<dynamic> decodeJsonAsync(Uint8List bytes) async {
    if (bytes.lengthInBytes > 40960) {
      return compute(_decodeUtf8JsonIsolate, bytes);
    }
    return jsonDecode(utf8.decode(bytes));
  }

  static String _diskStorageKey(String rawKey) {
    // Stable FNV-1a 64-bit style hex hash to keep SharedPreferences keys short.
    int h1 = 0x811c9dc5;
    int h2 = 0x01000193;
    for (int i = 0; i < rawKey.length; i++) {
      final c = rawKey.codeUnitAt(i);
      h1 = ((h1 ^ c) * 0x01000193) & 0x7fffffff;
      h2 = ((h2 + (c * (i + 1))) * 0x85ebca6b) & 0x7fffffff;
    }
    return '$_diskPrefix${h1.toRadixString(16)}_${h2.toRadixString(16)}';
  }

  static String _buildKey(
    String method,
    Uri uri,
    String? bodyKey,
    Map<String, String>? headers,
  ) {
    final hdrKey = (headers == null || headers.isEmpty)
        ? ''
        : (headers.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
            .map((e) => '${e.key}=${e.value}')
            .join('&');
    return '$method|${uri.toString()}|${bodyKey ?? ''}|$hdrKey';
  }

  static http.Response? _getDiskCached(String key) {
    final prefs = _prefs;
    if (prefs == null) return null;
    try {
      final dKey = _diskStorageKey(key);
      final raw = prefs.getString(dKey);
      if (raw == null || raw.isEmpty) return null;
      final sep = raw.indexOf('|');
      if (sep <= 0) {
        prefs.remove(dKey);
        return null;
      }
      final expMs = int.tryParse(raw.substring(0, sep));
      if (expMs == null || DateTime.now().millisecondsSinceEpoch > expMs) {
        prefs.remove(dKey);
        return null;
      }
      final body = raw.substring(sep + 1);
      final resp = http.Response(
        body,
        200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
      // Promote into fast memory cache.
      _cache[key] = _CachedResponseEntry(
        resp,
        DateTime.fromMillisecondsSinceEpoch(expMs),
      );
      return resp;
    } catch (_) {
      return null;
    }
  }

  static void _putDiskCached(String key, http.Response resp, Duration ttl) {
    if (resp.statusCode != 200 || ttl < const Duration(minutes: 5)) return;
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      final bodyStr = utf8.decode(resp.bodyBytes);
      if (bodyStr.length > _maxDiskEntryChars) return;
      final expMs = DateTime.now().add(ttl).millisecondsSinceEpoch;
      final dKey = _diskStorageKey(key);
      final keys = List<String>.from(prefs.getStringList(_diskIndexKey) ?? const <String>[]);
      keys.remove(dKey);
      keys.add(dKey);
      while (keys.length > _maxDiskEntries) {
        final evicted = keys.removeAt(0);
        prefs.remove(evicted);
      }
      prefs.setString(dKey, '$expMs|$bodyStr');
      prefs.setStringList(_diskIndexKey, keys);
    } catch (_) {}
  }

  static http.Response? _getCached(String key, {bool allowDisk = true}) {
    final entry = _cache[key];
    if (entry == null) return allowDisk ? _getDiskCached(key) : null;
    if (entry.isExpired) {
      _cache.remove(key);
      return allowDisk ? _getDiskCached(key) : null;
    }
    // Refresh LRU position.
    _cache.remove(key);
    _cache[key] = entry;
    return entry.response;
  }

  static void _putCached(
    String key,
    http.Response resp,
    Duration ttl, {
    bool persistToDisk = false,
  }) {
    if (resp.statusCode != 200 || ttl <= Duration.zero) return;
    _cache.remove(key);
    while (_cache.length >= _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = _CachedResponseEntry(resp, DateTime.now().add(ttl));
    if (persistToDisk) {
      _putDiskCached(key, resp, ttl);
    }
  }

  /// Executes a GET request over the shared keep-alive [client].
  /// When [ttl] is provided (non-null and > Duration.zero), HTTP 200 responses
  /// are cached in memory and concurrent identical requests are deduplicated.
  static Future<http.Response> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration? ttl,
    Duration timeout = const Duration(seconds: 15),
    bool forceRefresh = false,
  }) {
    final key = _buildKey('GET', uri, null, headers);
    final persist = _shouldPersistToDisk(uri);
    final useCache = ttl != null && ttl > Duration.zero && !forceRefresh;
    if (forceRefresh && persist) {
      _prefs?.remove(_diskStorageKey(key));
    }
    if (useCache) {
      final cached = _getCached(key, allowDisk: persist);
      if (cached != null) return Future<http.Response>.value(cached);
    }

    if (!forceRefresh) {
      final pending = _inFlight[key];
      if (pending != null) return pending;
    }

    final future = () async {
      try {
        final resp = await client.get(uri, headers: headers).timeout(timeout);
        if (resp.statusCode >= 500) {
          final offline = await _getOfflineVaultResponse(key, cacheFallbackKey: persist ? key : null);
          if (offline != null) return offline;
        }
        if (ttl != null && ttl > Duration.zero) {
          _putCached(key, resp, ttl, persistToDisk: persist);
        }
        _recordRouteResponse(key, resp, uri);
        return resp;
      } catch (e) {
        final offline = await _getOfflineVaultResponse(key, cacheFallbackKey: persist ? key : null);
        if (offline != null) return offline;
        rethrow;
      } finally {
        _inFlight.remove(key);
      }
    }();

    _inFlight[key] = future;
    return future;
  }

  /// Executes a POST request with JSON-encoded [body] over the shared keep-alive
  /// [client]. Only cached/deduplicated when [cacheTtl] is explicitly provided
  /// (intended strictly for read-only search/query POST endpoints).
  static Future<http.Response> postJson(
    Uri uri, {
    Object? body,
    Map<String, String>? headers,
    Duration? cacheTtl,
    Duration timeout = const Duration(seconds: 20),
    bool forceRefresh = false,
  }) {
    final mergedHeaders = <String, String>{
      'Content-Type': 'application/json',
      if (headers != null) ...headers,
    };
    final encodedBody = body is String ? body : jsonEncode(body);
    final shouldCache = cacheTtl != null && cacheTtl > Duration.zero;
    final persist = _shouldPersistToDisk(uri);
    final key = shouldCache
        ? _buildKey('POST', uri, encodedBody, mergedHeaders)
        : null;

    if (shouldCache && forceRefresh && key != null && persist) {
      _prefs?.remove(_diskStorageKey(key));
    }

    if (shouldCache && !forceRefresh && key != null) {
      final cached = _getCached(key, allowDisk: persist);
      if (cached != null) return Future<http.Response>.value(cached);
      final pending = _inFlight[key];
      if (pending != null) return pending;
    }

    final postKey = _buildKey('POST', uri, encodedBody, mergedHeaders);
    final future = () async {
      try {
        final resp = await client
            .post(uri, headers: mergedHeaders, body: encodedBody)
            .timeout(timeout);
        if (resp.statusCode >= 500 && _isReadOnlyVaultCandidate(uri)) {
          final offline = await _getOfflineVaultResponse(postKey, cacheFallbackKey: shouldCache && persist ? key : null);
          if (offline != null) return offline;
        }
        if (shouldCache && key != null) {
          _putCached(key, resp, cacheTtl, persistToDisk: persist);
        }
        _recordRouteResponse(postKey, resp, uri);
        return resp;
      } catch (e) {
        if (_isReadOnlyVaultCandidate(uri)) {
          final offline = await _getOfflineVaultResponse(postKey, cacheFallbackKey: shouldCache && persist ? key : null);
          if (offline != null) return offline;
        }
        rethrow;
      } finally {
        if (key != null) _inFlight.remove(key);
      }
    }();

    if (key != null) {
      _inFlight[key] = future;
    }
    return future;
  }

  /// Executes a raw uncached POST request over the shared keep-alive [client].
  static Future<http.Response> post(
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
    Duration timeout = const Duration(seconds: 20),
  }) {
    return client
        .post(uri, headers: headers, body: body, encoding: encoding)
        .timeout(timeout);
  }

  static void clearCache() {
    _cache.clear();
    final prefs = _prefs;
    if (prefs != null) {
      final keys = prefs.getStringList(_diskIndexKey) ?? const <String>[];
      for (final k in keys) {
        prefs.remove(k);
      }
      prefs.remove(_diskIndexKey);
    }
  }

  static void invalidateContains(String substring) {
    _cache.removeWhere((k, _) => k.contains(substring));
  }
}
