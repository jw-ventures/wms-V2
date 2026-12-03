import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/friendly_error.dart';
import '../../../core/queue.dart';
import '../../../core/session_store.dart';
import '../data/pack_repo.dart';

part 'pack_event.dart';
part 'pack_state.dart';

/// Creates the shipment for picked order [orderId] and returns its pack
/// number (CustShip PrePickedOrders → ProcessPickedOrder). Supplied by the
/// outbound / picked-orders work; until then the checklist only works on an
/// existing pack.
typedef ShipmentCreator = Future<int> Function(String orderId);

/// M14 pack entry, M15 pack details, M16 shipment checklist. Every post goes
/// through the offline queue (kind 'pack'). Without a repo (tests, sample
/// mode) sample data is shown and nothing is posted.
class PackBloc extends Bloc<PackEvent, PackState> {
  PackBloc({this.repo, this.queue, this.store, this.createShipment}) : super(const PackState()) {
    on<PackOpened>(_open, transformer: restartable());
    on<PackScanned>(_scan);
    on<PackLineSelected>((e, emit) => emit(state.copyWith(selected: e.index, error: null)));
    on<PackQtyChanged>((e, emit) => state.selected == null ? null : emit(state.copyWith(ship: {...state.ship, state.selected!: e.qty})));
    on<PackSaved>((e, emit) => _guard(emit, () async => await _saveLines(emit) ? 'saved' : null), transformer: droppable());
    on<PackCompleted>((e, emit) => _guard(emit, () => _complete(emit)), transformer: droppable());
    on<PackUnpicked>((e, emit) => _guard(emit, () => _unpick(e.bin)), transformer: droppable());
    on<ChecklistSubmitted>((e, emit) => _guard(emit, () => _checklist(e)), transformer: droppable());
  }
  final PackRepo? repo;
  final OfflineQueue? queue;
  final SessionStore? store;
  final ShipmentCreator? createShipment;

  static final sample = Pack(no: 1042, head: const {
    'Customer_Name': 'Acme Motors', 'ShipTo_Name': 'Pune plant', 'ShipHead_VS_FirstTemp_c': '4.0', 'ShipHead_VS_LastTemp_c': '4.2', 'ShipHead_VS_DockNum_c': 'DK3',
  }, lines: const [
    {'PickedOrders_PartNum': 'JW-PT-88213', 'OrderDtl_LineDesc': 'Hex bolt M10×40', 'PickedOrders_BinNum': 'DK2-STAGE', 'PickedOrders_LotNum': 'L-2611', 'PickedOrders_Quantity': '40', 'PickedOrders_UOM': 'EA', 'Calculated_ProductQR': 'JW-PT-88213', 'Part_NetWeight': '0.45'},
    {'PickedOrders_PartNum': 'JW-PT-40211', 'OrderDtl_LineDesc': 'Washer M10', 'PickedOrders_BinNum': 'DK2-STAGE', 'PickedOrders_LotNum': 'L-2640', 'PickedOrders_Quantity': '24', 'PickedOrders_UOM': 'EA', 'Calculated_ProductQR': 'JW-PT-40211', 'Part_NetWeight': '0.02'},
    {'PickedOrders_PartNum': 'JW-PT-50918', 'OrderDtl_LineDesc': 'Bracket, steel', 'PickedOrders_BinNum': 'DK2-STAGE', 'PickedOrders_LotNum': 'L-2598', 'PickedOrders_Quantity': '8', 'PickedOrders_UOM': 'EA', 'Calculated_ProductQR': 'JW-PT-50918', 'Part_NetWeight': '1.10'},
  ]);

  int? get _num => state.pack?.no ?? int.tryParse(state.id);
  String get _tag => 'PACK $_num';

  Future<void> _open(PackOpened e, Emitter<PackState> emit) async {
    final r = repo;
    emit(PackState(id: e.id, loading: r != null, done: state.done));
    if (r == null) return emit(PackState(id: e.id, pack: sample, assigned: [{'ShipHead_PackNum': sample.no, 'Customer_Name': 'Acme Motors'}], reasons: const ['Vehicle not clean', 'Wrong vehicle'], done: state.done));
    try {
      final n = int.tryParse(e.id);
      final pack = n == null ? null : await r.load(n);
      emit(PackState(id: e.id, pack: pack, assigned: await r.assigned(), reasons: e.checklist ? await r.reasons() : const [], done: state.done));
    } catch (x) {
      emit(PackState(id: e.id, error: friendly(x), done: state.done));
    }
  }

  void _scan(PackScanned e, Emitter<PackState> emit) {
    final c = e.code.trim().toUpperCase();
    final lines = state.pack?.lines ?? const [];
    final i = lines.indexWhere((l) => '${l['Calculated_ProductQR'] ?? ''}'.toUpperCase() == c || '${l['PickedOrders_PartNum'] ?? ''}'.toUpperCase() == c);
    if (i < 0) return emit(state.copyWith(error: '$c is not on this pack.'));
    emit(state.copyWith(selected: i, error: null, ship: {...state.ship, i: state.ship[i] ?? PackRepo.n(lines[i]['PickedOrders_Quantity']).round()}));
  }

