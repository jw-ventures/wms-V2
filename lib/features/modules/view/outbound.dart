import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/mock.dart';
import '../../../core/scan.dart';
import '../../../core/theme.dart';
import '../../../widgets/bin_tiles.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/task_widgets.dart';

/// M01 · Pick list: route order, the current line is the NOW row.
class PickListScreen extends StatelessWidget {
  const PickListScreen({super.key, this.id});
  final String? id;

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<MockRepo>();
    final picks = repo.ofType(TaskType.pick);
    final t = id == null ? picks.firstOrNull : repo.byId(id!);
    if (t == null) return const EmptyModule('Pick list', 'No picks waiting.');
    final cur = t.lines.indexWhere((l) => l.done == 0 && !l.skipped);
    return AppPage(
      top: ModuleHead(kicker: 'Pick · ${t.customer}', title: t.id, urgent: t.urgent),
      actions: [PrimaryButton(cur < 0 ? 'Review ${t.id}' : 'Continue · line ${cur + 1}', arrow: true, onPressed: () => context.push(cur < 0 ? '/task/${t.id}/review' : '/task/${t.id}'))],
      children: [
        Board(
          top: StatsRow([('${t.lines.where((l) => l.done > 0).length}/${t.lines.length}', 'lines done'), (t.zone, 'zone'), (t.due, 'due')]),
          columns: const ['#  Bin · route', 'Part', 'Qty'],
          flex: const [3, 3, 1],
          rows: [
            for (final (i, l) in t.lines.indexed)
              BoardLine(title: '${l.no}  ${l.bin}', cells: [l.part, l.done > 0 ? '${l.done} ✓' : '${l.asked}'], now: i == cur, onTap: () => context.push('/task/${t.id}')),
          ],
        ),
        if (picks.length > 1) ...[
          const SizedBox(height: 16),
          Text('OTHER PICKS', style: T.eyebrow),
          for (final p in picks.where((p) => p != t)) ListTile(contentPadding: EdgeInsets.zero, title: Text(p.id, style: T.monoSmall), subtitle: Text('${p.customer} · due ${p.due}'), onTap: () => context.pushReplacement('/m/picks?id=${p.id}')),
        ],
      ],
    );
  }
}

/// M02 · Group pick: scan an empty tote for each order first.
class GroupPickScreen extends StatefulWidget {
  const GroupPickScreen({super.key});
  @override
  State<GroupPickScreen> createState() => _GroupPickScreenState();
}

class _GroupPickScreenState extends State<GroupPickScreen> {
  final _totes = <String, String>{};

  @override
  Widget build(BuildContext context) {
    final t = context.watch<MockRepo>().ofType(TaskType.groupPick).firstOrNull;
    if (t == null) return const EmptyModule('Group pick', 'No group picks waiting.');
    final orders = {for (final l in t.lines) l.desc.split(' · ').first.replaceFirst('For ', ''): l}.keys.toList();
    final next = orders.where((o) => !_totes.containsKey(o)).firstOrNull;
    void onScan(String c) {
      if (next != null) setState(() => _totes[next] = c.toUpperCase());
    }

    return ScanListener(
      onScan: onScan,
      child: AppPage(
        top: ModuleHead(kicker: 'Group pick · ${orders.length} orders', title: t.id),
        actions: [
          next == null
              ? PrimaryButton('Start picking', arrow: true, onPressed: () => context.push('/task/${t.id}'))
              : ScanButtons(onCamera: () async {
                  final v = await scanWithCamera(context, prompt: 'Scan a tote for $next');
                  if (v != null) onScan(v);
                }),
        ],
        children: [
          TitleBlock(eyebrow: 'Step 1 of 2 · Totes', title: next == null ? 'Totes ready' : 'Scan a tote for ${String.fromCharCode(65 + orders.indexOf(next))}', body: 'One empty tote per order. Then pick along one route.'),
          const SizedBox(height: 16),
          Board(columns: const ['Order', 'Tote'], flex: const [3, 2], rows: [
            for (final (i, o) in orders.indexed)
              BoardLine(kicker: String.fromCharCode(65 + i), title: o, cells: [_totes[o] ?? (o == next ? 'SCAN' : '–')], now: o == next),
          ]),
          const SizedBox(height: 12),
          Row(children: [const Icon(Icons.info_outline, size: 18), const SizedBox(width: 6), Expanded(child: Text('Next: ${t.lines.length} lines in one route through ${t.zone}. Each line says which tote.', style: T.body.copyWith(fontSize: 13)))]),
        ],
      ),
    );
  }
}

