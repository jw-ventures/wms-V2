import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/scan.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/fields.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../../../widgets/task_widgets.dart';
import '../bloc/move_bloc.dart';

/// M10 · Move stock: Location / Pallet / Ex-bond. Posts when the "to" is scanned.
class MoveStockScreen extends StatefulWidget {
  const MoveStockScreen({super.key, this.type = 'location'});
  final String type;
  @override
  State<MoveStockScreen> createState() => _MoveStockScreenState();
}

class _MoveStockScreenState extends State<MoveStockScreen> {
  static const _tabs = {MoveTab.location: 'Location', MoveTab.pallet: 'Pallet', MoveTab.exbond: 'Ex-bond'};
  final _boe = TextEditingController();

  @override
  void initState() {
    super.initState();
    context.read<MoveBloc>().add(MoveTabChanged(switch (widget.type) { 'pallet' => MoveTab.pallet, 'exbond' => MoveTab.exbond, _ => MoveTab.location }));
  }

  @override
  void dispose() {
    _boe.dispose();
    super.dispose();
  }

  String _prompt(MoveState s) => switch (s.tab) {
        MoveTab.location => s.pallet == null ? 'Scan the pallet' : 'Scan where it goes',
        MoveTab.pallet when s.fromProduct => s.product == null ? 'Scan the product' : 'Scan the pallet it goes on',
        MoveTab.pallet => s.pallet == null ? 'Scan the pallet to take from' : 'Scan the pallet it goes on',
        MoveTab.exbond => s.boe == null ? 'Find the BOE' : 'Scan where they go',
      };

  @override
  Widget build(BuildContext context) => BlocBuilder<MoveBloc, MoveState>(builder: (context, s) {
        final bloc = context.read<MoveBloc>();
        final prompt = _prompt(s);
        return ScanListener(
          onScan: (c) => bloc.add(MoveScanned(c)),
          child: AppPage(
            top: const ListHeader('Move stock'),
            actions: [
              if (s.tab == MoveTab.exbond && s.boe != null) SecondaryButton('Clear in place · ${s.picked.length}', onPressed: s.busy ? null : () => bloc.add(const ExBondInPlace())),
              if (s.busy)
                const PrimaryButton('Working', busy: true, onPressed: null)
              else
                ScanButtons(onCamera: () async {
                  final v = await scanWithCamera(context, prompt: prompt);
                  if (v != null) bloc.add(MoveScanned(v));
                }),
            ],
            children: [
              _Tabs(_tabs.values.toList(), _tabs[s.tab]!, (t) {
                _boe.clear();
                bloc.add(MoveTabChanged(_tabs.entries.firstWhere((e) => e.value == t).key));
              }),
              if (s.tab == MoveTab.pallet) ...[
                const SizedBox(height: 12),
                ChoiceRow(options: const ['Product → pallet', 'Pallet → pallet'], selected: s.fromProduct ? 'Product → pallet' : 'Pallet → pallet', onSelected: (o) => bloc.add(MoveModeChanged(o.startsWith('Product')))),
              ],
              const SizedBox(height: 20),
              TitleBlock(eyebrow: 'Step ${s.hasSource ? 2 : 1} of 2', title: prompt),
              const SizedBox(height: 16),
              ...switch (s.tab) {
                MoveTab.location => _location(s),
                MoveTab.pallet => s.fromProduct ? _product(s, bloc) : _palletItems(s, bloc),
                MoveTab.exbond => _exbond(s, bloc),
              },
              if (s.note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(children: [const Icon(Icons.check_circle, color: C.ok, size: 20), const SizedBox(width: 8), Expanded(child: Text(s.note!, style: T.body.copyWith(color: C.okText)))]),
                ),
              ErrorLine(s.error),
            ],
          ),
        );
      });

  List<Widget> _location(MoveState s) {
    final p = s.pallet;
    return [
      StatusBoard(rows: [
        BoardRow('Pallet', p?.pcid ?? 'SCAN', highlight: p == null),
        BoardRow('From', p == null ? '–' : '${p.whseType.isEmpty ? p.whse : p.whseType} · ${p.bin}'),
        BoardRow('Holds', p == null ? '–' : p.items.map((i) => '${i.part} ×${i.qty}').join(', ')),
        BoardRow('To', p == null ? '–' : 'SCAN BIN', highlight: p != null),
      ]),
      const SizedBox(height: 8),
      Text('Posts straight away when you scan the bin.', style: T.body.copyWith(fontSize: 13)),
    ];
  }

