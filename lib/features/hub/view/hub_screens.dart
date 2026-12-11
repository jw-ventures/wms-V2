import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/mock.dart';
import '../../../core/session_store.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/fields.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../../../widgets/task_widgets.dart';

// ponytail: all numbers here are sample data; live map, devices and KPIs need the
// new backend (positions, heartbeats) named as an open question in requirements.

/// H01 · Shift Hub (supervisor home)
class HubScreen extends StatelessWidget {
  const HubScreen({super.key});

  @override
  Widget build(BuildContext context) => context.watch<MockRepo>().samples ? _build(context) : const EmptyFeature('Shift Hub', back: false);

  Widget _build(BuildContext context) {
    final e = context.read<SessionStore>().enrolment!;
    final needs = [
      ('${MockRepo.approvals.length}', 'Approvals waiting', 'Short pick DO-1042 · damaged ASN-5521', '/hub/approvals', true),
      ('1', 'Unassigned urgent task', 'DO-1050 due 12:00', '/hub/assign', false),
      ('1', 'Missed call', 'Imran A. · Dock 2', '/thread/Imran%20A.', false),
      ('1', 'Device flagged', 'JWL-77B3 outside the site', '/hub/devices', false),
    ];
    return AppPage(
      top: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('[SHIFT A] · ${e.plantName.isEmpty ? e.plant : e.plantName}'.toUpperCase(), style: T.eyebrow), Text('Shift Hub', style: T.title.copyWith(fontSize: 24))])),
          IconSquare(Icons.campaign_outlined, tooltip: 'Broadcast', onPressed: () => context.push('/broadcast')),
        ]),
      ),
      actions: [PrimaryButton('Review ${MockRepo.approvals.length} approvals', arrow: true, onPressed: () => context.push('/hub/approvals'))],
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(padding: EdgeInsets.all(4), child: StatsRow([('86/120', 'tasks done'), ('14', 'on shift'), ('99.2%', 'accuracy')])),
            const SizedBox(height: 12),
            Text('  NEEDS YOU', style: T.eyebrow.copyWith(color: C.boardLabel, fontSize: 11)),
            const SizedBox(height: 6),
            for (final (n, t, s, path, now) in needs)
              Material(
                color: now ? C.signal : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => context.push(path),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: now ? null : const BoxDecoration(border: Border(top: BorderSide(color: C.boardLine))),
                    child: Row(children: [
                      Text(n, style: T.value.copyWith(color: now ? C.ink : Colors.white)),
                      const SizedBox(width: 14),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: T.strong.copyWith(color: now ? C.ink : Colors.white)), Text(s, style: T.body.copyWith(fontSize: 12, color: now ? C.ink : C.boardLabel))])),
                      Icon(Icons.chevron_right, color: now ? C.ink : Colors.white),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: TileButton('Live map', Icons.map_outlined, onPressed: () => context.push('/hub/map'))),
          const SizedBox(width: 8),
          Expanded(child: TileButton('Devices', Icons.phone_android, onPressed: () => context.push('/hub/devices'))),
        ]),
      ],
    );
  }
}

/// H02 · Live map: zone tiles by Wi-Fi with a selected-zone sheet.
class LiveMapScreen extends StatefulWidget {
  const LiveMapScreen({super.key});
  @override
  State<LiveMapScreen> createState() => _LiveMapScreenState();
}

class _LiveMapScreenState extends State<LiveMapScreen> {
  static const _zones = [('Dock 1', 1), ('Dock 2', 3), ('Dock 3', 2), ('C1', 2), ('C2', 1), ('C3', 4), ('Staging', 1), ('Gate', 1)];
  String _sel = 'C3';

  @override
  Widget build(BuildContext context) => context.watch<MockRepo>().samples ? _build(context) : const EmptyFeature('Live map');

