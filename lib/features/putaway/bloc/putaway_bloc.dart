import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/friendly_error.dart';
import '../../../core/mock.dart';
import '../../../core/queue.dart';
import '../../move/data/move_repo.dart' show sendJob;
import '../data/putaway_repo.dart';

part 'putaway_event.dart';
part 'putaway_state.dart';

/// M09 Put away: GRN list → pallets on a GRN → scan pallet → scan bin → post.
/// With no [repo] (sample mode) it reads PA tasks from [MockRepo] and posts nothing.
class PutAwayBloc extends Bloc<PutAwayEvent, PutAwayState> {
  PutAwayBloc(this._mock, {this.repo, this.queue}) : super(const PutAwayState()) {
    on<PutAwayOpened>(_open, transformer: droppable());
    on<PutAwayGrnOpened>(_grn, transformer: restartable());
    on<PutAwayPalletChosen>((e, emit) => emit(state.copyWith(pallet: e.pcid, error: null, note: null)));
    on<PutAwayScanned>(_scan, transformer: sequential());
  }
  final MockRepo _mock;
  final PutAwayRepo? repo;
  final OfflineQueue? queue;

  List<Task> get _samples => _mock.ofType(TaskType.putAway);

  Future<void> _open(PutAwayOpened e, Emitter<PutAwayState> emit) async {
    emit(state.copyWith(loading: true, error: null, note: null));
    try {
      final r = repo;
      final grns = r == null ? [for (final t in _samples) PutAwayGrn(t.id, t.customer, t.zone, t.due)] : await r.grns();
      emit(state.copyWith(loading: false, grns: grns));
    } catch (x) {
      emit(state.copyWith(loading: false, error: friendly(x)));
    }
  }

  Future<void> _grn(PutAwayGrnOpened e, Emitter<PutAwayState> emit) async {
    emit(state.copyWith(grn: e.grn, pallets: const [], pallet: null, loading: true, error: null, note: null));
    try {
      final r = repo;
      final p = r == null
          ? [for (final l in _samples.where((t) => t.id == e.grn).expand((t) => t.lines)) PutAwayPallet(l.part, l.desc, l.bin, fromBin: 'DK2')]
          : await r.pallets(e.grn);
      emit(state.copyWith(loading: false, pallets: p));
    } catch (x) {
      emit(state.copyWith(loading: false, error: friendly(x)));
    }
  }

  /// A pallet label picks the pallet; any other code is the bin it goes to.
  Future<void> _scan(PutAwayScanned e, Emitter<PutAwayState> emit) async {
    final code = e.code.trim().toUpperCase();
    final hit = state.pallets.where((p) => p.pcid.toUpperCase() == code).firstOrNull;
    if (hit != null) return emit(state.copyWith(pallet: hit.pcid, error: null, note: null));
    final p = state.current;
    if (p == null) return emit(state.copyWith(error: "Pallet $code isn't on ${state.grn}. Scan a pallet from the list.", note: null));
    if (state.done.contains(p.pcid)) return emit(state.copyWith(error: '${p.pcid} is already put away.', note: null));

    emit(state.copyWith(posting: true, error: null, note: null));
    final r = repo, q = queue;
    try {
      String note = 'Put away ${p.pcid} to $code.';
      if (r == null || q == null) {
        for (final l in _samples.expand((t) => t.lines).where((l) => l.part == p.pcid)) {
          l.done = 1;
        }
        _mock.changed();
      } else {
        final left = await sendJob(q, 'putaway', '${state.grn} · ${p.pcid} → $code', PutAwayRepo.job(p, code));
        if (left?.status == 'failed') throw EpicorError(left!.error ?? 'Epicor refused this put-away.');
        if (left != null) note = 'Saved ${p.pcid} → $code on this phone. It posts when Epicor is back.';
      }
      // ponytail: done pallets live in memory (v1 kept them in Preferences); the
      // BAQ keeps listing them until Epicor closes the queue row.
      emit(state.copyWith(posting: false, done: {...state.done, p.pcid}, pallet: null, note: note));
    } catch (x) {
      emit(state.copyWith(posting: false, error: friendly(x)));
    }
  }
}
