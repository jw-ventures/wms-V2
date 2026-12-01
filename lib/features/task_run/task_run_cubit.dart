import 'package:equatable/equatable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/mock.dart';

enum RunStep { bin, item, qty }

class RunState extends Equatable {
  const RunState({required this.line, required this.step, required this.qty, this.wrong, this.version = 0, this.finished = false});
  final int line; // index into task.lines
  final RunStep step;
  final int qty;
  final String? wrong; // last wrong scan → error sheet
  final int version; // bumps on every line change so the UI rebuilds
  final bool finished;

  RunState copy({int? line, RunStep? step, int? qty, String? wrong, bool clearWrong = false, bool? finished}) => RunState(
      line: line ?? this.line,
      step: step ?? this.step,
      qty: qty ?? this.qty,
      wrong: clearWrong ? null : (wrong ?? this.wrong),
      version: version + 1,
      finished: finished ?? this.finished);

  @override
  List<Object?> get props => [line, step, qty, wrong, version, finished];
}

/// S20 core task pattern: scan bin → scan item → confirm qty → next line → review.
/// A count task asks for the counted qty blind (starts at 0); others default to asked.
class TaskRunCubit extends Cubit<RunState> {
  TaskRunCubit(this.task) : super(RunState(line: _firstOpen(task), step: RunStep.bin, qty: 0)) {
    _resetQty();
  }
  final Task task;

  static int _firstOpen(Task t) => t.lines.indexWhere((l) => l.done == 0 && !l.skipped).clamp(0, t.lines.length - 1);

  TaskLine get current => task.lines[state.line];
  bool get blind => task.type == TaskType.count;

  void _resetQty() => emit(state.copy(qty: blind ? 0 : current.asked));

  /// Any scan (trigger, RFID or camera) lands here.
  void scan(String code) {
    code = code.trim().toUpperCase();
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
        if (code == current.part.toUpperCase()) setQty(state.qty + 1); // each extra scan counts one
    }
  }

  /// "Use the suggested bin" from the error sheet.
  void useBin(String bin) => emit(state.copy(step: RunStep.item, clearWrong: true));

  void dismissError() => emit(state.copy(clearWrong: true));

  void setQty(int q) => emit(state.copy(qty: q));

  void confirmQty() {
    current.done = state.qty;
    if (state.qty < current.asked && !blind) current.problem ??= 'Short ${current.asked - state.qty}';
    _advance();
  }

  void skip() {
    current.skipped = true;
    _advance();
  }

  void _advance() {
    final next = task.lines.indexWhere((l) => l.done == 0 && !l.skipped);
    if (next < 0) return emit(state.copy(finished: true));
    emit(state.copy(line: next, step: RunStep.bin, clearWrong: true));
    _resetQty();
  }
}
