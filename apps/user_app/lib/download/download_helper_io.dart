import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../config/api_config.dart';

Future<void> downloadUrlImpl(String url, String filename) async {
  try {
    final resolved = ApiConfig.resolveUrl(url);
    final res = await http.get(Uri.parse(resolved));
    if (res.statusCode != 200) return;

    Directory? targetDir;
    if (Platform.isAndroid) {
      final publicDownload = Directory('/storage/emulated/0/Download');
      if (await publicDownload.exists()) {
        targetDir = publicDownload;
      }
    }
    targetDir ??= await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();

    final base = filename.trim().split(RegExp(r'[/\\]')).last;
    final safeName = base.isEmpty ? 'editgo_video_${DateTime.now().millisecondsSinceEpoch}.mp4' : base;
    final file = File('${targetDir.path}${Platform.pathSeparator}$safeName');
    await file.writeAsBytes(res.bodyBytes);
  } catch (_) {}
}
