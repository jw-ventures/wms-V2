import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'epicor/epicor_client.dart';
import 'session_store.dart';

/// Where the device is in its lifecycle. The router redirects from this alone.
class SessionState extends Equatable {
  const SessionState({this.enrolled = false, this.inShift = false, this.hasPin = false, this.locked = false});
  final bool enrolled, inShift, hasPin, locked;

  @override
  List<Object?> get props => [enrolled, inShift, hasPin, locked];
}

class SessionCubit extends Cubit<SessionState> {
  SessionCubit(this.store, this.epicor) : super(_from(store));
  final SessionStore store;
  final EpicorClient epicor;

  /// How long the app may sit in the background before asking for the PIN.
  // ponytail: fixed value until P03 Settings exists; requirements don't give one.
  static const idleLock = Duration(minutes: 5);
  DateTime? _pausedAt;

  static SessionState _from(SessionStore s) =>
      SessionState(enrolled: s.enrolment != null, inShift: s.shift != null, hasPin: s.shift?.pinHash != null, locked: s.locked);

  void refresh() => emit(_from(store));

  void paused() => _pausedAt = DateTime.now();

  void resumed() {
    final p = _pausedAt;
    _pausedAt = null;
    if (p != null && state.hasPin && DateTime.now().difference(p) >= idleLock) lock();
  }

  void lock() {
    store.locked = true;
    refresh();
  }

  /// Unlocks; renews the Epicor session with the shift password if the token
  /// died while the device was locked.
  Future<bool> unlock(String pin) async {
    if (!store.checkPin(pin)) return false;
    store.locked = false;
    if (!epicor.signedIn) {
      final pw = await store.password();
      if (pw != null) {
        try {
          await epicor.signIn(store.enrolment!.server, store.shift!.user, pw);
        } catch (_) {/* stays offline; screens that need Epicor will say so */}
      }
    }
    refresh();
    return true;
  }

  Future<void> endShift() async {
    epicor.signOut();
    await store.endShift();
    refresh();
  }
}
