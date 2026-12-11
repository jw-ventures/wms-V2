import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/mock.dart';
import '../../../core/session_store.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../../auth/bloc/session_bloc.dart';

/// 28 · End shift. Also where the router sends the worker once the
/// 9-hour shift is over; then "Stay logged in" is gone.
class EndShiftScreen extends StatelessWidget {
  const EndShiftScreen({super.key});

  String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final s = context.read<SessionStore>().shift!;
    final repo = context.watch<MockRepo>();
    final over = context.select((SessionBloc b) => b.state.shiftOver);
    // The real offline queue, not the sample tasks (issue #8).
    final q = repo.queue;
    if (q == null) return _body(context, s, repo, over, repo.pending);
    return StreamBuilder<int>(stream: q.watchCount(), builder: (context, snap) => _body(context, s, repo, over, snap.data ?? 0));
  }

  Widget _body(BuildContext context, Shift s, MockRepo repo, bool over, int pending) {
    return AppPage(
      top: over ? null : const TopBar(),
      actions: [
        if (!over) SecondaryButton('Stay logged in', onPressed: () => context.pop()),
        if (pending > 0) SecondaryButton('Waiting to sync ($pending)', onPressed: () => context.push('/me/sync')),
        PrimaryButton('End shift and log out', onPressed: () => context.read<SessionBloc>().add(const ShiftEnded())),
      ],
      children: [
        TitleBlock(title: over ? 'Your shift has ended' : 'End your shift?', body: over ? 'Your 9 hours are up. Log out so the next person can start.' : "Here's what you did today."),
        const SizedBox(height: 20),
        StatusBoard(rows: [
          BoardRow('Shift', '${_hm(s.started)} – ${_hm(s.ends)}'),
          BoardRow('Tasks', '${repo.done.length}'),
          BoardRow('Lines', '${repo.linesToday}'),
        ]),
        if (pending > 0) ...[
          const SizedBox(height: 12),
          WarnBox(
              title: '$pending item${pending == 1 ? '' : 's'} not in Epicor yet',
              body: 'Stay on Wi-Fi until this reaches 0. If you end the shift now, they stay on this device and are only sent the next time you log in here.'),
        ],
      ],
    );
  }
}
