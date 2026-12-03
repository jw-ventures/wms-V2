import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/friendly_error.dart';
import '../../../core/queue.dart';
import '../data/picked_orders_repo.dart';

part 'picked_orders_event.dart';
part 'picked_orders_state.dart';

/// M03 picked orders: lists picked lines, makes a shipment from the chosen
/// ones (M16 uses [ShipmentRequested] too) and puts a line back (M04 unpick).
/// Until [PickedOrdersLoaded] succeeds, `rows` is null and screens show sample data.
class PickedOrdersBloc extends Bloc<PickedOrdersEvent, PickedOrdersState> {
  PickedOrdersBloc(this._repo, {this.queue}) : super(const PickedOrdersState()) {
    on<PickedOrdersLoaded>(_load, transformer: droppable());
    on<PickedLineToggled>(_toggle);
    on<ShipmentRequested>(_ship, transformer: droppable());
    on<UnpickRequested>(_unpick, transformer: sequential());
  }
  final PickedOrdersRepo _repo;
  final OfflineQueue? queue;

  Future<void> _load(PickedOrdersLoaded e, Emitter<PickedOrdersState> emit) async {
    emit(state.copyWith(loading: true, error: null));
    try {
      final rows = await _repo.rows();
      final ids = {for (final r in rows) '${r['SysRowID']}'};
      emit(state.copyWith(loading: false, rows: rows, selected: state.selected.intersection(ids)));
    } catch (x) {
      emit(state.copyWith(loading: false, error: friendly(x)));
    }
  }

  void _toggle(PickedLineToggled e, Emitter<PickedOrdersState> emit) {
    final s = {...state.selected};
    if (!s.remove(e.sysRowId)) s.add(e.sysRowId);
    emit(state.copyWith(selected: s));
  }

  /// Not queued: the shipment's PackNum is needed straight away for the
  /// checklist, and nothing is lost offline (the lines stay picked in Epicor).
  Future<void> _ship(ShipmentRequested e, Emitter<PickedOrdersState> emit) async {
    emit(state.copyWith(busy: true, error: null, warning: null, packNum: null));
    try {
      final pack = await _repo.createShipment(e.sysRowIds, goAhead: e.goAhead);
      emit(state.copyWith(busy: false, packNum: pack, selected: const {}, rows: state.rows?.where((r) => !e.sysRowIds.contains(r['SysRowID'])).toList()));
    } on ShipmentWarning catch (w) {
      emit(state.copyWith(busy: false, warning: w.message));
    } catch (x) {
      emit(state.copyWith(busy: false, error: friendly(x)));
    }
  }

  /// Saved to the offline queue first, then sent, like picks.
  Future<void> _unpick(UnpickRequested e, Emitter<PickedOrdersState> emit) async {
    final q = queue;
    final key = 'SO-${e.row['OrderNum']}/${e.row['OrderLine']}';
    emit(state.copyWith(busy: true, error: null));
    String? refused;
    var queued = false;
    if (q != null) {
      await q.add('unpick', '$key · unpick · ${e.row['PartNum']}', PickedOrdersRepo.unpickJob(e.row, e.toBin));
      final left = await q.jobsFor(key);
      refused = left.where((j) => j.status == 'failed').lastOrNull?.error;
      queued = left.isNotEmpty && refused == null;
    }
    emit(state.copyWith(
      busy: false,
      rows: refused == null ? state.rows?.where((r) => r['SysRowID'] != e.row['SysRowID']).toList() : state.rows,
      selected: {...state.selected}..remove('${e.row['SysRowID']}'),
      unpicked: Unpicked(key, refused, queued, (state.unpicked?.n ?? 0) + 1),
    ));
  }
}
