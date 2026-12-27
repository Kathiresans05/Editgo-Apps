import 'image_upload_stub.dart'
    if (dart.library.html) 'image_upload_web.dart'
    if (dart.library.io) 'image_upload_io.dart';

class ImageUploadHelper {
  static Future<Map<String, dynamic>?> pickAndUploadImage() => pickAndUploadImageImpl();
}
