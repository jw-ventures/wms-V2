import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/epicor/epicor_client.dart';
import '../bloc/home_bloc.dart';
import '../../../core/mock.dart';
import '../../../core/scan.dart';
import '../../../core/session_store.dart';
import '../../../core/theme.dart';
import '../../../widgets/bin_tiles.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/task_widgets.dart';

BoardLine taskLine(BuildContext context, Task t, {bool now = false, String? status}) => BoardLine(
      kicker: '${t.type.label}${t.urgent ? ' · urgent' : ''}',
      title: t.id,
      cells: [t.zone, status ?? (now ? 'NOW' : t.due)],
      now: now,
      onTap: () => context.push('/task/${t.id}'),
    );

/// 17 · Home (worker): your board + start the NOW task. Shows 18 · tips once.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int? _tip;

  @override
  void initState() {
    super.initState();
    if (context.read<EpicorClient>().signedIn) context.read<HomeBloc>().add(const HomeRefreshed());
    final store = context.read<SessionStore>();
    final u = store.shift!.user;
    if (!store.prefs(u).tipsSeen) {
      _tip = 0;
      store.savePrefs(u, store.prefs(u).copyWith(tipsSeen: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<MockRepo>();
    final loadError = context.select((HomeBloc b) => b.state.error);
    final store = context.read<SessionStore>();
    final s = store.shift!, e = store.enrolment!;
    final next = repo.nextUp;
    final page = AppPage(
      top: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(children: [
          CircleAvatar(backgroundColor: C.ink, child: Text(s.name.isEmpty ? '?' : s.name.split(' ').map((w) => w.isEmpty ? '' : w[0]).take(2).join(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.name, style: T.strong),
              Text('${s.user} · ${e.plantName.isEmpty ? e.plant : e.plantName}', style: T.monoSmall.copyWith(fontSize: 12, fontWeight: FontWeight.w500)),
            ]),
          ),
          OnlineChip(online: repo.online),
        ]),
      ),
      actions: [if (next != null) PrimaryButton('Start ${next.id}', arrow: true, onPressed: () => context.push('/task/${next.id}'))],
      children: [
        if (loadError != null) ...[WarnBox(title: "Couldn't load your picks", body: loadError), const SizedBox(height: 12)],
        Board(
          top: StatsRow([('${repo.done.length}', 'done today'), ('${repo.open.length}', 'waiting'), ('${repo.pending}', 'to sync')]),
          columns: const ['Your board', 'Zone', 'Status'],
          rows: [for (final (i, t) in repo.open.take(4).indexed) taskLine(context, t, now: i == 0, status: i == 1 ? 'Next' : null)],
        ),
        if (next == null) ...[
          const SizedBox(height: 24),
          const TitleBlock(title: 'All done for now', body: 'New tasks appear here. Scan anything to start ad-hoc work.'),
        ],
      ],
    );
    if (_tip == null) return page;
    const tips = [
      ('Your next job is on top', 'The orange row is what to do now. Tap Start.'),
      ('Scan anything', 'The middle button scans bins, pallets and parts, even when they are not in your queue.'),
      ('Help is one tap away', 'Team has your supervisor. Every task screen has a call button.'),
    ];
    final (t, b) = tips[_tip!];
    return Stack(children: [
      page,
      Positioned.fill(
        child: ColoredBox(
          color: const Color(0xCC111111),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('TIP ${_tip! + 1} OF 3', style: T.eyebrow.copyWith(color: C.signal)),
                const SizedBox(height: 8),
                Text(t, style: T.title.copyWith(color: Colors.white, fontSize: 28)),
                const SizedBox(height: 8),
                Text(b, style: T.body.copyWith(color: Colors.white)),
                const SizedBox(height: 24),
                Row(children: [
                  TextButton(onPressed: () => setState(() => _tip = null), child: const Text('Skip', style: TextStyle(color: Colors.white))),
                  const Spacer(),
                  SizedBox(width: 160, child: PrimaryButton(_tip == 2 ? 'Got it' : 'Next', onPressed: () => setState(() => _tip = _tip == 2 ? null : _tip! + 1))),
                ]),
                const SizedBox(height: 80),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// 19 · Tasks queue
class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    if (context.read<EpicorClient>().signedIn) context.read<HomeBloc>().add(const HomeRefreshed());
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<MockRepo>();
    final zone = repo.tasks.where((t) => !t.posted && !t.queued).toList();
    final list = [repo.open, zone, repo.done][_tab];
    return AppPage(
      top: ListHeader('Tasks', back: false, trailing: IconSquare(Icons.add, tooltip: 'Start new work', onPressed: () => context.push('/new-work'))),
      children: [
        Board(
          top: BoardTabs(tabs: ['Mine · ${repo.open.length}', 'Zone · ${zone.length}', 'Done · ${repo.done.length}'], selected: _tab, onSelected: (i) => setState(() => _tab = i)),
          columns: const ['Task', 'Zone', 'Due'],
          rows: [
            for (final (i, t) in list.indexed)
              _tab == 2
                  ? BoardLine(kicker: t.type.label, title: t.id, cells: [t.zone, t.queued ? 'QUEUED' : 'POSTED'], highlight: t.queued)
                  : taskLine(context, t, now: _tab == 0 && i == 0, status: _tab == 0 && i == 1 ? 'NEXT' : t.due),
          ],
        ),
      ],
    );
  }
}

/// 20 · Start new work
class NewWorkScreen extends StatelessWidget {
  const NewWorkScreen({super.key});

  static const groups = [
    ('Inbound', [('Receive (GRN)', '/m/receiving'), ('Put away', '/m/putaway')]),
    ('Outbound', [('Pick order', '/m/picks'), ('Group pick', '/m/group-pick'), ('DO / Pack', '/m/pack'), ('Unpick', '/m/unpick')]),
    ('Inventory', [('Move location', '/m/move?type=location'), ('Move pallet', '/m/move?type=pallet'), ('Ex-bond transfer', '/m/move?type=exbond'), ('Cycle count', '/m/counts')]),
    ('Gate · Look up', [('Vehicle entry', '/m/gate'), ('Part info', '/m/part'), ('Stock status', '/m/stock')]),
  ];

  @override
  Widget build(BuildContext context) => AppPage(
        top: const ListHeader('Start new work'),
        children: [
          Material(
            color: C.ink,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => context.push('/scan'),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [const Icon(Icons.qr_code_scanner, color: C.signal), const SizedBox(width: 10), Expanded(child: Text('Quicker: just scan a bin, pallet or part.', style: T.strong.copyWith(color: Colors.white, fontSize: 14)))]),
              ),
            ),
          ),
          for (final (g, items) in groups) ...[
            const SizedBox(height: 16),
            Text(g.toUpperCase(), style: T.eyebrow),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.6,
              children: [
                for (final (label, path) in items)
                  Material(
                    color: C.card,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: C.muted, width: 1.5)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => context.push(path),
                      child: Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text(label, style: T.strong.copyWith(fontSize: 14)))),
                    ),
                  ),
              ],
            ),
          ],
        ],
      );
}

/// Scan tab: waits for trigger/RFID, or opens the camera.
class ScanScreen extends StatelessWidget {
  const ScanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void go(String c) => context.pushReplacement('/scan/result?code=${Uri.encodeComponent(c)}');
    return ScanListener(
      onScan: go,
      child: AppPage(
        top: const ListHeader('Scan anything', close: true),
        actions: [
          ScanButtons(onCamera: () async {
            final v = await scanWithCamera(context);
            if (v != null && context.mounted) go(v);
          }),
        ],
        children: [
          const TitleBlock(title: 'Press the trigger', hindi: 'ट्रिगर दबाएं', body: 'Bins, pallets, parts, task labels. The app works out what it is.'),
          const SizedBox(height: 24),
          const BinTiles('C3-B-32-B', max: 40),
          const SizedBox(height: 24),
          Text('TRY A SAMPLE', style: T.eyebrow),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in ['P-00412', 'JW-PT-88213', 'C3-B-32-B', 'DO-1042']) ActionChip(label: Text(c, style: T.monoSmall.copyWith(fontSize: 13)), onPressed: () => go(c)),
          ]),
        ],
      ),
    );
  }
}
