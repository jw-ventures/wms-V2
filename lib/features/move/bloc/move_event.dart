part of 'move_bloc.dart';

sealed class MoveEvent {
  const MoveEvent();
}

/// Screen opened or tab tapped: start that tab fresh.
final class MoveTabChanged extends MoveEvent {
  const MoveTabChanged(this.tab);
  final MoveTab tab;
}

/// Pallet tab: product → pallet (true) or pallet → pallet (false).
final class MoveModeChanged extends MoveEvent {
  const MoveModeChanged(this.fromProduct);
  final bool fromProduct;
}

/// Trigger or camera read; what it means depends on the tab and step.
final class MoveScanned extends MoveEvent {
  const MoveScanned(this.code);
  final String code;
}

/// Qty to move: the product ([index] null) or one pallet item.
final class MoveQtyChanged extends MoveEvent {
  const MoveQtyChanged(this.qty, {this.index});
  final num qty;
  final int? index;
}

/// Ex-bond: BOE search text typed or scanned.
final class BoeSearched extends MoveEvent {
  const BoeSearched(this.text);
  final String text;
}

final class BoeChosen extends MoveEvent {
  const BoeChosen(this.boe);
  final Boe boe;
}

final class BondedToggled extends MoveEvent {
  const BondedToggled(this.pcid);
  final String pcid;
}

/// Ex-bond the picked pallets where they stand (v1 "Ex-bond all" kept each pallet's bin).
final class ExBondInPlace extends MoveEvent {
  const ExBondInPlace();
}
