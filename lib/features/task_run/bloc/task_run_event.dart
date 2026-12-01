part of 'task_run_bloc.dart';

sealed class TaskRunEvent {
  const TaskRunEvent();
}

/// Trigger, RFID or camera read.
final class ItemScanned extends TaskRunEvent {
  const ItemScanned(this.code);
  final String code;
}

/// "Use (bin)" on the wrong-bin error sheet.
final class SuggestedBinUsed extends TaskRunEvent {
  const SuggestedBinUsed(this.bin);
  final String bin;
}

final class ErrorDismissed extends TaskRunEvent {
  const ErrorDismissed();
}

final class QtyChanged extends TaskRunEvent {
  const QtyChanged(this.qty);
  final int qty;
}

final class QtyConfirmed extends TaskRunEvent {
  const QtyConfirmed();
}

final class LineSkipped extends TaskRunEvent {
  const LineSkipped();
}
