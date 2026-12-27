import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class AuthHttp {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static Future<Map<String, String>> headers([Map<String, String>? extra]) async {
    final map = <String, String>{...?extra};
    try {
      final token = await _storage.read(key: 'jwt_token')
          .timeout(const Duration(milliseconds: 400), onTimeout: () => null);
      if (token != null && token.isNotEmpty) {
        map['Authorization'] = 'Bearer $token';
      }
    } catch (_) {}
    return map;
  }

  static Future<http.Response> get(Uri url, {Map<String, String>? headers}) async =>
      http.get(url, headers: await AuthHttp.headers(headers));

  static Future<http.Response> post(Uri url, {Map<String, String>? headers, Object? body}) async =>
      http.post(url, headers: await AuthHttp.headers(headers), body: body);

  static Future<http.Response> put(Uri url, {Map<String, String>? headers, Object? body}) async =>
      http.put(url, headers: await AuthHttp.headers(headers), body: body);

  static Future<http.Response> patch(Uri url, {Map<String, String>? headers, Object? body}) async =>
      http.patch(url, headers: await AuthHttp.headers(headers), body: body);

  static Future<http.Response> delete(Uri url, {Map<String, String>? headers, Object? body}) async =>
      http.delete(url, headers: await AuthHttp.headers(headers), body: body);

  static Future<http.StreamedResponse> sendMultipart(http.MultipartRequest req) async {
    req.headers.addAll(await AuthHttp.headers());
    return req.send();
  }
}
