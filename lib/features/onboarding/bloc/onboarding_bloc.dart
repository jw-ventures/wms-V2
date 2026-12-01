import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/session_store.dart';

part 'onboarding_event.dart';
part 'onboarding_state.dart';

/// 07–15 · First login on a device: intro, permissions, notice, profile.
class OnboardingBloc extends Bloc<OnboardingEvent, OnboardingState> {
  OnboardingBloc(this._store) : super(const OnboardingState()) {
    on<NextStep>((e, emit) => emit(OnboardingState(step: state.step + 1)));
    on<IntroSkipped>((e, emit) => emit(const OnboardingState(step: OnboardingState.perms)));
    on<PermissionAllowed>(_allow);
    on<NoticeAccepted>(_accept);
    on<ProfileSubmitted>(_finish);
  }
  final SessionStore _store;
  String get _user => _store.shift!.user;

  Future<void> _allow(PermissionAllowed e, Emitter<OnboardingState> emit) async {
    await e.permissions.request(); // a "deny" is fine: the screen said what breaks
    emit(OnboardingState(step: state.step + 1));
  }

  /// DPDP consent record (on the device until a backend exists).
  Future<void> _accept(NoticeAccepted e, Emitter<OnboardingState> emit) async {
    await _store.savePrefs(_user, _store.prefs(_user).copyWith(noticeAcceptedAt: DateTime.now().toIso8601String()));
    emit(OnboardingState(step: state.step + 1));
  }

  Future<void> _finish(ProfileSubmitted e, Emitter<OnboardingState> emit) async {
    await _store.savePrefs(_user, _store.prefs(_user).copyWith(onboarded: true, lang: e.lang, shiftName: e.shiftName, zone: e.zone));
    emit(OnboardingState(step: state.step, done: true));
  }
}
