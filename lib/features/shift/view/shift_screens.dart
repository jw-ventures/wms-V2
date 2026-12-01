import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../auth/bloc/session_bloc.dart';
import '../../../core/session_store.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';

/// 28 · End shift
class EndShiftScreen extends StatelessWidget {
  const EndShiftScreen({super.key});

  String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final s = context.read<SessionStore>().shift!;
    // ponytail: counts and the unsynced warning are wired to zero until tasks and
    // the offline queue exist (phase 2).
    const pending = 0;
    return AppPage(
      top: const TopBar(),
      actions: [
        SecondaryButton('Stay logged in', onPressed: () => context.pop()),
        PrimaryButton('End shift and log out', onPressed: () => context.read<SessionBloc>().add(const ShiftEnded())),
      ],
      children: [
        const TitleBlock(title: 'End your shift?', body: "Here's what you did today."),
        const SizedBox(height: 20),
        StatusBoard(rows: [
          BoardRow('Shift', '${_hm(s.started)} – ${_hm(DateTime.now())}'),
          const BoardRow('Tasks', '0'),
          const BoardRow('Lines', '0'),
          const BoardRow('Exceptions', '0', highlight: true),
        ]),
        if (pending > 0) ...[
          const SizedBox(height: 12),
          const WarnBox(title: '$pending items waiting to sync', body: 'Stay on Wi-Fi for a moment. Nothing is lost.'),
        ],
      ],
    );
  }
}
