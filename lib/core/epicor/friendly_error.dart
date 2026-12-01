import 'package:dio/dio.dart';

/// A plain-language error safe to show a worker. Never a stack trace or a raw
/// server body; the Epicor message is kept only as [detail] for the collapsed
/// "code" row on the error sheet.
class EpicorError implements Exception {
  const EpicorError(this.message, {this.detail, this.signedOut = false, this.offline = false});
  final String message;
  final String? detail;
  final bool signedOut;
  /// Network/timeout: worth retrying later as-is (the offline queue keeps it).
  final bool offline;

  factory EpicorError.from(DioException e) {
    final code = e.response?.statusCode;
    final data = e.response?.data;
    final detail = data is Map ? (data['ErrorMessage'] ?? data['Message'])?.toString() : null;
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
