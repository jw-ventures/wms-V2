import 'dart:typed_data';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/friendly_error.dart';
import '../../../core/mock.dart';
import '../../../core/queue.dart';
import '../data/receiving_repo.dart';

part 'receiving_event.dart';
part 'receiving_state.dart';

/// M05–M08 Receiving / GRN. Signed in to Epicor: real ASNs, writes go through
/// the offline queue (kind `grn`). Otherwise the sample ASNs from [MockRepo]
/// and writes just change them in memory.
class ReceivingBloc extends Bloc<ReceivingEvent, ReceivingState> {
  ReceivingBloc(MockRepo sample, {this.repo, this.queue})
      : super(ReceivingState(asns: [for (final t in sample.tasks.where((t) => t.type == TaskType.receive)) Asn.fromTask(t)])) {
    on<ReceivingLoaded>(_load, transformer: droppable());
    on<AsnOpened>(_open);
    on<LineOpened>(_lineOpened);
    on<InfoOpened>(_infoOpened);
    on<AttachmentOpened>(_view, transformer: droppable());
    on<PreviewClosed>((e, emit) => emit(state.copyWith(preview: null)));
    on<LineReceived>(_receive, transformer: sequential());
    on<GrnLineChanged>(_change, transformer: sequential());
    on<InfoSaved>(_saveInfo, transformer: sequential());
    on<PhotoTaken>(_photo, transformer: sequential());
    on<GrnCompleted>(_complete, transformer: sequential());
  }
  final ReceivingRepo? repo;
  final OfflineQueue? queue;

  bool get live => repo?.live == true && queue != null;

  static Future<T> _opt<T>(Future<T> Function() f, T empty) async {
    try {
      return await f();
    } catch (_) {
      return empty;
    }
  }

  Future<void> _load(ReceivingLoaded e, Emitter<ReceivingState> emit) async {
    if (!live) return;
    emit(state.copyWith(loading: true));
    try {
      emit(state.copyWith(asns: await repo!.asns(), loading: false, error: null));
    } catch (x) {
      emit(state.copyWith(loading: false, error: friendly(x)));
    }
  }

  Future<void> _open(AsnOpened e, Emitter<ReceivingState> emit) async {
    final a = state.byId(e.id);
    if (!live || a == null) return;
    final r = repo!;
    emit(state.copyWith(loading: true));
    try {
      final lines = await r.lines(a);
      final got = await r.received(a);
      a.lines..clear()..addAll(lines);
      a.received..clear()..addAll(got);
      emit(state.copyWith(loading: false, error: null));
    } catch (x) {
      return emit(state.copyWith(loading: false, error: friendly(x)));
    }
    // Pick lists once per session; each is optional.
    if (state.warehouses.isEmpty) {
      emit(state.copyWith(
        qualityReasons: await _opt(r.qualityReasons, const <String>[]),
        pallets: await _opt(r.palletTypes, const <(String, String)>[]),
        warehouses: await _opt(r.warehouses, const <String>[]),
      ));
    }
  }

  Future<void> _lineOpened(LineOpened e, Emitter<ReceivingState> emit) async {
    final l = state.byId(e.id)?.lines.where((l) => l.poLine == e.poLine).firstOrNull;
    if (!live || l == null || l.lot.isNotEmpty) return;
    l.lot = await _opt(() => repo!.nextLot(l.part), '');
    emit(state.copyWith());
  }

  Future<void> _infoOpened(InfoOpened e, Emitter<ReceivingState> emit) async {
    final a = state.byId(e.id);
    if (!live || a == null) return;
    final atts = await _opt(() => repo!.attachments(a), const <Attachment>[]);
    a.attachments..clear()..addAll(atts);
    emit(state.copyWith(rejectReasons: state.rejectReasons.isEmpty ? await _opt(repo!.rejectReasons, const <String>[]) : null));
  }

  Future<void> _view(AttachmentOpened e, Emitter<ReceivingState> emit) async {
    if (!live) return;
    try {
      emit(state.copyWith(preview: (e.attachment, await repo!.download(e.attachment))));
    } catch (x) {
      emit(state.copyWith(result: ReceivingResult('', 'view', friendly(x), false, state.resultCount + 1)));
    }
  }

