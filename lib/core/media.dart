import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Photo or video proof from the camera. Returns the local file path, or null
/// if the user backs out. Upload to Epicor AttachmentSvc happens on post.
///
/// The camera file lands in the app cache, which Android may clear before an
/// offline job syncs, so it is moved into the app's own documents folder and
/// deleted once uploaded (issue #11).
Future<String?> captureProof({bool video = false}) async {
  final p = ImagePicker();
  final f = video
      ? await p.pickVideo(source: ImageSource.camera, maxDuration: const Duration(seconds: 30))
      : await p.pickImage(source: ImageSource.camera, imageQuality: 70, maxWidth: 1600);
  if (f == null) return null;
  return keepProof(f.path, await getApplicationDocumentsDirectory());
}

/// Copies [path] into `<dir>/proof/` and removes the cache copy.
Future<String> keepProof(String path, Directory dir) async {
  final out = Directory('${dir.path}/proof');
  await out.create(recursive: true);
  final name = path.split(RegExp(r'[\\/]')).last;
  final kept = await File(path).copy('${out.path}/${DateTime.now().millisecondsSinceEpoch}_$name');
  try {
    await File(path).delete();
  } on FileSystemException {/* the cache copy is harmless if it stays */}
  return kept.path;
}
