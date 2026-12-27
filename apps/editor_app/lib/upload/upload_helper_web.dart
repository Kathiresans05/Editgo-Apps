// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../services/auth_http.dart';

Future<Map<String, dynamic>?> pickAndUploadVideoImpl() {
  return pickAndUploadFileImpl(accept: '.mp4,.mov,.avi,.mkv,.webm,video/*');
}

Future<Map<String, dynamic>?> pickAndUploadFileImpl({required String accept}) async {
  final completer = Completer<Map<String, dynamic>?>();
  final input = html.FileUploadInputElement()..accept = accept;

  input.onChange.listen((_) async {
    final files = input.files;
    if (files == null || files.isEmpty) {
      if (!completer.isCompleted) completer.complete(null);
      return;
    }

    final file = files.first;
    final reader = html.FileReader();
    reader.onLoadEnd.listen((_) async {
      try {
        final result = reader.result;
        if (result is! Uint8List) {
          if (!completer.isCompleted) completer.complete(null);
          return;
        }
        final request = http.MultipartRequest(
          'POST',
          Uri.parse('${ApiConfig.baseUrl}/api/media/upload'),
        );
        request.files.add(
          http.MultipartFile.fromBytes('file', result, filename: file.name),
        );
        final streamed = await AuthHttp.sendMultipart(request);
        final response = await http.Response.fromStream(streamed);
        if (response.statusCode == 200) {
          final data = Map<String, dynamic>.from(jsonDecode(response.body));
          if (!completer.isCompleted) completer.complete(data);
        } else {
          if (!completer.isCompleted) completer.complete(null);
        }
      } catch (_) {
        if (!completer.isCompleted) completer.complete(null);
      }
    });
    reader.readAsArrayBuffer(file);
  });

  input.click();
  return completer.future;
}