  Future<void> _receive(LineReceived e, Emitter<ReceivingState> emit) async {
    final a = state.byId(e.id)!;
    final l = a.lines.firstWhere((l) => l.poLine == e.poLine);
    final i = e.input;
    final stop = i.bin.isEmpty
        ? 'Scan the bin where you unloaded it.'
        : i.pcid.isEmpty
            ? 'Scan the pallet ID, or pick a new pallet.'
            : i.qty <= 0
                ? 'Received quantity cannot be zero.'
                : null;
    emit(state.copyWith(lastBin: i.bin));
    await _send(emit, a, 'line', 'line ${l.poLine} · ${l.part}', stop, () => ReceivingRepo.lineJob(a, l, i), (posted) async {
      l.receivedQty += i.ourBasis && l.converts && l.factor > 0 ? i.qty / l.factor : i.qty;
      if (!live) a.received.add(GrnLine(packLine: a.received.length + 1, part: l.part, desc: l.desc, uom: l.uom, bin: i.bin, pcid: i.pcid, lot: l.lot, qty: i.qty.toDouble()));
      if (posted) a.received..clear()..addAll(await _opt(() => repo!.received(a), a.received.toList()));
    });
  }

  Future<void> _change(GrnLineChanged e, Emitter<ReceivingState> emit) async {
    final a = state.byId(e.id)!;
    final g = a.received.firstWhere((g) => g.packLine == e.packLine);
    final del = e.qty <= 0;
    await _send(emit, a, 'edit', '${del ? 'delete' : 'change'} GRN line ${g.packLine} · ${g.part}', null,
        () => del ? ReceivingRepo.deleteJob(a, g) : ReceivingRepo.editJob(a, g, e.qty), (_) async => del ? a.received.remove(g) : g.qty = e.qty.toDouble());
  }

  Future<void> _saveInfo(InfoSaved e, Emitter<ReceivingState> emit) async {
    final a = state.byId(e.id)!;
    final f = e.fields;
    final stop = ReceivingRepo.tempsMissing(f)
        ? 'Enter the first and last temperature.'
        : (f['VS_VehicleCancelled_c'] == true || f['VS_VehicleAccept_c'] == true) && '${f['VS_VehicleRejectedReason_c'] ?? ''}'.isEmpty
            ? 'Pick a reason for the vehicle.'
            : null;
    await _send(emit, a, 'info', 'checklist', stop, () => ReceivingRepo.infoJob(a, f), (_) async => a.head.addAll(f));
  }

  Future<void> _photo(PhotoTaken e, Emitter<ReceivingState> emit) async {
    final a = state.byId(e.id)!;
    await _send(emit, a, 'photo', 'photo ${e.label}', null, () => ReceivingRepo.photoJob(a, e.code, e.label, e.path), (posted) async {
      if (!posted) {
        a.photosWaiting++;
        return;
      }
      a.attachments..clear()..addAll(await _opt(() => repo!.attachments(a), a.attachments.toList()));
    });
  }

  Future<void> _complete(GrnCompleted e, Emitter<ReceivingState> emit) async {
    final a = state.byId(e.id)!;
    final stop = ReceivingRepo.tempsMissing(a.head) && live ? 'Enter the first and last temperature in Photos and info first.' : null;
    await _send(emit, a, 'complete', 'complete GRN', stop, () => ReceivingRepo.completeJob(a, repo!.user), (_) async => a.completed = true);
  }

  /// Saves [job] to the offline queue (it sends at once when online) and
  /// reports what Epicor said. [applied] updates the local copy unless refused;
  /// its flag is true when Epicor already took it. Sample mode skips the queue.
  Future<void> _send(Emitter<ReceivingState> emit, Asn a, String what, String label, String? stop, Map<String, dynamic> Function() job, Future<void> Function(bool posted) applied) async {
    String? refused = stop;
    var queued = false;
    if (stop == null) {
      emit(state.copyWith(busy: '${a.id}/$what'));
      final q = queue;
      if (!live || q == null) {
        await applied(false);
      } else {
        final full = '${a.id} · $label';
        int last(List<Job> js) => js.fold(0, (m, j) => j.id > m ? j.id : m);
        final before = last(await q.jobsFor(a.id));
        await q.add('grn', full, job());
        final mine = (await q.jobsFor(a.id)).where((j) => j.id > before && j.label == full).firstOrNull;
        refused = mine?.status == 'failed' ? mine!.error : null;
        queued = mine != null && refused == null;
        if (refused == null) await applied(!queued);
      }
    }
    emit(state.copyWith(busy: null, result: ReceivingResult(a.id, what, refused, queued, state.resultCount + 1)));
  }
}