/// M03 · Picked orders: to pack / packed / shipped.
class PickedOrdersScreen extends StatelessWidget {
  const PickedOrdersScreen({super.key});
  static const _orders = [
    ('DO-1042', 'Acme Motors · 8 lines · 11:24', 'TO PACK'),
    ('DO-1051', 'Acme Motors · 3 lines · 10:58', 'TO PACK'),
    ('DO-1038', 'Nova Pumps · 12 lines · 10:12', 'PACKED'),
    ('DO-1033', 'Nova Pumps · 5 lines · 09:40', 'SHIPPED'),
    ('DO-1029', 'Acme Motors · 7 lines · 09:05', 'SHIPPED'),
  ];

  @override
  Widget build(BuildContext context) => AppPage(
        top: const ListHeader('Picked orders'),
        actions: [PrimaryButton('Pack DO-1042', arrow: true, onPressed: () => context.push('/m/pack/DO-1042'))],
        children: [
          Board(columns: const ['Order · customer', 'Status'], flex: const [3, 1], rows: [
            for (final (i, (id, sub, st)) in _orders.indexed)
              BoardLine(title: id, sub: sub, cells: [st], now: i == 0, onTap: st == 'TO PACK' ? () => context.push('/m/pack/$id') : st == 'PACKED' ? () => context.push('/m/unpick') : null),
          ]),
          const SizedBox(height: 8),
          Text('Tap an order to pack it, or to undo a pick.', style: T.body.copyWith(fontSize: 13)),
        ],
      );
}

/// M04 · Unpick: put back to bin, with reason.
class UnpickScreen extends StatefulWidget {
  const UnpickScreen({super.key});
  @override
  State<UnpickScreen> createState() => _UnpickScreenState();
}

class _UnpickScreenState extends State<UnpickScreen> {
  String _why = 'Order changed';
  static const _bin = 'C3-B-32-D';

  void _done() {
    context.pop();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Put back. DO-1051 is "to pick" for 6 EA.')));
  }

  void _scan(String c) {
    if (c.toUpperCase() == _bin) return _done();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Wrong bin. Put it back in $_bin.')));
  }

  @override
  Widget build(BuildContext context) => ScanListener(
        onScan: _scan,
        child: AppPage(
          top: const ModuleHead(kicker: 'Undo a pick · line 2', title: 'DO-1051', close: true),
          actions: [
            Text('Scan the bin to confirm. The order goes back to "to pick" for 6 EA.', style: T.body.copyWith(fontSize: 13)),
            ScanButtons(label: 'Scan bin to unpick', onCamera: () async {
              final v = await scanWithCamera(context, prompt: 'Scan $_bin');
              if (v != null) _scan(v);
            }),
          ],
          children: [
            const TitleBlock(title: 'Put it back', hindi: 'वापस रखें', body: '6 × JW-PT-50918 go back to'),
            const SizedBox(height: 12),
            const BinTiles(_bin),
            const SizedBox(height: 24),
            ChipChoice(label: 'Why', options: const ['Order changed', 'Picked wrong part', 'Damaged', 'Other'], selected: _why, onSelected: (v) => setState(() => _why = v)),
          ],
        ),
      );
}

// ---------------------------------------------------------------- shared bits

class ModuleHead extends StatelessWidget {
  const ModuleHead({super.key, required this.kicker, required this.title, this.urgent = false, this.close = false});
  final String kicker, title;
  final bool urgent, close;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(children: [
          IconSquare(close ? Icons.close : Icons.chevron_left, tooltip: close ? 'Close' : 'Back', onPressed: () => context.pop()),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(kicker.toUpperCase(), style: T.eyebrow.copyWith(fontSize: 11)), Text(title, style: T.monoSmall.copyWith(fontSize: 18))])),
          if (urgent) const Tag('Urgent'),
        ]),
      );
}

class EmptyModule extends StatelessWidget {
  const EmptyModule(this.title, this.body, {super.key});
  final String title, body;
  @override
  Widget build(BuildContext context) => AppPage(top: ListHeader(title), children: [TitleBlock(title: 'All clear', body: body)]);
}