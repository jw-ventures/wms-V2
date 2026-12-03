part of 'count_bloc.dart';

class CountState extends Equatable {
  const CountState({this.tasks = const [], this.task, this.rows = const [], this.counts = const {}, this.loading = false, this.error});
  final List<CountTask> tasks;
  final CountTask? task; // open work order; null shows the list to pick from
  final List<CountRow> rows;
  final Map<String, int> counts; // row key1 → qty counted on this device, not yet saved
  final bool loading;
  final String? error;

  List<String> get bins => {for (final r in rows) r.bin}.toList();
  List<CountRow> inBin(String bin) => rows.where((r) => r.bin == bin).toList();
  bool binDone(String bin) => inBin(bin).every((r) => r.done);
  CountRow? row(String? key) => rows.where((r) => r.key1 == key).firstOrNull;

  /// Auditor: lines where the counter disagrees with the system, not yet verified.
  List<CountRow> get diffs => rows.where((r) => r.counted != r.sys && !r.audited).toList();

  static const _keep = Object();
  CountState copyWith({List<CountTask>? tasks, Object? task = _keep, List<CountRow>? rows, Map<String, int>? counts, bool? loading, Object? error = _keep}) => CountState(
        tasks: tasks ?? this.tasks,
        task: identical(task, _keep) ? this.task : task as CountTask?,
        rows: rows ?? this.rows,
        counts: counts ?? this.counts,
        loading: loading ?? this.loading,
        error: identical(error, _keep) ? this.error : error as String?,
      );

  @override
  List<Object?> get props => [tasks, task, rows, counts, loading, error];
}
