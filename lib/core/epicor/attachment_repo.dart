import 'dart:convert';
import 'dart:typed_data';

import 'epicor_client.dart';
import 'friendly_error.dart';

/// Epicor document storage (Ice.BO.AttachmentSvc), shared by every module
/// that sends photos or files. Attaching the stored file to a record is the
/// caller's job (each BO has its own *Attch table, e.g. ReceiptSvc RcvHeadAttch).
/// Same calls as v1 Services/AttachmentUploadService.cs.
class AttachmentRepo {
  AttachmentRepo(this._epicor);
  final EpicorClient _epicor;

  static const _svc = '/api/v1/Ice.BO.AttachmentSvc';

  /// FileExists until a free name (`name(1)`, `name(2)` …, max 99), then
  /// UploadFile. Returns the server path Epicor stored it under.
  Future<String> upload({required String parentTable, required String Function(int seq) name, required Uint8List bytes, String docType = 'AP'}) async {
    var seq = 1;
    while (seq < 99 && await _exists(docType, parentTable, name(seq))) {
      seq++;
    }
    final r = await _epicor.post('$_svc/UploadFile', {'docTypeID': docType, 'parentTable': parentTable, 'fileName': name(seq), 'data': base64Encode(bytes)});
    final path = r is Map ? r['returnObj'] as String? : null;
    if (path == null || path.isEmpty) throw const EpicorError('Epicor did not keep the file. Try again.');
    return path;
  }

  /// v1 treats a failed FileExists as "free" and lets UploadFile decide.
  Future<bool> _exists(String docType, String parentTable, String fileName) async {
    try {
      final r = await _epicor.post('$_svc/FileExists', {'docTypeID': docType, 'parentTable': parentTable, 'fileName': fileName});
      return r is Map && r['returnObj'] == true;
    } on EpicorError catch (e) {
      if (e.offline) rethrow;
      return false;
    }
  }

  Future<Uint8List> download(int xFileRefNum) async {
    final r = await _epicor.post('$_svc/DownloadFileFromDocumentStorage', {'xFileRefNum': xFileRefNum, 'metadata': {}});
    final b64 = r is Map ? r['returnObj'] as String? : null;
    if (b64 == null || b64.isEmpty) throw const EpicorError('Epicor sent an empty file.');
    return base64Decode(b64);
  }
}