  /// Runs [work] with busy on; a returned word becomes [PackState.done], a
  /// thrown or refused message becomes [PackState.error]. Reloads after.
  Future<void> _guard(Emitter<PackState> emit, Future<String?> Function() work) async {
    emit(state.copyWith(busy: true, error: null));
    try {
      final what = await work();
      final r = repo, n = _num;
      final fresh = r != null && n != null && state.pack != null ? await r.load(n) : state.pack;
      emit(PackState(id: state.id, pack: fresh, assigned: state.assigned, reasons: state.reasons, done: what == null ? state.done : PackDone(what, state.doneCount + 1)));
    } catch (x) {
      emit(state.copyWith(busy: false, error: x is String ? x : friendly(x)));
    }
  }

  /// Queues [p] and throws Epicor's refusal, if any, as the error to show.
  Future<void> _add(String label, Rec p) async {
    final q = queue!;
    final before = {for (final j in await q.jobsFor(_tag)) j.id};
    await q.add('pack', '$_tag · $label', p);
    final failed = (await q.jobsFor(_tag)).where((j) => !before.contains(j.id) && j.status == 'failed').firstOrNull;
    if (failed != null) throw failed.error ?? 'Epicor refused this.';
  }

  bool get _real => repo != null && queue != null && store != null;

  /// Queues one ShipDtl per line with a qty. False when nothing to save.
  Future<bool> _saveLines(Emitter<PackState> emit) async {
    final lines = state.pack?.lines ?? const [];
    final todo = [for (final MapEntry(:key, :value) in state.ship.entries) if (value > 0 && key < lines.length) (key, value)];
    if (todo.isEmpty) return false;
    if (!_real) return true;
    final e = store!.enrolment!;
    for (final (i, q) in todo) {
      await _add('line ${i + 1} · ${lines[i]['PickedOrders_PartNum']}', PackRepo.lineJob(lines[i], q, company: e.company, plant: e.plant));
      emit(state.copyWith(ship: {...state.ship}..remove(i))); // queued: never queue it twice
    }
    return true;
  }

  Future<String> _complete(Emitter<PackState> emit) async {
    final p = state.pack ?? (throw 'Open a pack first.');
    final saved = await _saveLines(emit);
    // Nothing new to save: ask Epicor (state may predate lines sent from the queue since).
    if (!saved && (_real ? (await repo!.load(p.no)).packed : p.packed).isEmpty) throw 'Pack at least one line first.';
    if (_real) {
      final waiting = (await queue!.jobsFor(_tag)).length;
      if (waiting > 0) throw '$waiting pack line${waiting == 1 ? ' is' : 's are'} still waiting to sync. Complete when ${waiting == 1 ? 'it is' : 'they are'} sent.';
      await _add('complete', PackRepo.completeJob(p.no));
    }
    return 'completed';
  }

  Future<String> _unpick(String bin) async {
    final i = state.selected ?? (throw 'Pick a line first.');
    final l = state.pack!.lines[i];
    final ship = state.ship[i] ?? 0;
    final rest = PackRepo.n(l['PickedOrders_Quantity']) - ship;
    if (rest <= 0) throw 'Nothing left to put back on this line.';
    if (bin.trim().isEmpty) throw 'Scan the drop bin.';
    if (_real) {
      if (ship > 0) await _add('line ${i + 1} · ${l['PickedOrders_PartNum']}', PackRepo.lineJob(l, ship, company: store!.enrolment!.company, plant: store!.enrolment!.plant));
      await _add('unpick ${i + 1} · ${l['PickedOrders_PartNum']}', PackRepo.unpickJob(l, rest, bin.trim().toUpperCase()));
    }
    return 'unpicked';
  }

  Future<String> _checklist(ChecklistSubmitted e) async {
    final f = e.fields;
    if (!PackRepo.temp(f['VS_FirstTemp_c'])) throw "First temperature can't be empty or 0.";
    if (!PackRepo.temp(f['VS_LastTemp_c'])) throw "Last temperature can't be empty or 0.";
    if ('${f['VS_DockNum_c'] ?? ''}'.trim().isEmpty) throw 'Enter the dock number.';
    if (e.gatePass.trim().isEmpty) throw 'Scan the gate pass.';
    if ((f['VS_VehicleAccept_c'] == true || f['VS_VehicleCancelled_c'] == true) && '${f['VS_VehicleRejectedReason_c'] ?? ''}'.isEmpty) throw 'Pick a reason.';
    if (_real) {
      var n = _num;
      if (n == null) {
        final make = createShipment ?? (throw 'This order has no shipment yet. Create it from Picked orders first.');
        n = await make(state.id);
      }
      final p = PackRepo.infoJob(n, {...f, 'VS_AssignedPerson_c': store!.shift!.user}, gatePass: e.gatePass.trim(), orderNum: state.pack?.orderNum ?? 0);
      await _add('checklist', p);
    }
    return 'info';
  }
}
