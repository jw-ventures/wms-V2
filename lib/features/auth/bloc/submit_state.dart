import 'package:equatable/equatable.dart';

/// State shared by the auth form blocs (login, forgot, change password).
class SubmitState extends Equatable {
  const SubmitState({this.busy = false, this.error, this.done = false, this.result});
  final bool busy, done;
  final String? error;
  final Object? result;
  @override
  List<Object?> get props => [busy, error, done, result];
}
