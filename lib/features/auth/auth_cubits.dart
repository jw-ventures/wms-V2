import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/epicor/epicor_client.dart';
import '../../core/epicor/friendly_error.dart';
import '../../core/session_store.dart';

class SubmitState extends Equatable {
  const SubmitState({this.busy = false, this.error, this.done = false, this.result});
  final bool busy, done;
  final String? error;
  final Object? result;
  @override
  List<Object?> get props => [busy, error, done, result];
}

enum AfterLogin { onboarding, setPin, changePassword }

/// 03 · Log in. Signs in, then checks the user may work in the enrolled
/// company and that the plant exists there (same lookups as the 3D Stock page).
class LoginCubit extends Cubit<SubmitState> {
  LoginCubit(this._store, this._epicor) : super(const SubmitState());
  final SessionStore _store;
  final EpicorClient _epicor;

  Future<void> login(String user, String password) async {
    user = user.trim().toUpperCase();
    if (user.isEmpty || password.isEmpty) return emit(const SubmitState(error: 'Enter your username and password.'));
    emit(const SubmitState(busy: true));
    final e = _store.enrolment!;
    try {
      await _epicor.signIn(e.server, user, password);
      final me = await _epicor.me(user);
      if (!me.companies.any((c) => c.id == e.company)) {
        throw EpicorError("Your Epicor login isn't set up for ${e.company}. Ask IT.");
      }
      final plants = await _epicor.plants([e.company]);
      if (!plants.any((p) => p.id == e.plant)) {
        throw EpicorError("Plant ${e.plant} isn't in Epicor for ${e.company}. Ask IT to re-enrol this device.");
      }
      await _store.startShift(Shift(user: user, name: me.name, started: DateTime.now()));
      await _store.keepPassword(password);
      await _store.savePrefs(user, _store.prefs(user).copyWith(role: me.roleFrom(await _epicor.roleGroups())));
      emit(SubmitState(done: true, result: _store.prefs(user).onboarded ? AfterLogin.setPin : AfterLogin.onboarding));
    } on EpicorError catch (err) {
      _epicor.signOut();
      // Epicor says "password has expired" for temporary passwords from IT.
      if ((err.detail ?? '').toLowerCase().contains('expired')) {
        _pendingUser = user;
        return emit(const SubmitState(done: true, result: AfterLogin.changePassword));
      }
      emit(SubmitState(error: err.message));
    } catch (err) {
      _epicor.signOut();
      emit(SubmitState(error: friendly(err)));
    }
  }

  String? _pendingUser;
  String? get pendingUser => _pendingUser;
}

/// 04 · Forgot password. No backend yet: the request is mocked and returns
/// a request ID. Replace [send] with the real IT/ERP-support call.
class ForgotCubit extends Cubit<SubmitState> {
  ForgotCubit() : super(const SubmitState());

  Future<void> send(String who, String note) async {
    if (who.trim().isEmpty) return emit(const SubmitState(error: 'Enter your username or employee ID.'));
    emit(const SubmitState(busy: true));
    await Future<void>.delayed(const Duration(milliseconds: 600)); // mock
    final id = DateTime.now().millisecondsSinceEpoch.remainder(100000).toString().padLeft(5, '0');
    emit(SubmitState(done: true, result: (who.trim().toUpperCase(), id)));
  }
}

/// 06 · Change password (after a temporary one).
class ChangePasswordCubit extends Cubit<SubmitState> {
  ChangePasswordCubit(this._epicor) : super(const SubmitState());
  final EpicorClient _epicor;

  /// Placeholder until IT gives the real Epicor password policy.
  static bool meetsRules(String p) => p.length >= 8;

  Future<void> save(String user, String current, String next, String again) async {
    if (!meetsRules(next)) return emit(const SubmitState(error: "The new password doesn't meet the rules."));
    if (next != again) return emit(const SubmitState(error: "The two passwords don't match yet."));
    emit(const SubmitState(busy: true));
    try {
      await _epicor.changePassword(user, current, next);
      emit(const SubmitState(done: true));
    } catch (e) {
      emit(SubmitState(error: friendly(e)));
    }
  }
}
