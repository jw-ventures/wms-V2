import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/media.dart';
import '../../../core/mock.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/task_widgets.dart';
import 'outbound.dart' show ModuleHead;

/// M05 · Receiving: ASNs by dock; the one at the dock is the NOW row.
class ReceivingScreen extends StatelessWidget {
  const ReceivingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final asns = context.watch<MockRepo>().ofType(TaskType.receive);
    final here = asns.firstOrNull;
    return AppPage(
      top: const ListHeader('Receiving'),
      actions: [if (here != null) PrimaryButton('Receive ${here.id}', arrow: true, onPressed: () => context.push('/m/asn/${here.id}'))],
      children: [
        Board(
          top: StatsRow([('${here == null ? 0 : 1}', 'at the dock'), ('${asns.length}', 'coming today'), ('2', 'received')]),
          columns: const ['ASN · supplier', 'Dock', 'ETA'],
          rows: [
            for (final (i, a) in asns.indexed)
              BoardLine(title: a.id, sub: '${a.customer} · ${a.lines.length} lines', cells: [a.zone, i == 0 ? 'HERE' : a.due], now: i == 0, onTap: () => context.push('/m/asn/${a.id}')),
            const BoardLine(title: 'ASN-5512', sub: 'SUP-0457 · 9 lines', cells: ['DK1', 'DONE ✓']),
          ],
        ),
      ],
    );
  }
}

/// M06 · ASN detail / GRN lines (M07 photos and M08 additional info hang off it).
class AsnDetailScreen extends StatelessWidget {
  const AsnDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final t = context.watch<MockRepo>().byId(id);
    final cur = t.lines.indexWhere((l) => l.done == 0);
    return AppPage(
      top: ModuleHead(kicker: 'Receive · dock ${t.zone.replaceAll('DK', '')}', title: t.id),
      actions: [
        Row(children: [
          Expanded(child: SecondaryButton('Photos · 0', onPressed: () => context.push('/m/asn/$id/info'))),
          const SizedBox(width: 8),
          Expanded(child: SecondaryButton('Report', onPressed: () => context.push('/task/${t.id}/report', extra: t.lines[cur < 0 ? 0 : cur]))),
        ]),
        PrimaryButton(cur < 0 ? 'Review and post' : 'Scan next item', icon: cur < 0 ? null : Icons.qr_code_scanner, onPressed: () => context.push(cur < 0 ? '/task/${t.id}/review' : '/task/${t.id}')),
      ],
      children: [
        Board(
          top: Column(children: [
            for (final (k, v) in [('Supplier', t.customer), ('Vehicle', '[Vehicle no.]'), ('Progress', '${t.lines.where((l) => l.done > 0).length}/${t.lines.length} lines')])
              Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [Text(k.toUpperCase(), style: T.eyebrow.copyWith(color: C.boardLabel, fontSize: 11)), const SizedBox(width: 12), Expanded(child: Text(v, textAlign: TextAlign.end, overflow: TextOverflow.ellipsis, style: T.monoSmall.copyWith(color: Colors.white)))])),
          ]),
          columns: const ['Part', 'Exp', 'Got'],
          rows: [
            for (final (i, l) in t.lines.indexed)
              BoardLine(title: l.part, sub: l.desc, cells: ['${l.asked}', l.done == 0 ? '0' : '${l.done}${l.done == l.asked ? ' ✓' : ' !'}'], now: i == cur, highlight: l.done > 0 && l.done != l.asked),
          ],
        ),
      ],
    );
  }
}

/// M07/M08 · Photos and additional info for an ASN.
class AsnInfoScreen extends StatefulWidget {
  const AsnInfoScreen({super.key, required this.id});
  final String id;
  @override
  State<AsnInfoScreen> createState() => _AsnInfoScreenState();
}

class _AsnInfoScreenState extends State<AsnInfoScreen> {
  int _photos = 0;

  Future<void> _snap() async {
    if (await captureProof() != null) setState(() => _photos++);
  }
  final _seal = TextEditingController(), _note = TextEditingController();

  @override
  void dispose() {
    _seal.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppPage(
        top: ModuleHead(kicker: 'Photos and info', title: widget.id, close: true),
        actions: [PrimaryButton('Save', onPressed: () => context.pop())],
        children: [
          const Text('PHOTOS', style: T.eyebrow),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TileButton('Truck', Icons.local_shipping_outlined, onPressed: _snap)),
            const SizedBox(width: 8),
            Expanded(child: TileButton('Seal', Icons.lock_outline, onPressed: _snap)),
            const SizedBox(width: 8),
            Expanded(child: TileButton('Goods', Icons.inventory_2_outlined, onPressed: _snap)),
          ]),
          const SizedBox(height: 8),
          Text('$_photos photo${_photos == 1 ? '' : 's'} added', style: T.body.copyWith(fontSize: 13)),
          const SizedBox(height: 20),
          _Field('Seal number', _seal),
          const SizedBox(height: 16),
          _Field('Note', _note, lines: 3),
        ],
      );
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.c, {this.lines = 1});
  final String label;
  final TextEditingController c;
  final int lines;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label.toUpperCase(), style: T.eyebrow),
        const SizedBox(height: 8),
        TextField(
          controller: c,
          maxLines: lines,
          decoration: InputDecoration(
            filled: true,
            fillColor: C.card,
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.muted, width: 1.5)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.ink, width: 2)),
          ),
        ),
      ]);
}
