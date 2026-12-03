import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/friendly_error.dart';
import '../../../core/queue.dart';
import '../data/count_repo.dart';

part 'count_event.dart';
part 'count_state.dart';

/// M11/M12 cycle count. Lines come from Epicor; counts stay on the device
/// until "Save count for this bin", then go through the offline queue.
/// Without a repo (not signed in, tests) it shows sample data.
class CountBloc extends Bloc<CountEvent, CountState> {
  CountBloc({this.repo, this.queue, this.audit = false})
      : super(CountState(tasks: const [CountRepo.sampleTask], task: CountRepo.sampleTask, rows: CountRepo.sample(audit: audit))) {
    on<CountTasksRequested>(_tasks, transformer: droppable());
    on<CountTaskOpened>(_open, transformer: restartable());
    on<CountScanned>(_scan, transformer: sequential());
    on<CountSet>((e, emit) => emit(state.copyWith(counts: {...state.counts, e.key: e.qty}, error: null)));
    on<BinSaved>(_saveBin, transformer: sequential());
    on<AuditLookedUp>(_lookUp, transformer: droppable());
    on<AuditSaved>(_audit, transformer: sequential());
    on<CountFinished>(_finish, transformer: sequential());
  }
  final CountRepo? repo;
  final OfflineQueue? queue;
  final bool audit;

  Future<void> _tasks(CountTasksRequested e, Emitter<CountState> emit) async {
    final r = repo;
    if (r == null) return;
    emit(const CountState(loading: true));
    try {
      final tasks = await r.tasks(audit: audit);
      emit(CountState(tasks: tasks));
      if (tasks.length == 1) await _load(tasks.single, emit);
    } catch (x) {
      emit(CountState(error: friendly(x)));
    }
  }

  Future<void> _open(CountTaskOpened e, Emitter<CountState> emit) async {
    final t = state.tasks.where((t) => t.id == e.id).firstOrNull;
    if (t != null) await _load(t, emit);
  }

  Future<void> _load(CountTask t, Emitter<CountState> emit) async {
    final r = repo;
    if (r == null) return emit(state.copyWith(task: t));
    emit(state.copyWith(task: t, rows: const [], counts: const {}, loading: true, error: null));
    try {
      emit(state.copyWith(rows: await r.rows(t.id, audit: audit), loading: false));
    } catch (x) {
      emit(state.copyWith(loading: false, error: friendly(x)));
    }
  }

  void _scan(CountScanned e, Emitter<CountState> emit) {
    final t = state.task;
    if (t == null) return;
    var hit = state.inBin(e.bin).where((r) => r.matches(e.code)).firstOrNull;
    var rows = state.rows;
    if (hit == null) {
      final p = e.code.split('~');
      if (p.length < 2) return emit(state.copyWith(error: "${e.code} isn't on this count in ${e.bin}. Scan the item's label."));
      final next = rows.fold(0, (m, r) => (int.tryParse(r.key2) ?? 0) > m ? int.parse(r.key2) : m) + 1;
      hit = CountRow(key1: CountRepo.newKey(), key2: '$next', wo: t.id, company: t.company, whs: t.whs, bin: e.bin, part: p[0], lot: p[1], batch: p.length > 2 ? p[2] : '', desc: 'Not usually in this bin', isNew: true);
      rows = [...rows, hit];
    }
    emit(state.copyWith(rows: rows, counts: {...state.counts, hit.key1: (state.counts[hit.key1] ?? 0) + 1}, error: null));
  }

  Future<void> _saveBin(BinSaved e, Emitter<CountState> emit) async {
    final lines = state.inBin(e.bin).where((r) => state.counts.containsKey(r.key1)).toList();
    if (lines.isEmpty) return emit(state.copyWith(error: 'Nothing counted in ${e.bin} yet. Scan the items or tap a line.'));
    String? refused;
    for (final l in lines) {
      refused = await _send('${l.bin} · ${l.part}', (r) => r.countJob(l, state.counts[l.key1]!)) ?? refused;
    }
    final saved = {for (final l in lines) l.key1};
    emit(state.copyWith(
      rows: [for (final r in state.rows) saved.contains(r.key1) ? r.copyWith(counted: state.counts[r.key1], done: true, isNew: false) : r],
      counts: {...state.counts}..removeWhere((k, _) => saved.contains(k)),
      error: refused,
    ));
  }

  Future<void> _lookUp(AuditLookedUp e, Emitter<CountState> emit) async {
    final r = repo, t = state.task;
    if (r == null || t == null) return emit(state.copyWith(error: "${e.code} isn't on this audit."));
    try {
      final found = await r.auditFind(t.id, e.code);
      if (found.isEmpty) return emit(state.copyWith(error: "${e.code} isn't on this audit."));
      final have = {for (final x in state.rows) x.key1};
      emit(state.copyWith(rows: [...state.rows, ...found.where((f) => !have.contains(f.key1))], error: null));
    } catch (x) {
      emit(state.copyWith(error: friendly(x)));
    }
  }

  Future<void> _audit(AuditSaved e, Emitter<CountState> emit) async {
    final l = state.row(e.key);
    if (l == null) return;
    final refused = await _send('audit · ${l.bin} · ${l.part}', (r) => r.auditJob(l, e.qty));
    emit(state.copyWith(rows: [for (final r in state.rows) r.key1 == e.key ? r.copyWith(audited: true) : r], error: refused));
  }

  Future<void> _finish(CountFinished e, Emitter<CountState> emit) async {
    final t = state.task;
    if (t == null) return;
    final refused = await _send('finish', (_) => CountRepo.finishJob(t, audit: audit));
    emit(state.copyWith(tasks: state.tasks.where((x) => x.id != t.id).toList(), task: null, rows: const [], counts: const {}, error: refused));
  }

  /// Saves the job to the offline queue (sends now if online) and returns
  /// Epicor's refusal for this work order, if any. Sample mode just returns.
  Future<String?> _send(String what, Map<String, dynamic> Function(CountRepo) job) async {
    final q = queue, r = repo, t = state.task;
    if (q == null || r == null || t == null) return null;
    await q.add('count', '${t.id} · $what', job(r));
    return (await q.jobsFor(t.id)).where((j) => j.status == 'failed').firstOrNull?.error;
  }
}

/// M13 auditor: same lines and queue, the audit BAQs and audit posts.
class AuditBloc extends CountBloc {
  AuditBloc({super.repo, super.queue}) : super(audit: true);
}
