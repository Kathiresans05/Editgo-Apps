import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class AuthHttp {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static final ValueNotifier<bool> isOffline = ValueNotifier<bool>(false);
  static VoidCallback? onUnauthorized;
  static DateTime? _lastUnauthorizedAt;

  static Future<Map<String, String>> headers([Map<String, String>? extra]) async {
    final map = <String, String>{...?extra};
    try {
      final token = await _storage.read(key: 'jwt_token')
          .timeout(const Duration(seconds: 2), onTimeout: () => null);
      if (token != null && token.isNotEmpty) {
        map['Authorization'] = 'Bearer $token';
      }
    } catch (_) {}
    return map;
  }

  static Duration _defaultTimeout(Uri url, Duration? explicit) {
    if (explicit != null) return explicit;
    return url.path.contains('/api/auth/')
        ? const Duration(seconds: 90)
        : const Duration(seconds: 45);
  }

  static Future<http.Response> _run(
    Uri url,
    Future<http.Response> Function(Map<String, String> hdrs) exec, {
    Map<String, String>? extraHeaders,
    Duration? timeout,
  }) async {
    final hdrs = await headers(extraHeaders);
    try {
      final res = await exec(hdrs).timeout(_defaultTimeout(url, timeout));
      if (isOffline.value) isOffline.value = false;
      if (res.statusCode == 401 && !url.path.contains('/api/auth/')) {
        _triggerUnauthorized();
      }
      return res;
    } on TimeoutException {
      isOffline.value = true;
      rethrow;
    } catch (_) {
      isOffline.value = true;
      rethrow;
    }
  }

  static void _triggerUnauthorized() {
    final now = DateTime.now();
    if (_lastUnauthorizedAt != null &&
        now.difference(_lastUnauthorizedAt!).inSeconds < 4) {
      return;
    }
    _lastUnauthorizedAt = now;
    onUnauthorized?.call();
  }

  static String friendlyError(Object error) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('timeout')) {
      return 'Server took too long to respond. Please tap Retry.';
    }
    if (msg.contains('socket') || msg.contains('host lookup') || msg.contains('network')) {
      return 'No internet connection. Check Wi-Fi or mobile data and retry.';
    }
    return 'Could not reach server. Please try again.';
  }

  static Future<http.Response> get(Uri url, {Map<String, String>? headers, Duration? timeout}) =>
      _run(url, (h) => http.get(url, headers: h), extraHeaders: headers, timeout: timeout);

  static Future<http.Response> post(Uri url, {Map<String, String>? headers, Object? body, Duration? timeout}) =>
      _run(url, (h) => http.post(url, headers: h, body: body), extraHeaders: headers, timeout: timeout);

  static Future<http.Response> put(Uri url, {Map<String, String>? headers, Object? body, Duration? timeout}) =>
      _run(url, (h) => http.put(url, headers: h, body: body), extraHeaders: headers, timeout: timeout);

  static Future<http.Response> patch(Uri url, {Map<String, String>? headers, Object? body, Duration? timeout}) =>
      _run(url, (h) => http.patch(url, headers: h, body: body), extraHeaders: headers, timeout: timeout);

  static Future<http.Response> delete(Uri url, {Map<String, String>? headers, Object? body, Duration? timeout}) =>
      _run(url, (h) => http.delete(url, headers: h, body: body), extraHeaders: headers, timeout: timeout);

  static Future<http.StreamedResponse> sendMultipart(http.MultipartRequest req) async {
    req.headers.addAll(await AuthHttp.headers());
    try {
      final res = await req.send().timeout(const Duration(seconds: 90));
      if (isOffline.value) isOffline.value = false;
      return res;
    } catch (_) {
      isOffline.value = true;
      rethrow;
    }
  }
}
