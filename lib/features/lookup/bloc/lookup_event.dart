part of 'lookup_bloc.dart';

sealed class LookupEvent {
  const LookupEvent();
}

/// Look a code up. [by] null means a scan: work out what it is.
final class CodeLookedUp extends LookupEvent {
  const CodeLookedUp(this.code, [this.by]);
  final String code;
  final LookupKind? by;
}

sealed class StockEvent {
  const StockEvent();
}

/// Screen opened: load the warehouse and customer lists.
final class StockOpened extends StockEvent {
  const StockOpened();
}

/// Customer chosen: load that customer's parts ('' clears them).
final class StockCustomerPicked extends StockEvent {
  const StockCustomerPicked(this.customer);
  final String customer;
}

/// "Show stock" with the filters as typed; empty ones are ignored.
final class StockSearched extends StockEvent {
  const StockSearched({this.customer = '', this.part = '', this.warehouse = '', this.batch = ''});
  final String customer, part, warehouse, batch;
}