  Widget _build(BuildContext context) {
    final people = MockRepo.team.where((p) => p.zone.contains(_sel) || (_sel == 'C3' && !p.supervisor && p.zone.startsWith('C'))).toList();
    return AppPage(
      top: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(children: [
          IconSquare(Icons.chevron_left, tooltip: 'Back', onPressed: () => context.pop()),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('BY WI-FI ZONE · 30 S AGO', style: T.eyebrow.copyWith(fontSize: 11)), Text('Live map', style: T.title.copyWith(fontSize: 24))])),
        ]),
      ),
      children: [
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.1,
          children: [
            for (final (z, n) in _zones)
              Semantics(
                selected: z == _sel,
                button: true,
                label: '$z, $n people${z == 'Gate' ? ', 1 alert' : ''}',
                child: GestureDetector(
                  onTap: () => setState(() => _sel = z),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: z == _sel ? C.ink : z == 'Gate' ? C.warnBg : C.card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: z == _sel ? C.signal : z == 'Gate' ? C.warnLine : C.muted, width: 1.5),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text(z.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.eyebrow.copyWith(fontSize: 11, color: z == _sel ? C.boardLabel : C.label)),
                      Text('$n', style: T.value.copyWith(fontSize: 20, color: z == _sel ? Colors.white : C.ink)),
                      if (z == 'Gate') Text('1 alert', maxLines: 1, style: T.body.copyWith(fontSize: 11)),
                    ]),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
          child: Column(children: [
            Row(children: [Expanded(child: Text('Zone $_sel · ${people.length} people', style: T.strong.copyWith(color: Colors.white))), Text('3 tasks open', style: T.body.copyWith(color: C.boardLabel, fontSize: 12))]),
            for (final p in people)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(children: [
                  CircleAvatar(radius: 18, backgroundColor: const Color(0xFF2A2A2A), child: Text(p.initials, style: const TextStyle(color: Colors.white, fontSize: 11))),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(p.name, style: T.strong.copyWith(color: Colors.white, fontSize: 14)), Text('${p.role} · ${p.status}', style: T.body.copyWith(color: C.boardLabel, fontSize: 12))])),
                  FilledButton(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2A2A2A), minimumSize: const Size(56, 48), padding: const EdgeInsets.symmetric(horizontal: 10)), onPressed: () => context.push('/hub/assign'), child: const Text('Assign')),
                  const SizedBox(width: 6),
                  IconSquare(Icons.call_outlined, size: 48, tooltip: 'Call ${p.name}', onPressed: () => context.push('/call/out')),
                ]),
              ),
          ]),
        ),
      ],
    );
  }
}

/// H03 · Approvals
class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key});
  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  int _i = 0;

  void _next(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    if (_i + 1 >= MockRepo.approvals.length) return context.pop();
    setState(() => _i++);
  }

  @override
  Widget build(BuildContext context) => context.watch<MockRepo>().samples ? _build(context) : const EmptyFeature('Approvals');

  Widget _build(BuildContext context) {
    final a = MockRepo.approvals[_i];
    final nextA = _i + 1 < MockRepo.approvals.length ? MockRepo.approvals[_i + 1] : null;
    return AppPage(
      top: ListHeader('Approvals', trailing: Text('${_i + 1} of ${MockRepo.approvals.length}', style: T.monoSmall)),
      actions: [
        Row(children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56), foregroundColor: C.danger, side: const BorderSide(color: C.danger, width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              onPressed: () => _next('Rejected. ${a.who} is told.'),
              child: const Text('Reject'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: SecondaryButton('Call', onPressed: () => context.push('/call/out'))),
        ]),
        PrimaryButton('Approve ${a.what.toLowerCase()}', onPressed: () => _next('Approved. ${a.who} can carry on.')),
      ],
      children: [
        StatusBoard(
          title: '${a.what} · ${a.time} ago',
          tag: const Tag('Urgent order'),
          rows: [BoardRow('Order', a.task), BoardRow('Part', a.part), BoardRow('Reason', '${a.what} · ${a.qty} EA'), BoardRow('By', a.who)],
          footer: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              for (final p in ['[Photo 1]', '[Photo 2]']) ...[Expanded(child: Container(height: 96, alignment: Alignment.center, decoration: BoxDecoration(color: const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(12)), child: Text(p, style: T.body.copyWith(color: C.boardLabel)))), const SizedBox(width: 8)],
            ]),
          ),
        ),
        if (nextA != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Next: ${nextA.what.toLowerCase()} on ${nextA.task}.', style: T.body.copyWith(fontSize: 13))),
      ],
    );
  }
}

/// H04 · Assign task (nearest free first)
class AssignScreen extends StatefulWidget {
  const AssignScreen({super.key});
  @override
  State<AssignScreen> createState() => _AssignScreenState();
}

class _AssignScreenState extends State<AssignScreen> {
  int _sel = 0;
  bool _top = true;
  static const _people = [('Meena J.', 'Free · in C1 now', 'C1', 'Free'), ('Ravi K.', 'Finishing PA-2240', 'C1', '1 task'), ('Arjun P.', 'Free · 1 zone away', 'C3', 'Free'), ('Imran A.', 'Picking DO-1042', 'C3', '2 tasks')];

  @override
  Widget build(BuildContext context) => context.watch<MockRepo>().samples ? _build(context) : const EmptyFeature('Assign task');

