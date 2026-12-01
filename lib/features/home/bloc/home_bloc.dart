import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/friendly_error.dart';
import '../../../core/mock.dart';
import '../../../core/queue.dart';
import '../../picking/data/picking_repo.dart';

part 'home_event.dart';
part 'home_state.dart';

/// Home and Tasks: loads the user's work and posts finished tasks.
/// Real picks come from Epicor; everything else is sample data until its
/// module is wired (see docs/epicor-api-map.md).
class HomeBloc extends Bloc<HomeEvent, HomeState> {
  HomeBloc(this._tasks, {this.picking, this.queue}) : super(const HomeState()) {
    on<HomeRefreshed>(_refresh, transformer: droppable());
    on<TaskPostRequested>(_post, transformer: sequential());
  }
  final MockRepo _tasks;
  final PickingRepo? picking;
  final OfflineQueue? queue;

  Future<void> _refresh(HomeRefreshed e, Emitter<HomeState> emit) async {
    final p = picking;
    if (p == null) return;
    emit(state.copyWith(loading: true));
    try {
      _tasks.replacePicks(await p.tasks());
      emit(state.copyWith(loading: false, error: null));
    } catch (x) {
      emit(state.copyWith(loading: false, error: friendly(x)));
    }
  }

  /// Real picks are saved to the offline queue first, then sent. A refusal
  /// from Epicor comes back as [PostResult.refused]; sample tasks just flip state.
  Future<void> _post(TaskPostRequested e, Emitter<HomeState> emit) async {
    final t = e.task;
    emit(state.copyWith(posting: t.id));
    String? refused;
    final q = queue;
    if (q == null || !t.lines.any((l) => l.rowId != null)) {
      _tasks.online ? t.posted = true : t.queued = true;
    } else {
      for (final l in t.lines.where((l) => !l.skipped && l.done > 0)) {
        await q.add('pick', '${t.id} · line ${l.no} · ${l.part}', PickingRepo.job(t, l));
      }
      final left = await q.jobsFor(t.id);
      refused = left.where((j) => j.status == 'failed').firstOrNull?.error;
      t.queued = left.isNotEmpty;
      t.posted = left.isEmpty;
    }
    _tasks.changed();
    emit(state.copyWith(posting: null, lastPost: PostResult(t.id, refused, state.postCount + 1)));
  }
}
