import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/session_cubit.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import '../../widgets/status_board.dart';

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
        PrimaryButton('End shift and log out', onPressed: () => context.read<SessionCubit>().endShift()),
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

/// Stand-in for 17 · Home until phase 2. Lets testers lock and end the shift.
class HomePlaceholder extends StatelessWidget {
  const HomePlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.read<SessionStore>();
    final e = store.enrolment!;
    return AppPage(
      actions: [
        SecondaryButton('Lock now', onPressed: () => context.read<SessionCubit>().lock()),
        PrimaryButton('End shift', onPressed: () => context.push('/end-shift')),
      ],
      children: [
        Row(children: [const JwlMark(), const Spacer(), const OnlineChip()]),
        const SizedBox(height: 32),
        TitleBlock(eyebrow: 'Signed in', title: store.shift!.name, body: '${store.shift!.user} · ${e.company} · ${e.plantName.isEmpty ? e.plant : e.plantName}'),
        const SizedBox(height: 24),
        Text('Home, tasks and modules arrive in phase 2.', style: T.body),
      ],
    );
  }
}
