import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:http/http.dart' as http;

class _CachedResponseEntry {
  final http.Response response;
  final DateTime expiresAt;

  const _CachedResponseEntry(this.response, this.expiresAt);

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// Shared persistent HTTP client with bounded TTL caching and in-flight
/// request deduplication for read-only endpoints across the app.
class AppHttpClient {
  AppHttpClient._();

  static const int _maxEntries = 150;
  static final http.Client client = http.Client();
  static final LinkedHashMap<String, _CachedResponseEntry> _cache =
      LinkedHashMap<String, _CachedResponseEntry>();
  static final Map<String, Future<http.Response>> _inFlight =
      <String, Future<http.Response>>{};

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

  static http.Response? _getCached(String key) {
    final entry = _cache[key];
    if (entry == null) return null;
    if (entry.isExpired) {
      _cache.remove(key);
      return null;
    }
    // Refresh LRU position.
    _cache.remove(key);
    _cache[key] = entry;
    return entry.response;
  }

  static void _putCached(String key, http.Response resp, Duration ttl) {
    if (resp.statusCode != 200 || ttl <= Duration.zero) return;
    _cache.remove(key);
    while (_cache.length >= _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = _CachedResponseEntry(resp, DateTime.now().add(ttl));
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
    final useCache = ttl != null && ttl > Duration.zero && !forceRefresh;
    if (useCache) {
      final cached = _getCached(key);
      if (cached != null) return Future<http.Response>.value(cached);
    }

    if (!forceRefresh) {
      final pending = _inFlight[key];
      if (pending != null) return pending;
    }

    final future = () async {
      try {
        final resp = await client.get(uri, headers: headers).timeout(timeout);
        if (ttl != null && ttl > Duration.zero) {
          _putCached(key, resp, ttl);
        }
        return resp;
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
    final key = shouldCache
        ? _buildKey('POST', uri, encodedBody, mergedHeaders)
        : null;

    if (shouldCache && !forceRefresh && key != null) {
      final cached = _getCached(key);
      if (cached != null) return Future<http.Response>.value(cached);
      final pending = _inFlight[key];
      if (pending != null) return pending;
    }

    final future = () async {
      try {
        final resp = await client
            .post(uri, headers: mergedHeaders, body: encodedBody)
            .timeout(timeout);
        if (shouldCache && key != null) {
          _putCached(key, resp, cacheTtl);
        }
        return resp;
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
  }

  static void invalidateContains(String substring) {
    _cache.removeWhere((k, _) => k.contains(substring));
  }
}
