import 'image_upload_stub.dart' if (dart.library.html) 'image_upload_web.dart';

class ImageUploadHelper {
  static Future<Map<String, dynamic>?> pickAndUploadImage() => pickAndUploadImageImpl();
}
