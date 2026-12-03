part of 'lookup_bloc.dart';

class LookupState extends Equatable {
  const LookupState({this.busy = false, this.searched = false, this.result, this.error});
  final bool busy, searched;
  final Lookup? result;
  final String? error;

  bool get notFound => searched && error == null && (result?.rows.isEmpty ?? true);

  @override
  List<Object?> get props => [busy, searched, result, error];
}

class StockState extends Equatable {
  const StockState({this.busy = false, this.searched = false, this.error, this.warehouses = const [], this.customers = const [], this.parts = const [], this.rows = const []});
  final bool busy, searched;
  final String? error;
  final List<(String, String)> warehouses, parts; // (code, description)
  final List<String> customers;
  final List<BinStock> rows;

  /// Every copy ends a load: busy and error reset unless given.
  StockState copyWith({bool busy = false, bool? searched, String? error, List<(String, String)>? warehouses, List<String>? customers, List<(String, String)>? parts, List<BinStock>? rows}) => StockState(
        busy: busy,
        searched: searched ?? this.searched,
        error: error,
        warehouses: warehouses ?? this.warehouses,
        customers: customers ?? this.customers,
        parts: parts ?? this.parts,
        rows: rows ?? this.rows,
      );

  @override
  List<Object?> get props => [busy, searched, error, warehouses, customers, parts, rows];
}
