import 'package:flutter/foundation.dart';

class ApiConfig {
  static const String _envBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  static String? _runtimeOverride;

  static void setBaseUrlOverride(String? url) {
    final clean = (url ?? '').trim();
    _runtimeOverride = clean.isEmpty ? null : _stripTrailingSlash(clean);
  }

  static String get baseUrl {
    if (_runtimeOverride != null && _runtimeOverride!.isNotEmpty) {
      return _runtimeOverride!;
    }
    if (_envBaseUrl.trim().isNotEmpty) {
      return _stripTrailingSlash(_envBaseUrl.trim());
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
  }

  static String get wsBaseUrl {
    final base = baseUrl;
    if (base.startsWith('https://')) {
      return 'wss://${base.substring(8)}';
    }
    if (base.startsWith('http://')) {
      return 'ws://${base.substring(7)}';
    }
    return 'ws://$base';
  }

  static String resolveUrl(String? rawUrl) {
    final val = (rawUrl ?? '').trim();
    if (val.isEmpty) return '';
    if (val.startsWith('http://localhost:8080')) {
      return '$baseUrl${val.substring('http://localhost:8080'.length)}';
    }
    if (val.startsWith('http://127.0.0.1:8080')) {
      return '$baseUrl${val.substring('http://127.0.0.1:8080'.length)}';
    }
    if (val.startsWith('http://') || val.startsWith('https://')) {
      return val;
    }
    return val.startsWith('/') ? '$baseUrl$val' : '$baseUrl/$val';
  }

  static String resolveStreamUrl(String? rawUrl) {
    return resolveUrl(rawUrl).replaceFirst('/api/media/download/', '/api/media/stream/');
  }

  static String _stripTrailingSlash(String url) {
    return url.endsWith('/') ? url.substring(0, url.length - 1) : url;
  }
}
