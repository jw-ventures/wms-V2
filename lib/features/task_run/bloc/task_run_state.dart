part of 'task_run_bloc.dart';

enum RunStep { bin, item, qty }

class RunState extends Equatable {
  const RunState({required this.line, required this.step, required this.qty, this.wrong, this.version = 0, this.finished = false});
  final int line; // index into task.lines
  final RunStep step;
  final int qty;
  final String? wrong; // last wrong scan → error sheet
  final int version; // bumps on every change so the UI rebuilds (lines are mutable)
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
