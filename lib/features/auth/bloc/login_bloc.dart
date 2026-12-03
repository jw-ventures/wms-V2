import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/session_store.dart';
import 'submit_state.dart';

part 'login_event.dart';

/// Result of a successful login; `changePassword` carries the user in [LoginBloc.pendingUser].
enum AfterLogin { onboarding, setPin, changePassword }

/// Keep in step with `version:` in pubspec.yaml (a test checks it).
const appVersion = '2.0.0'; // v2 of the app, above v1's 1.xx scheme so v1's Epicor version gate lets it in

/// True when the server's required version is newer than [app], compared
/// number by number ("1.04.2026" > "0.1.0"). v1 blocked on any difference;
/// v2 only blocks when it is behind.
bool needsUpdate(String server, String app) {
  List<int> parts(String v) => [for (final p in v.trim().split('.')) int.tryParse(p.replaceAll(RegExp(r'\D'), '')) ?? 0];
  final s = parts(server), a = parts(app);
  for (var i = 0; i < s.length || i < a.length; i++) {
    final d = (i < s.length ? s[i] : 0) - (i < a.length ? a[i] : 0);
    if (d != 0) return d > 0;
  }
  return false;
}

/// 03 · Log in. Signs in, then checks the user may work in the enrolled
/// company and that the plant exists there (same lookups as the 3D Stock page).
class LoginBloc extends Bloc<LoginSubmitted, SubmitState> {
  LoginBloc(this._store, this._epicor) : super(const SubmitState()) {
    on<LoginSubmitted>(_login, transformer: droppable()); // ignore double taps while busy
  }
  final SessionStore _store;
  final EpicorClient _epicor;
  String? pendingUser;

  Future<void> _login(LoginSubmitted ev, Emitter<SubmitState> emit) async {
    final user = ev.user.trim().toUpperCase();
    if (user.isEmpty || ev.password.isEmpty) return emit(const SubmitState(error: 'Enter your username and password.'));
    emit(const SubmitState(busy: true));
    final e = _store.enrolment!;
    try {
      await _epicor.signIn(e.server, user, ev.password);
      final need = await _requiredVersion(e.company);
      if (need.isNotEmpty && needsUpdate(need, appVersion)) {
        throw EpicorError('This app is out of date (version $appVersion, Epicor needs $need). Ask IT to update it.');
      }
      final me = await _epicor.me(user);
      if (!me.companies.any((c) => c.id == e.company)) {
        throw EpicorError("Your Epicor login isn't set up for ${e.company}. Ask IT.");
      }
      final plants = await _epicor.plants([e.company]);
      if (!plants.any((p) => p.id == e.plant)) {
        throw EpicorError("Plant ${e.plant} isn't in Epicor for ${e.company}. Ask IT to re-enrol this device.");
      }
      await _store.startShift(Shift(user: user, name: me.name, started: DateTime.now()));
      await _store.keepPassword(ev.password);
      await _store.savePrefs(user, _store.prefs(user).copyWith(role: me.roleFrom(await _epicor.roleGroups())));
      emit(SubmitState(done: true, result: _store.prefs(user).onboarded ? AfterLogin.setPin : AfterLogin.onboarding));
    } on EpicorError catch (err) {
      _epicor.signOut();
      // Epicor says "password has expired" for temporary passwords from IT.
      if ((err.detail ?? '').toLowerCase().contains('expired')) {
        pendingUser = user;
        return emit(const SubmitState(done: true, result: AfterLogin.changePassword));
      }
      emit(SubmitState(error: err.message));
    } catch (err) {
      _epicor.signOut();
      emit(SubmitState(error: friendly(err)));
    }
  }

  /// Company.JWL_WMS_Version_c, as v1's GetServerAppVersionAsync. Blank or
  /// unreadable means no check, as in v1.
  Future<String> _requiredVersion(String company) async {
    try {
      final j = await _epicor.get("/api/v1/Erp.BO.CompanySvc/Companies('${Uri.encodeComponent(company.replaceAll("'", "''"))}')");
      return '${(j is Map ? j['JWL_WMS_Version_c'] : null) ?? ''}'.trim();
    } on EpicorError {
      return '';
    }
  }
}
