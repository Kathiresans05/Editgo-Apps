import 'upload_helper_stub.dart'
    if (dart.library.html) 'upload_helper_web.dart';

class WebUploadHelper {
  static Future<Map<String, dynamic>?> pickAndUploadVideo() {
    return pickAndUploadVideoImpl();
  }

  static Future<Map<String, dynamic>?> pickAndUploadFile({required String accept}) {
    return pickAndUploadFileImpl(accept: accept);
  }
}
