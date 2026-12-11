import 'package:dio/dio.dart';

/// A plain-language error safe to show a worker. Never a stack trace or a raw
/// server body; the Epicor message is kept only as [detail] for the collapsed
/// "code" row on the error sheet.
class EpicorError implements Exception {
  const EpicorError(this.message, {this.detail, this.signedOut = false, this.offline = false, this.unsure = false});
  final String message;
  final String? detail;
  final bool signedOut;
  /// Network/timeout: worth retrying later as-is (the offline queue keeps it).
  final bool offline;
  /// A write was sent but no answer came back: it may or may not be saved.
  final bool unsure;

  factory EpicorError.from(DioException e) {
    final code = e.response?.statusCode;
    final data = e.response?.data;
    final detail = data is Map ? (data['ErrorMessage'] ?? data['Message'])?.toString() : null;
    // A write that timed out waiting for the answer was already sent: Epicor
    // may have saved it. Resending blindly can post it twice (issue #2), so it
    // is not treated as offline; the queue marks it for a person to check.
    final write = e.requestOptions.method.toUpperCase() != 'GET';
    if (e.type == DioExceptionType.receiveTimeout && write) {
      return const EpicorError("Epicor didn't answer in time and may already have saved this. Check in Epicor before you retry.", unsure: true);
    }
    switch (e.type) {
      case DioExceptionType.connectionTimeout || DioExceptionType.receiveTimeout || DioExceptionType.sendTimeout:
        return const EpicorError('Epicor is taking too long. Try again.', offline: true);
      case DioExceptionType.connectionError:
        return const EpicorError("Can't reach Epicor. Check the Wi-Fi and try again.", offline: true);
      case DioExceptionType.badCertificate:
        return const EpicorError('Secure connection failed. Ask IT to check this device.');
      default:
    }
    return switch (code) {
      401 => EpicorError('Wrong username or password.', detail: detail),
      403 => EpicorError("You don't have access to this. Ask your supervisor.", detail: detail),
      404 => EpicorError('Epicor service not found. Ask IT.', detail: detail),
      400 => EpicorError(detail ?? 'Epicor rejected this. Check and try again.', detail: detail),
      int c when c >= 500 => EpicorError('Epicor is down right now. Try again soon.', detail: detail),
      _ => EpicorError('Something went wrong. Try again.', detail: detail ?? e.message),
    };
  }

  @override
  String toString() => message;
}

String friendly(Object e) => e is EpicorError ? e.message : 'Something went wrong. Try again.';

/// UpdateExt with continueProcessingOnError answers HTTP 200 and lists row
/// errors in the body. Throws the first one so the job isn't taken as saved.
void checkUpdateExt(Object? r, {String what = 'this', String? detail}) {
  if (r is Map && r['parameters']?['errorsOccurred'] == true) {
    final err = (r['returnObj']?['BOUpdError'] as List?)?.firstOrNull;
    throw EpicorError('${err?['ErrorText'] ?? 'Epicor did not save $what.'}', detail: detail);
  }
}
