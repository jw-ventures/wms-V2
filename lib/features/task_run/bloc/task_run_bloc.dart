import 'package:equatable/equatable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/mock.dart';

part 'task_run_event.dart';
part 'task_run_state.dart';

/// S20 core task pattern: scan bin → scan item → confirm qty → next line → review.
/// A count task asks for the counted qty blind (starts at 0); others default to asked.
class TaskRunBloc extends Bloc<TaskRunEvent, RunState> {
  TaskRunBloc(this.task) : super(_start(task)) {
    on<ItemScanned>(_scan);
    on<SuggestedBinUsed>((e, emit) => emit(state.copy(step: RunStep.item, clearWrong: true)));
    on<ErrorDismissed>((e, emit) => emit(state.copy(clearWrong: true)));
    on<QtyChanged>((e, emit) => emit(state.copy(qty: blind || e.qty <= current.asked ? e.qty : current.asked)));
    on<QtyConfirmed>(_confirm);
    on<LineSkipped>((e, emit) {
      current.skipped = true;
      _advance(emit);
    });
  }
  final Task task;

  static RunState _start(Task t) {
    final i = t.lines.indexWhere((l) => l.done == 0 && !l.skipped).clamp(0, t.lines.length - 1);
    return RunState(line: i, step: RunStep.bin, qty: t.type == TaskType.count ? 0 : t.lines[i].asked);
  }

  TaskLine get current => task.lines[state.line];
  bool get blind => task.type == TaskType.count;

  /// Any scan (trigger, RFID or camera) lands here.
  void _scan(ItemScanned e, Emitter<RunState> emit) {
    final code = e.code.trim().toUpperCase();
    switch (state.step) {
      case RunStep.bin:
        if (code == current.bin.toUpperCase()) {
          HapticFeedback.mediumImpact();
          emit(state.copy(step: RunStep.item, clearWrong: true));
        } else {
          HapticFeedback.heavyImpact();
          emit(state.copy(wrong: code));
        }
      case RunStep.item:
        if (code == current.part.toUpperCase()) {
          HapticFeedback.mediumImpact();
          emit(state.copy(step: RunStep.qty, clearWrong: true));
        } else {
          HapticFeedback.heavyImpact();
          emit(state.copy(wrong: code));
        }
      case RunStep.qty:
        // Each extra scan counts one, never past the asked qty on a pick (issue #5).
        if (code == current.part.toUpperCase() && (blind || state.qty < current.asked)) emit(state.copy(qty: state.qty + 1));
    }
  }

  void _confirm(QtyConfirmed e, Emitter<RunState> emit) {
    current.done = state.qty;
    if (state.qty < current.asked && !blind) current.problem ??= 'Short ${current.asked - state.qty}';
    _advance(emit);
  }

  void _advance(Emitter<RunState> emit) {
    final next = task.lines.indexWhere((l) => l.done == 0 && !l.skipped);
    if (next < 0) return emit(state.copy(finished: true));
    emit(state.copy(line: next, step: RunStep.bin, clearWrong: true, qty: blind ? 0 : task.lines[next].asked));
  }
}
