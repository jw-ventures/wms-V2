import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/friendly_error.dart';
import '../data/lookup_repo.dart';

part 'lookup_event.dart';
part 'lookup_state.dart';

/// S21 Scan result and M20 Part info: one code in, its stock rows out.
/// Read-only, straight to Epicor; offline shows the plain error.
class LookupBloc extends Bloc<LookupEvent, LookupState> {
  LookupBloc(this._repo) : super(const LookupState()) {
    on<CodeLookedUp>(_lookup, transformer: restartable()); // a newer code wins
  }
  final LookupRepo _repo;

  Future<void> _lookup(CodeLookedUp e, Emitter<LookupState> emit) async {
    final code = e.code.trim().toUpperCase(); // v1 upper-cases every lookup
    if (code.isEmpty) return emit(const LookupState());
    emit(const LookupState(busy: true));
    try {
      final by = e.by;
      emit(LookupState(searched: true, result: by == null ? await _repo.resolve(code) : Lookup(by, code, await _repo.partInfo(by, code))));
    } catch (x) {
      emit(LookupState(searched: true, error: friendly(x)));
    }
  }
}

/// M21 Stock status: v1's customer / part / warehouse / batch filters.
class StockBloc extends Bloc<StockEvent, StockState> {
  StockBloc(this._repo) : super(const StockState()) {
    on<StockOpened>(_opened, transformer: droppable());
    on<StockCustomerPicked>(_customer, transformer: restartable());
    on<StockSearched>(_search, transformer: restartable());
  }
  final LookupRepo _repo;

  Future<void> _opened(StockOpened e, Emitter<StockState> emit) => _run(emit, () async {
        final r = await Future.wait<Object>([_repo.warehouses(), _repo.customers()]); // first error as-is, not wrapped
        return state.copyWith(warehouses: r[0] as List<(String, String)>, customers: r[1] as List<String>);
      });

  Future<void> _customer(StockCustomerPicked e, Emitter<StockState> emit) =>
      _run(emit, () async => state.copyWith(parts: e.customer.isEmpty ? const [] : await _repo.parts(e.customer)));

  Future<void> _search(StockSearched e, Emitter<StockState> emit) =>
      _run(emit, () async => state.copyWith(searched: true, rows: await _repo.stock(customer: e.customer, part: e.part, warehouse: e.warehouse, batch: e.batch)));

  Future<void> _run(Emitter<StockState> emit, Future<StockState> Function() load) async {
    emit(state.copyWith(busy: true));
    try {
      emit(await load());
    } catch (x) {
      emit(state.copyWith(error: friendly(x)));
    }
  }
}