  List<Widget> _product(MoveState s, MoveBloc bloc) {
    final l = s.product;
    return [
      StatusBoard(rows: [
        BoardRow('Part', l?.part ?? 'SCAN', highlight: l == null),
        if (l != null) ...[BoardRow('From', '${l.whse} · ${l.bin}'), BoardRow('Lot', l.lot.isEmpty ? '–' : l.lot), BoardRow('On hand', '${l.onHand} ${l.dim}')],
        BoardRow('To pallet', l == null ? '–' : 'SCAN', highlight: l != null),
      ]),
      if (l != null) ...[
        const SizedBox(height: 16),
        // ponytail: whole units only (QtyStepper is int); fractional on-hand moves need a typed qty.
        QtyStepper(value: s.qty.floor(), uom: l.dim.isEmpty ? 'EA' : l.dim, max: l.onHand.floor(), onChanged: (q) => bloc.add(MoveQtyChanged(q))),
      ],
    ];
  }

  List<Widget> _palletItems(MoveState s, MoveBloc bloc) {
    final p = s.pallet;
    if (p == null) return [StatusBoard(rows: const [BoardRow('From pallet', 'SCAN', highlight: true), BoardRow('To pallet', '–')])];
    return [
      StatusBoard(rows: [BoardRow('From pallet', p.pcid), BoardRow('At', '${p.whse} · ${p.bin}'), const BoardRow('To pallet', 'SCAN', highlight: true)]),
      const SizedBox(height: 12),
      Text('Move all to merge, or less to split.', style: T.body.copyWith(fontSize: 13)),
      for (final (i, item) in p.items.indexed) ...[
        const SizedBox(height: 12),
        Text('${item.part}${item.lot.isEmpty ? '' : ' · Lot ${item.lot}'} · of ${item.qty}', style: T.monoSmall),
        const SizedBox(height: 6),
        QtyStepper(value: s.moves[i].floor(), uom: item.uom.isEmpty ? 'EA' : item.uom, max: item.qty.floor(), onChanged: (q) => bloc.add(MoveQtyChanged(q, index: i))),
      ],
    ];
  }

  List<Widget> _exbond(MoveState s, MoveBloc bloc) {
    final b = s.boe;
    if (b == null) {
      return [
        BoxField(label: 'In-bond BOE number', controller: _boe, hint: 'Type or scan', mono: true, onChanged: (t) => bloc.add(BoeSearched(t))),
        const SizedBox(height: 12),
        if (s.boes.isNotEmpty)
          Board(columns: const ['BOE · ex-bond doc', 'Qty left'], flex: const [3, 1], rows: [
            for (final x in s.boes) BoardLine(title: x.boe, sub: x.doc, cells: [x.any ? 'Any' : '${x.remaining}'], onTap: () => bloc.add(BoeChosen(x))),
          ]),
      ];
    }
    return [
      StatusBoard(rows: [BoardRow('Bill of entry', b.boe), BoardRow('Ex-bond doc', b.doc), BoardRow('Qty left', b.any ? 'No limit' : '${b.remaining}'), if (s.bonded.isNotEmpty) BoardRow('Supplier', s.bonded.first.vendor)]),
      const SizedBox(height: 12),
      Board(columns: const ['Pallet · part', 'Bin', 'Qty'], flex: const [3, 2, 1], rows: [
        for (final p in s.bonded)
          BoardLine(title: '${s.picked.contains(p.pcid) ? '✓ ' : ''}${p.pcid}', sub: '${p.part} · ${p.desc}', cells: [p.bin, '${p.qty}'], now: s.picked.contains(p.pcid), onTap: () => bloc.add(BondedToggled(p.pcid))),
      ]),
      const SizedBox(height: 8),
      Text('Tap pallets to pick them, then scan the bin, or clear them where they are.', style: T.body.copyWith(fontSize: 13)),
    ];
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs(this.tabs, this.selected, this.onTap);
  final List<String> tabs;
  final String selected;
  final ValueChanged<String> onTap;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.muted, width: 1.5)),
        child: Row(children: [
          for (final t in tabs)
            Expanded(
              child: Semantics(
                selected: t == selected,
                button: true,
                child: GestureDetector(
                  onTap: () => onTap(t),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: t == selected ? C.ink : null, borderRadius: BorderRadius.circular(10)),
                    child: Text(t, style: T.strong.copyWith(fontSize: 13, color: t == selected ? Colors.white : C.ink)),
                  ),
                ),
              ),
            ),
        ]),
      );
}
