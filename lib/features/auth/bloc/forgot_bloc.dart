import 'package:flutter_bloc/flutter_bloc.dart';

import 'submit_state.dart';

part 'forgot_event.dart';

/// 04 · Forgot password. No backend yet: the request is mocked and returns
/// a request ID. Replace [_send] with the real IT/ERP-support call.
class ForgotBloc extends Bloc<ResetRequested, SubmitState> {
  ForgotBloc() : super(const SubmitState()) {
    on<ResetRequested>(_send);
  }

  Future<void> _send(ResetRequested e, Emitter<SubmitState> emit) async {
    if (e.who.trim().isEmpty) return emit(const SubmitState(error: 'Enter your username or employee ID.'));
    emit(const SubmitState(busy: true));
    await Future<void>.delayed(const Duration(milliseconds: 600)); // mock
    final id = DateTime.now().millisecondsSinceEpoch.remainder(100000).toString().padLeft(5, '0');
    emit(SubmitState(done: true, result: (e.who.trim().toUpperCase(), id)));
  }
}
