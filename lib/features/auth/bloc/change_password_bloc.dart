import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import 'submit_state.dart';

part 'change_password_event.dart';

/// 06 · Change password (after a temporary one).
class ChangePasswordBloc extends Bloc<PasswordChangeSubmitted, SubmitState> {
  ChangePasswordBloc(this._epicor) : super(const SubmitState()) {
    on<PasswordChangeSubmitted>(_save);
  }
  final EpicorClient _epicor;

  /// Placeholder until IT gives the real Epicor password policy.
  static bool meetsRules(String p) => p.length >= 8;

  Future<void> _save(PasswordChangeSubmitted e, Emitter<SubmitState> emit) async {
    if (!meetsRules(e.next)) return emit(const SubmitState(error: "The new password doesn't meet the rules."));
    if (e.next != e.again) return emit(const SubmitState(error: "The two passwords don't match yet."));
    emit(const SubmitState(busy: true));
    try {
      await _epicor.changePassword(e.user, e.current, e.next);
      emit(const SubmitState(done: true));
    } catch (x) {
      emit(SubmitState(error: friendly(x)));
    }
  }
}
