part of 'change_password_bloc.dart';

final class PasswordChangeSubmitted {
  const PasswordChangeSubmitted(this.user, this.current, this.next, this.again);
  final String user, current, next, again;
}
