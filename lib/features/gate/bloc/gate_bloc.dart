import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/friendly_error.dart';
import '../../../core/queue.dart';
import '../../../core/session_store.dart';
import '../data/gate_repo.dart';

part 'gate_event.dart';
part 'gate_state.dart';

/// M18 / M19: scan a gate pass, then let the vehicle in, reject it or cancel
/// the entry. Without a repo (tests, sample mode) a sample pass is used and
/// nothing is posted.
class GateBloc extends Bloc<GateEvent, GateState> {
  GateBloc({this.repo, this.queue, this.store}) : super(const GateState()) {
    on<GatePassScanned>(_scan, transformer: droppable());
    on<GateDraftChanged>((e, emit) => emit(state.copyWith(point: e.point, invoice: e.invoice, photos: e.photos)));
    on<GateSubmitted>(_submit, transformer: droppable());
  }
  final GateRepo? repo;
  final OfflineQueue? queue;
  final SessionStore? store;

  static final sample = GatePass(
    gateNo: 'GE-24-00187',
    detail: const {'UD100_Character01': 'MH 12 AB 4521', 'Calculated_Name': 'Acme Motors', 'UDCodes_CodeDesc': 'Inward', 'UD100_Key1': 'PO-5530', 'Calculated_MaxNum': '187'},
    points: const ['DK1', 'DK2'],
    custOrVend: '2',
  );

  Future<void> _scan(GatePassScanned e, Emitter<GateState> emit) async {
    final no = e.gateNo.trim();
    if (no.isEmpty) return;
    final r = repo;
    if (r == null) return emit(GateState(pass: sample, point: sample.points.first, sent: state.sent));
    emit(GateState(loading: true, sent: state.sent));
    try {
      final p = await r.load(no);
      emit(GateState(pass: p, point: p.savedPoint ?? p.points.firstOrNull, sent: state.sent));
    } catch (x) {
      emit(GateState(error: friendly(x), sent: state.sent));
    }
  }

  /// Saved to the offline queue first (nothing lost on a Wi-Fi drop), then sent.
  Future<void> _submit(GateSubmitted e, Emitter<GateState> emit) async {
    final p = state.pass;
    if (p == null) return emit(state.copyWith(error: 'Scan the gate pass first.'));
    if (p.points.isNotEmpty && (state.point ?? '').isEmpty) return emit(state.copyWith(error: 'Pick the ${p.pointLabel.toLowerCase()}.'));
    if (e.action != GateAction.accept && e.reason == null) return emit(state.copyWith(error: 'Pick a reason.'));
    final q = queue, s = store;
    if (q != null && s != null) {
      emit(state.copyWith(busy: true, error: null));
      final job = GateRepo.job(p, e.action,
          company: s.enrolment!.company, user: s.shift!.user, point: state.point ?? '', invoice: state.invoice, reason: e.reason, remark: e.remark, photos: [...state.photos, ...e.photos]);
      final tag = 'GATE ${p.gateNo}';
      final before = {for (final j in await q.jobsFor(tag)) j.id};
      await q.add('gate', '$tag · ${e.action.name}', job);
      final failed = (await q.jobsFor(tag)).where((j) => !before.contains(j.id) && j.status == 'failed').firstOrNull;
      if (failed != null) return emit(state.copyWith(busy: false, error: failed.error));
    }
    emit(GateState(sent: GateSent(p.vehicleNo, e.action, state.sentCount + 1)));
  }
}
