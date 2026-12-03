part of 'group_pick_bloc.dart';

sealed class GroupPickEvent {
  const GroupPickEvent();
}

/// Load (or reload) group picks from Epicor.
final class GroupPicksLoaded extends GroupPickEvent {
  const GroupPicksLoaded();
}

/// A tote (drop bin) was scanned for [order] ('SO-123') of [task].
final class ToteScanned extends GroupPickEvent {
  const ToteScanned(this.task, this.order, this.code);
  final Task task;
  final String order, code;
}
