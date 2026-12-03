part of 'pack_bloc.dart';

sealed class PackEvent {
  const PackEvent();
}

/// Load pack [id] (Epicor pack number) and the user's assigned packs.
/// [checklist] also loads the vehicle reject / cancel reasons.
final class PackOpened extends PackEvent {
  const PackOpened(this.id, {this.checklist = false});
  final String id;
  final bool checklist;
}

/// Product QR or part number scanned on M15: selects that line, ship qty = picked qty.
final class PackScanned extends PackEvent {
  const PackScanned(this.code);
  final String code;
}

final class PackLineSelected extends PackEvent {
  const PackLineSelected(this.index);
  final int index;
}

/// Ship qty for the selected line.
final class PackQtyChanged extends PackEvent {
  const PackQtyChanged(this.qty);
  final int qty;
}

/// Save the ship lines (CustShip ShipDtls).
final class PackSaved extends PackEvent {
  const PackSaved();
}

/// Save lines, then legal number + ReadyToInvoice ("Complete DO").
final class PackCompleted extends PackEvent {
  const PackCompleted();
}

/// Put the not-shipped rest of the selected line back into [bin].
final class PackUnpicked extends PackEvent {
  const PackUnpicked(this.bin);
  final String bin;
}

/// M16: ShipHead checklist fields (PackRepo.checks keys, temps, dock, times, vehicle status).
final class ChecklistSubmitted extends PackEvent {
  const ChecklistSubmitted(this.fields, {required this.gatePass});
  final Map<String, dynamic> fields;
  final String gatePass;
}
