import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../services/auth_http.dart';

Future<Map<String, dynamic>?> pickAndUploadVideoImpl() {
  return pickAndUploadFileImpl(accept: '.mp4,.mov,.avi,.mkv,.webm,video/*');
}

Future<Map<String, dynamic>?> pickAndUploadFileImpl({required String accept}) async {
  try {
    final List<String> allowed = accept.contains('video')
        ? ['mp4', 'mov', 'avi', 'mkv', 'webm']
        : (accept.contains('pdf') ? ['jpg', 'jpeg', 'png', 'webp', 'pdf'] : ['jpg', 'jpeg', 'png', 'webp']);

    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: allowed,
    );
    if (files.isEmpty) return null;

    final picked = files.first;
    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) return null;

    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConfig.baseUrl}/api/media/upload'),
    );
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: picked.name),
    );
    final streamed = await AuthHttp.sendMultipart(request);
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode == 200) {
      return Map<String, dynamic>.from(jsonDecode(response.body));
    }
    return null;
  } catch (_) {
    return null;
  }
}
