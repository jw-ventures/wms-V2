part of 'login_bloc.dart';

final class LoginSubmitted {
  const LoginSubmitted(this.user, this.password);
  final String user, password;
}
