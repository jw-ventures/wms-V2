import 'package:image_picker/image_picker.dart';

/// Photo or video proof from the camera. Returns the local file path, or null
/// if the user backs out. Upload to Epicor AttachmentSvc happens on post.
// ponytail: upload not wired yet; the old app's AttachmentUploadService shows the calls.
Future<String?> captureProof({bool video = false}) async {
  final p = ImagePicker();
  final f = video
      ? await p.pickVideo(source: ImageSource.camera, maxDuration: const Duration(seconds: 30))
      : await p.pickImage(source: ImageSource.camera, imageQuality: 70, maxWidth: 1600);
  return f?.path;
}
