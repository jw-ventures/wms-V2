import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/epicor_client.dart';
import '../../../core/session_store.dart';

part 'session_event.dart';
part 'session_state.dart';

/// Shift lifecycle: enrolled → in shift → PIN set → locked/unlocked → ended.
class SessionBloc extends Bloc<SessionEvent, SessionState> {
  SessionBloc(this.store, this.epicor) : super(_from(store)) {
    on<SessionRefreshed>((e, emit) => emit(_from(store)));
    on<AppPaused>((e, emit) => _pausedAt = DateTime.now());
    on<AppResumed>(_resumed);
    on<LockRequested>((e, emit) => _lock(emit));
    on<UnlockRequested>(_unlock, transformer: sequential());
    on<PinSet>(_pinSet);
    on<ShiftEnded>(_ended);
  }
  final SessionStore store;
  final EpicorClient epicor;

  /// How long the app may sit in the background before asking for the PIN.
  // ponytail: fixed value; requirements don't give one. Move to Settings if asked.
  static const idleLock = Duration(minutes: 5);
  DateTime? _pausedAt;

  static SessionState _from(SessionStore s) => SessionState(
        enrolled: s.enrolment != null,
        inShift: s.shift != null,
        hasPin: s.shift?.pinHash != null,
        locked: s.locked,
        onboarded: s.shift != null && s.prefs(s.shift!.user).onboarded,
        shiftOver: s.shift?.over ?? false,
        wrongPins: s.shift?.pinMisses ?? 0,
      );

  void _lock(Emitter<SessionState> emit) {
    store.locked = true;
    emit(_from(store));
  }

  void _resumed(AppResumed e, Emitter<SessionState> emit) {
    final p = _pausedAt;
    _pausedAt = null;
    if (p != null && state.hasPin && DateTime.now().difference(p) >= idleLock) return _lock(emit);
    emit(_from(store)); // picks up a shift that ended while the app was away
  }

  /// Unlocks; renews the Epicor session with the shift password if the token
  /// died while the device was locked.
  Future<void> _unlock(UnlockRequested e, Emitter<SessionState> emit) async {
    if (!store.checkPin(e.pin)) {
      final misses = await store.missPin();
      // Too many wrong PINs: end the shift and wipe the saved password, so the
      // device needs a full Epicor login again (issue #1).
      if (misses >= SessionStore.maxPinTries) return _ended(const ShiftEnded(), emit);
      return emit(state.copyWith(wrongPins: misses));
    }
    await store.clearPinMisses();
    store.locked = false;
    if (!epicor.signedIn) {
      final pw = await store.password();
      if (pw != null) {
        try {
          await epicor.signIn(store.enrolment!.server, store.shift!.user, pw);
        } catch (_) {/* stays offline; screens that need Epicor say so */}
      }
    }
    emit(_from(store));
  }

  Future<void> _pinSet(PinSet e, Emitter<SessionState> emit) async {
    if (e.shiftStart != null) await store.setShiftStart(e.shiftStart!);
    await store.setPin(e.pin);
    emit(_from(store));
  }

  Future<void> _ended(ShiftEnded e, Emitter<SessionState> emit) async {
    epicor.signOut();
    await store.endShift();
    emit(_from(store));
  }
}