  Widget _build(BuildContext context) => AppPage(
        top: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(children: [
            IconSquare(Icons.chevron_left, tooltip: 'Back', onPressed: () => context.pop()),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('ASSIGN · URGENT · DUE 12:00', style: T.eyebrow.copyWith(fontSize: 11)), Text('DO-1050 · Pick', style: T.monoSmall.copyWith(fontSize: 18))])),
          ]),
        ),
        actions: [
          PrimaryButton('Assign to ${_people[_sel].$1}', onPressed: () {
            context.pop();
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('DO-1050 assigned to ${_people[_sel].$1}.')));
          }),
        ],
        children: [
          Text('6 lines in Zone C1. Nearest free people first.', style: T.body),
          const SizedBox(height: 12),
          Board(columns: const ['Person', 'Zone', 'Load'], rows: [
            for (final (i, p) in _people.indexed) BoardLine(title: p.$1, sub: p.$2, cells: [p.$3, p.$4], now: i == _sel, onTap: () => setState(() => _sel = i)),
          ]),
          const SizedBox(height: 8),
          PaperCard(
            padding: EdgeInsets.zero,
            child: CheckboxListTile(value: _top, onChanged: (v) => setState(() => _top = v ?? true), controlAffinity: ListTileControlAffinity.leading, title: const Text('Put it on top of their board', style: T.strong)),
          ),
        ],
      );
}

/// H05 · Devices
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});
  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  String _f = 'Needs a look · 3';

  @override
  Widget build(BuildContext context) => context.watch<MockRepo>().samples ? _build(context) : const EmptyFeature('Devices');

  Widget _build(BuildContext context) {
    final list = MockRepo.devices.where((d) => switch (_f) { 'Needs a look · 3' => d.flag != null, 'Spare · 1' => d.user == '—', _ => true }).toList();
    final first = list.firstOrNull;
    return AppPage(
      top: const ListHeader('Devices'),
      actions: [
        if (first != null) ...[
          SecondaryButton('Call ${first.user == '—' ? 'supervisor' : first.user} about ${first.id}', onPressed: () => context.push('/call/out')),
          PrimaryButton('Find ${first.id}', arrow: true, onPressed: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${first.id} is ringing. Last seen ${first.zone}.')))),
        ],
      ],
      children: [
        ChipChoice(options: ['All · ${MockRepo.devices.length}', 'Needs a look · 3', 'Spare · 1'], selected: _f, onSelected: (v) => setState(() => _f = v)),
        const SizedBox(height: 12),
        Board(columns: const ['Device · issue', 'Batt', 'Seen'], rows: [
          for (final d in list) BoardLine(title: '${d.id} · ${d.user}', sub: d.flag ?? '${d.model} · ${d.zone}', cells: ['${d.battery}%', d.lastSeen], now: d == first && d.flag != null),
        ]),
        const SizedBox(height: 8),
        Text("App and web use is managed in the company's device manager, not here.", style: T.body.copyWith(fontSize: 13)),
      ],
    );
  }
}

/// H06 · Manager KPIs (read-only)
class KpiScreen extends StatefulWidget {
  const KpiScreen({super.key});
  @override
  State<KpiScreen> createState() => _KpiScreenState();
}

class _KpiScreenState extends State<KpiScreen> {
  String _range = 'Today';
  static const _bars = [('06', 140), ('07', 210), ('08', 260), ('09', 240), ('10', 280), ('11', 154)];

  @override
  Widget build(BuildContext context) => context.watch<MockRepo>().samples ? _build(context) : const EmptyFeature('KPIs', back: false);

  Widget _build(BuildContext context) {
    final e = context.read<SessionStore>().enrolment!;
    return AppPage(
      top: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${e.plantName.isEmpty ? e.plant : e.plantName} · READ ONLY'.toUpperCase(), style: T.eyebrow), Text(_range, style: T.title.copyWith(fontSize: 24))]),
      ),
      children: [
        ChoiceRow(options: const ['Today', 'Week', 'Month'], selected: _range, onSelected: (v) => setState(() => _range = v)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const StatsRow([('1,284', 'lines moved'), ('99.2%', 'pick accuracy')]),
            const SizedBox(height: 12),
            const StatsRow([('7', 'exceptions'), ('3.8 min', 'avg help time')]),
            const SizedBox(height: 16),
            Text('LINES PER HOUR', style: T.eyebrow.copyWith(color: C.boardLabel, fontSize: 11)),
            const SizedBox(height: 8),
            Semantics(
              label: 'Lines per hour: ${_bars.map((b) => '${b.$1}:00 ${b.$2}').join(', ')}',
              excludeSemantics: true,
              child: SizedBox(
                height: 140,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final (i, (h, v)) in _bars.indexed)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                          Text('$v', style: T.monoSmall.copyWith(fontSize: 10, color: i == _bars.length - 1 ? C.signal : Colors.white)),
                          const SizedBox(height: 2),
                          Container(height: v / 3, color: i == _bars.length - 1 ? C.signal : C.paper),
                          const SizedBox(height: 4),
                          Text(h, style: T.monoSmall.copyWith(fontSize: 10, color: C.boardLabel)),
                        ]),
                      ),
                    ),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text('Sample numbers for layout. The 11:00 hour is still running.', style: T.body.copyWith(fontSize: 13)),
      ],
    );
  }
}
