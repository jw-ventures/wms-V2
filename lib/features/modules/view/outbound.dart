import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/epicor/epicor_client.dart';
import '../../../core/mock.dart';
import '../../../core/scan.dart';
import '../../../core/theme.dart';
import '../../../widgets/bin_tiles.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/task_widgets.dart';
import '../../picked_orders/bloc/picked_orders_bloc.dart';
import '../../picking/bloc/group_pick_bloc.dart';
import '../../picking/data/picking_repo.dart' show toNum;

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

/// M02 · Group pick: scan an empty tote (drop bin) for each order first,
/// then pick every line in one route (task run); each line goes to its order's tote.
class GroupPickScreen extends StatefulWidget {
  const GroupPickScreen({super.key});
  @override
  State<GroupPickScreen> createState() => _GroupPickScreenState();
}

class _GroupPickScreenState extends State<GroupPickScreen> {
  @override
  void initState() {
    super.initState();
    if (context.read<EpicorClient>().signedIn) context.read<GroupPickBloc>().add(const GroupPicksLoaded());
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<MockRepo>().ofType(TaskType.groupPick).firstOrNull;
    final s = context.watch<GroupPickBloc>().state;
    if (t == null) {
      if (s.error != null) return AppPage(top: const ListHeader('Group pick'), children: [ErrorLine(s.error)]);
      return EmptyModule('Group pick', s.loading ? 'Loading group picks…' : 'No group picks waiting.');
    }
    final orders = {for (final l in t.lines) l.desc.split(' · ').first.replaceFirst('For ', '')}.toList();
    final totes = s.totes[t.id] ?? const {};
    final next = orders.where((o) => !totes.containsKey(o)).firstOrNull;
    void onScan(String c) {
      if (next != null) context.read<GroupPickBloc>().add(ToteScanned(t, next, c));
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
              BoardLine(kicker: String.fromCharCode(65 + i), title: o, cells: [totes[o] ?? (o == next ? 'SCAN' : '–')], now: o == next),
          ]),
          ErrorLine(s.error),
          const SizedBox(height: 12),
          Row(children: [const Icon(Icons.info_outline, size: 18), const SizedBox(width: 6), Expanded(child: Text('Next: ${t.lines.length} lines in one route through ${t.zone}. Each line says which tote.', style: T.body.copyWith(fontSize: 13)))]),
        ],
      ),
    );
  }
}

String _qty(Object? v) {
  final n = toNum(v);
  return n == n.roundToDouble() ? '${n.toInt()}' : '$n';
}

/// M03 · Picked orders: lines picked and waiting to ship. Tap lines to put
/// them on one shipment (M16), or pick one line to undo it (M04).
class PickedOrdersScreen extends StatefulWidget {
  const PickedOrdersScreen({super.key});
  @override
  State<PickedOrdersScreen> createState() => _PickedOrdersScreenState();
}

class _PickedOrdersScreenState extends State<PickedOrdersScreen> {
  late final bool _real = context.read<EpicorClient>().signedIn;

  static const _sample = [
    ('DO-1042', 'Acme Motors · 8 lines · 11:24', 'TO PACK'),
    ('DO-1051', 'Acme Motors · 3 lines · 10:58', 'TO PACK'),
    ('DO-1038', 'Nova Pumps · 12 lines · 10:12', 'PACKED'),
    ('DO-1033', 'Nova Pumps · 5 lines · 09:40', 'SHIPPED'),
    ('DO-1029', 'Acme Motors · 7 lines · 09:05', 'SHIPPED'),
  ];

  @override
  void initState() {
    super.initState();
    if (_real) context.read<PickedOrdersBloc>().add(const PickedOrdersLoaded());
  }

