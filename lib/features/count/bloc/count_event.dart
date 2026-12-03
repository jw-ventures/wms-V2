part of 'count_bloc.dart';

sealed class CountEvent {
  const CountEvent();
}

/// Load this user's count (or audit) work orders from Epicor.
final class CountTasksRequested extends CountEvent {
  const CountTasksRequested();
}

/// Pick one work order from the list and load its lines.
final class CountTaskOpened extends CountEvent {
  const CountTaskOpened(this.id);
  final String id;
}

/// A scan in a bin: +1 on the matching line, or a new line for an unknown part.
final class CountScanned extends CountEvent {
  const CountScanned(this.bin, this.code);
  final String bin, code;
}

/// Count by hand: the total for one line.
final class CountSet extends CountEvent {
  const CountSet(this.key, this.qty);
  final String key;
  final int qty;
}

/// "Save count for this bin": queues every line counted in [bin].
final class BinSaved extends CountEvent {
  const BinSaved(this.bin);
  final String bin;
}

/// Auditor: a scan that isn't on the loaded lines (looked up on Epicor).
final class AuditLookedUp extends CountEvent {
  const AuditLookedUp(this.code);
  final String code;
}

/// Auditor: the verified quantity for one line.
final class AuditSaved extends CountEvent {
  const AuditSaved(this.key, this.qty);
  final String key;
  final int qty;
}

/// Count (or audit) of the whole work order is done.
final class CountFinished extends CountEvent {
  const CountFinished();
}
