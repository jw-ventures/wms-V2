import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/scan.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/task_widgets.dart';

// ponytail: sample stock rows until Epicor PartBin / BAQ VS_StockStatus_NEW_V2 is wired (same BAQ the 3D page uses).
const _bins = [('C3-B-32-B', 'L-2611', 12, ''), ('C3-B-32-A', 'L-2611', 40, ''), ('C2-A-11-C', 'L-2640', 48, ''), ('C1-D-04-B', 'L-2598', 540, ''), ('DK2-STAGE', 'L-2655', 600, '')];

/// M20 · Part info: on hand / allocated / free, plus bins.
class PartInfoScreen extends StatelessWidget {
  const PartInfoScreen({super.key, this.code = 'JW-PT-88213'});
  final String code;

  @override
  Widget build(BuildContext context) => AppPage(
        top: const ListHeader('Part info', close: true),
        actions: [
          SecondaryButton('Stock status by bin', onPressed: () => context.push('/m/stock')),
          PrimaryButton('Move this stock', arrow: true, onPressed: () => context.push('/m/move?type=location')),
        ],
        children: [
          Text(code, style: T.value.copyWith(fontSize: 28)),
          Text('Hex bolt M10×40, zinc · EA', style: T.body),
          const SizedBox(height: 16),
          Board(
            top: const StatsRow([('1,240', 'on hand'), ('96', 'allocated'), ('1,144', 'free')]),
            columns: const ['Bin', 'Lot', 'Qty'],
            flex: const [2, 1, 1],
            rows: [for (final b in _bins) BoardLine(title: b.$1, cells: [b.$2, '${b.$3}'])],
          ),
        ],
      );
}

/// M21 · Stock status: bin or part search; status chips in paper, not signal.
class StockStatusScreen extends StatefulWidget {
  const StockStatusScreen({super.key, this.tab = false});
  final bool tab;
  @override
  State<StockStatusScreen> createState() => _StockStatusScreenState();
}

class _StockStatusScreenState extends State<StockStatusScreen> {
  final _q = TextEditingController(text: 'C3-B-32');
  String _filter = 'All · 6';
  static const _rows = [
    ('C3-B-32-A', 'JW-PT-88213', 40, ''),
    ('C3-B-32-B', 'JW-PT-88213', 12, 'COUNTING'),
    ('C3-B-32-C', 'JW-PT-40211', 18, ''),
    ('C3-B-32-D', 'JW-PT-50918', 6, ''),
    ('C3-B-32-E', 'JW-PT-11007', 0, ''),
    ('C3-B-32-F', 'JW-PT-70021', 25, 'QC HOLD'),
  ];

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows.where((r) => (r.$1.contains(_q.text.toUpperCase()) || r.$2.contains(_q.text.toUpperCase())) && switch (_filter) { 'Free · 4' => r.$4.isEmpty, 'On hold · 2' => r.$4.isNotEmpty, _ => true }).toList();
    return AppPage(
      top: ListHeader('Stock status', back: !widget.tab),
      children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: _q,
              onChanged: (_) => setState(() {}),
              textCapitalization: TextCapitalization.characters,
              style: T.monoSmall,
              decoration: InputDecoration(
                labelText: 'Bin or part',
                filled: true,
                fillColor: C.card,
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.ink, width: 1.5)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.ink, width: 2)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconSquare(Icons.qr_code_scanner, dark: true, size: 64, tooltip: 'Scan bin or part', onPressed: () async {
            final v = await scanWithCamera(context);
            if (v != null) setState(() => _q.text = v);
          }),
        ]),
        const SizedBox(height: 12),
        ChipChoice(options: const ['All · 6', 'Free · 4', 'On hold · 2'], selected: _filter, onSelected: (v) => setState(() => _filter = v)),
        const SizedBox(height: 12),
        Board(columns: const ['Bin', 'Part', 'Qty'], flex: const [2, 2, 1], rows: [
          for (final r in rows) BoardLine(title: r.$1, sub: r.$4.isEmpty ? null : r.$4, cells: [r.$2, '${r.$3}'], onTap: () => context.push('/m/part?code=${r.$2}')),
        ]),
      ],
    );
  }
}