  /// Epicor asked before making the shipment: plain message, then go ahead or stop.
  Future<void> _confirm(BuildContext context, PickedOrdersState s) => showModalBottomSheet<void>(
        context: context,
        builder: (c) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Epicor asks first', style: T.strong.copyWith(fontSize: 18)),
            const SizedBox(height: 6),
            Text(s.warning!, style: T.body),
            const SizedBox(height: 20),
            PrimaryButton('Make the shipment', onPressed: () {
              Navigator.pop(c);
              context.read<PickedOrdersBloc>().add(ShipmentRequested(s.selected, goAhead: true));
            }),
            const SizedBox(height: 8),
            SecondaryButton('Not now', onPressed: () => Navigator.pop(c)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (!_real) {
      return AppPage(
        top: const ListHeader('Picked orders'),
        actions: [PrimaryButton('Pack DO-1042', arrow: true, onPressed: () => context.push('/m/pack/DO-1042'))],
        children: [
          Board(columns: const ['Order · customer', 'Status'], flex: const [3, 1], rows: [
            for (final (i, (id, sub, st)) in _sample.indexed)
              BoardLine(title: id, sub: sub, cells: [st], now: i == 0, onTap: st == 'TO PACK' ? () => context.push('/m/pack/$id') : st == 'PACKED' ? () => context.push('/m/unpick') : null),
          ]),
          const SizedBox(height: 8),
          Text('Tap an order to pack it, or to undo a pick.', style: T.body.copyWith(fontSize: 13)),
        ],
      );
    }
    return BlocConsumer<PickedOrdersBloc, PickedOrdersState>(
      listenWhen: (a, b) => (b.warning != null && a.warning != b.warning) || (b.packNum != null && a.packNum != b.packNum),
      listener: (context, s) {
        if (s.warning != null) {
          _confirm(context, s);
        } else {
          context.push('/m/pack/${s.packNum}/checklist');
        }
      },
      builder: (context, s) {
        final bloc = context.read<PickedOrdersBloc>();
        final rows = s.rows ?? const [];
        final n = s.selected.length;
        return AppPage(
          top: const ListHeader('Picked orders'),
          actions: [
            if (n == 1) SecondaryButton('Undo pick', onPressed: () => context.push('/m/unpick', extra: rows.firstWhere((r) => r['SysRowID'] == s.selected.first))),
            PrimaryButton(n == 0 ? 'Tap lines to ship' : 'Create shipment · $n ${n == 1 ? 'line' : 'lines'}', busy: s.busy, onPressed: n == 0 ? null : () => bloc.add(ShipmentRequested(s.selected))),
          ],
          children: [
            Board(columns: const ['Order · part', 'Qty'], flex: const [3, 1], rows: [
              for (final r in rows)
                BoardLine(
                  title: 'SO-${r['OrderNum']}/${r['OrderLine']}',
                  sub: '${r['CustNumName'] ?? ''} · ${r['PartNum']}',
                  cells: ['${s.selected.contains(r['SysRowID']) ? '✓ ' : ''}${_qty(r['Quantity'])} ${r['UOM'] ?? ''}'],
                  highlight: s.selected.contains(r['SysRowID']),
                  onTap: () => bloc.add(PickedLineToggled('${r['SysRowID']}')),
                ),
            ]),
            ErrorLine(s.error),
            const SizedBox(height: 8),
            Text(s.loading ? 'Loading picked lines…' : 'Tap lines to put them on one shipment. Pick one line to undo it.', style: T.body.copyWith(fontSize: 13)),
          ],
        );
      },
    );
  }
}

/// M04 · Unpick: put a picked line back in a bin. [row] is the PickedOrders
/// line from M03; without it (sample mode) the design sample shows.
class UnpickScreen extends StatefulWidget {
  const UnpickScreen({super.key, this.row});
  final Map<String, dynamic>? row;
  @override
  State<UnpickScreen> createState() => _UnpickScreenState();
}

class _UnpickScreenState extends State<UnpickScreen> {
  static const _sampleBin = 'C3-B-32-D';

  void _sampleScan(String c) {
    final m = ScaffoldMessenger.of(context);
    if (c.toUpperCase() != _sampleBin) {
      m.showSnackBar(const SnackBar(content: Text('Wrong bin. Put it back in $_sampleBin.')));
      return;
    }
    context.pop();
    m.showSnackBar(const SnackBar(content: Text('Put back. DO-1051 is "to pick" for 6 EA.')));
  }

  void _done(BuildContext context, Unpicked u) {
    if (u.refused != null) return; // shown under the bin
    final m = ScaffoldMessenger.of(context);
    context.pop();
    m.showSnackBar(SnackBar(content: Text(u.queued ? 'Saved on this device. It will sync when Wi-Fi is back.' : 'Put back. ${u.key} is "to pick" again.')));
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    if (r == null) {
      return ScanListener(
        onScan: _sampleScan,
        child: AppPage(
          top: const ModuleHead(kicker: 'Undo a pick · line 2', title: 'DO-1051', close: true),
          actions: [
            Text('Scan the bin to confirm. The order goes back to "to pick" for 6 EA.', style: T.body.copyWith(fontSize: 13)),
            ScanButtons(label: 'Scan bin to unpick', onCamera: () async {
              final v = await scanWithCamera(context, prompt: 'Scan $_sampleBin');
              if (v != null) _sampleScan(v);
            }),
          ],
          children: const [
            TitleBlock(title: 'Put it back', hindi: 'वापस रखें', body: '6 × JW-PT-50918 go back to'),
            SizedBox(height: 12),
            BinTiles(_sampleBin),
          ],
        ),
      );
    }
    final key = 'SO-${r['OrderNum']}/${r['OrderLine']}';
    final what = '${_qty(r['Quantity'])} ${r['UOM'] ?? ''}';
    return BlocConsumer<PickedOrdersBloc, PickedOrdersState>(
      listenWhen: (a, b) => b.unpicked != a.unpicked && b.unpicked?.key == key,
      listener: (context, s) => _done(context, s.unpicked!),
      builder: (context, s) {
        void scan(String c) {
          if (!s.busy) context.read<PickedOrdersBloc>().add(UnpickRequested(r, c));
        }

        final refused = s.unpicked?.key == key ? s.unpicked?.refused : null;
        return ScanListener(
          onScan: scan,
          child: AppPage(
            top: ModuleHead(kicker: 'Undo a pick · line ${r['OrderLine']}', title: key, close: true),
            actions: [
              Text('Put it in a bin, then scan that bin. The order goes back to "to pick" for $what.', style: T.body.copyWith(fontSize: 13)),
              s.busy
                  ? const PrimaryButton('Putting back…', busy: true, onPressed: null)
                  : ScanButtons(label: 'Scan bin to unpick', onCamera: () async {
                      final v = await scanWithCamera(context, prompt: 'Scan the bin you put it in');
                      if (v != null) scan(v);
                    }),
            ],
            children: [
              TitleBlock(title: 'Put it back', hindi: 'वापस रखें', body: '$what × ${r['PartNum']} · now in'),
              const SizedBox(height: 12),
              BinTiles('${r['BinNum'] ?? ''}'),
              ErrorLine(refused),
            ],
          ),
        );
      },
    );
  }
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
