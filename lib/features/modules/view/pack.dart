import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/scan.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../../../widgets/task_widgets.dart';
import 'outbound.dart' show ModuleHead;

/// M14 · Pack entry: scan a carton label to open it.
class PackEntryScreen extends StatelessWidget {
  const PackEntryScreen({super.key, this.id = 'DO-1042'});
  final String id;

  @override
  Widget build(BuildContext context) {
    void open(String c) => context.pushReplacement('/m/pack/$id/details');
    return ScanListener(
      onScan: open,
      child: AppPage(
        top: ModuleHead(kicker: 'Pack · Acme Motors', title: id),
        actions: [
          ScanButtons(onCamera: () async {
            final v = await scanWithCamera(context, prompt: 'Scan a carton label');
            if (v != null) open(v);
          }),
        ],
        children: [
          const TitleBlock(eyebrow: 'Step 1 · Open a carton', title: 'Scan a carton label', hindi: 'कार्टन लेबल स्कैन करें', body: 'Then scan each item as it goes in.'),
          const SizedBox(height: 16),
          const StatusBoard(rows: [
            BoardRow('Picked', '8 lines · 100 EA'),
            BoardRow('Packed', '0 EA'),
            BoardRow('Ship to', '[Ship-to code]'),
            BoardRow('Carton 1', 'SCAN LABEL', highlight: true),
          ]),
        ],
      ),
    );
  }
}

/// M15 · Pack details: cartons, units, kg; seal carton.
class PackDetailsScreen extends StatefulWidget {
  const PackDetailsScreen({super.key, this.id = 'DO-1042'});
  final String id;
  @override
  State<PackDetailsScreen> createState() => _PackDetailsScreenState();
}

class _PackDetailsScreenState extends State<PackDetailsScreen> {
  final _cartons = [('CTN-01', 40, 18.2, true), ('CTN-02', 24, 13.4, true), ('CTN-03', 8, 0.0, false)];

  @override
  Widget build(BuildContext context) {
    final units = _cartons.fold(0, (s, c) => s + c.$2);
    final kg = _cartons.fold(0.0, (s, c) => s + c.$3);
    final open = _cartons.where((c) => !c.$4).firstOrNull;
    return AppPage(
      top: ModuleHead(kicker: 'Packing', title: widget.id),
      actions: [
        PrimaryButton(open == null ? 'Shipment checklist' : 'Seal carton ${open.$1}', arrow: open == null, onPressed: () {
          if (open == null) {
            context.push('/m/pack/${widget.id}/checklist');
          } else {
            setState(() => _cartons[_cartons.indexOf(open)] = (open.$1, open.$2, 4.1, true));
          }
        }),
      ],
      children: [
        Board(
          top: StatsRow([('$units/100', 'EA packed'), ('${_cartons.length}', 'cartons'), (kg.toStringAsFixed(1), 'kg so far')]),
          columns: const ['Carton', 'EA', 'KG'],
          flex: const [3, 1, 1],
          rows: [for (final c in _cartons) BoardLine(title: c.$1, sub: c.$4 ? 'Sealed ✓' : 'Open · scanning', cells: ['${c.$2}', c.$4 ? c.$3.toStringAsFixed(1) : '–'], now: !c.$4)],
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: SecondaryButton('New carton', onPressed: () => setState(() => _cartons.add(('CTN-0${_cartons.length + 1}', 0, 0.0, false))))),
          const SizedBox(width: 8),
          Expanded(child: SecondaryButton('Enter weight', onPressed: () {})),
        ]),
      ],
    );
  }
}

/// M16 · Shipment checklist: 5 required ticks before dispatch.
class ShipmentChecklistScreen extends StatefulWidget {
  const ShipmentChecklistScreen({super.key, this.id = 'DO-1042'});
  final String id;
  @override
  State<ShipmentChecklistScreen> createState() => _ShipmentChecklistScreenState();
}

class _ShipmentChecklistScreenState extends State<ShipmentChecklistScreen> {
  // Placeholder items from the design; the real list is still to be confirmed.
  final _items = [
    ('Carton count matches', '3 cartons scanned onto vehicle', true, null),
    ('Labels on every carton', 'Checked by scan', true, null),
    ('Weight recorded', '31.6 kg total', true, null),
    ('Seal number', 'Scan or type the seal', false, 'Scan'),
    ('Photo of loaded vehicle', 'Doors open, cartons visible', false, 'Photo'),
  ];

  @override
  Widget build(BuildContext context) {
    final done = _items.where((i) => i.$3).length;
    return AppPage(
      top: ModuleHead(kicker: 'Before it leaves · dock 3', title: widget.id),
      actions: [
        Text('All five must be ticked to dispatch.', style: T.body.copyWith(fontSize: 13)),
        PrimaryButton('Complete · ready to dispatch', onPressed: done == _items.length ? () => context.go('/home') : null),
      ],
      children: [
        Row(children: [Expanded(child: Text('Shipment checklist', style: T.title.copyWith(fontSize: 24))), Text('$done/${_items.length}', style: T.monoSmall)]),
        const SizedBox(height: 12),
        PaperCard(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(children: [
            for (final (i, (t, s, ok, action)) in _items.indexed) ...[
              if (i > 0) const Divider(height: 1, color: C.line),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: ok,
                onChanged: (v) => setState(() => _items[i] = (t, s, v ?? false, action)),
                title: Text(t, style: T.strong),
                subtitle: Text(s, style: T.body.copyWith(fontSize: 12)),
                secondary: action == null || ok
                    ? null
                    : FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: C.ink, minimumSize: const Size(64, 48)),
                        onPressed: () => setState(() => _items[i] = (t, s, true, action)),
                        child: Text(action),
                      ),
              ),
            ],
          ]),
        ),
      ],
    );
  }
}
