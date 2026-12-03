import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/friendly_error.dart';
import '../../../core/mock.dart';
import '../data/picking_repo.dart';

part 'group_pick_event.dart';
part 'group_pick_state.dart';

/// M02 · Group pick: loads the user's group picks from Epicor and keeps the
/// tote scanned for each order. Lines are then picked in the task run and
/// posted by HomeBloc through the offline queue (see [PickingRepo.job]).
class GroupPickBloc extends Bloc<GroupPickEvent, GroupPickState> {
  GroupPickBloc(this._tasks, this._picking) : super(const GroupPickState()) {
    on<GroupPicksLoaded>(_load, transformer: droppable());
    on<ToteScanned>(_tote, transformer: sequential());
  }
  final MockRepo _tasks;
  final PickingRepo _picking;

  Future<void> _load(GroupPicksLoaded e, Emitter<GroupPickState> emit) async {
    emit(state.copyWith(loading: true, error: null));
    try {
      final real = await _picking.groupTasks();
      _tasks.tasks
        ..removeWhere((t) => t.type == TaskType.groupPick)
        ..insertAll(0, real);
      _tasks.changed();
      emit(state.copyWith(loading: false, totes: const {}));
    } catch (x) {
      emit(state.copyWith(loading: false, error: friendly(x)));
    }
  }

  /// Real group picks check the tote is a bin in Epicor first (v1 looked up
  /// the drop bin's warehouse). Offline, the tote is kept and checked at post.
  Future<void> _tote(ToteScanned e, Emitter<GroupPickState> emit) async {
    final code = e.code.trim().toUpperCase();
    final t = e.task;
    if (t is GroupTask) {
      try {
        await _picking.warehouse(code);
      } on EpicorError catch (x) {
        if (!x.offline) return emit(state.copyWith(error: x.message));
      }
      t.totes[e.order] = code;
    }
    emit(state.copyWith(error: null, totes: {
      ...state.totes,
      t.id: {...?state.totes[t.id], e.order: code},
    }));
  }
}
