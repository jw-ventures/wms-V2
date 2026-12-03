part of 'picked_orders_bloc.dart';

sealed class PickedOrdersEvent {
  const PickedOrdersEvent();
}

/// Load (or reload) picked lines from Epicor.
final class PickedOrdersLoaded extends PickedOrdersEvent {
  const PickedOrdersLoaded();
}

/// Tap on a picked line: add it to, or take it out of, the next shipment.
final class PickedLineToggled extends PickedOrdersEvent {
  const PickedLineToggled(this.sysRowId);
  final String sysRowId;
}

/// Make one shipment from these picked lines (PickedOrders SysRowIDs).
/// Send again with [goAhead] after the person accepts Epicor's warning.
final class ShipmentRequested extends PickedOrdersEvent {
  const ShipmentRequested(this.sysRowIds, {this.goAhead = false});
  final Set<String> sysRowIds;
  final bool goAhead;
}

/// Put one picked line ([row] from GetRows) back in [toBin].
final class UnpickRequested extends PickedOrdersEvent {
  const UnpickRequested(this.row, this.toBin);
  final Map<String, dynamic> row;
  final String toBin;
}
