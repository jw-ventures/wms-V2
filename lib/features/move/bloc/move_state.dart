part of 'move_bloc.dart';

enum MoveTab { location, pallet, exbond }

class MoveState extends Equatable {
  const MoveState({
    this.tab = MoveTab.location,
    this.fromProduct = true,
    this.pallet,
    this.product,
    this.qty = 0,
    this.moves = const [],
    this.boes = const [],
    this.boe,
    this.bonded = const [],
    this.picked = const {},
    this.busy = false,
    this.error,
    this.note,
  });
  final MoveTab tab;
  final bool fromProduct;
  final Pallet? pallet; // location: the pallet to move · pallet→pallet: the source
  final StockLine? product; // product→pallet
  final num qty; // product→pallet qty
  final List<num> moves; // pallet→pallet qty per item
  final List<Boe> boes; // ex-bond search results
  final Boe? boe;
  final List<BondedPallet> bonded;
  final Set<String> picked;
  final bool busy;
  final String? error, note;

  /// First scan done: the next scan is where it goes.
  bool get hasSource => switch (tab) { MoveTab.location => pallet != null, MoveTab.pallet => fromProduct ? product != null : pallet != null, MoveTab.exbond => boe != null };

  static const _keep = Object();
  MoveState copyWith({
    MoveTab? tab,
    bool? fromProduct,
    Object? pallet = _keep,
    Object? product = _keep,
    num? qty,
    List<num>? moves,
    List<Boe>? boes,
    Object? boe = _keep,
    List<BondedPallet>? bonded,
    Set<String>? picked,
    bool? busy,
    Object? error = _keep,
    Object? note = _keep,
  }) =>
      MoveState(
        tab: tab ?? this.tab,
        fromProduct: fromProduct ?? this.fromProduct,
        pallet: identical(pallet, _keep) ? this.pallet : pallet as Pallet?,
        product: identical(product, _keep) ? this.product : product as StockLine?,
        qty: qty ?? this.qty,
        moves: moves ?? this.moves,
        boes: boes ?? this.boes,
        boe: identical(boe, _keep) ? this.boe : boe as Boe?,
        bonded: bonded ?? this.bonded,
        picked: picked ?? this.picked,
        busy: busy ?? this.busy,
        error: identical(error, _keep) ? this.error : error as String?,
        note: identical(note, _keep) ? this.note : note as String?,
      );

  @override
  List<Object?> get props => [tab, fromProduct, pallet, product, qty, moves, boes, boe, bonded, picked, busy, error, note];
}
