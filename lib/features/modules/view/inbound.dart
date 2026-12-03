import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/mock.dart';
import '../../../core/scan.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../../../widgets/task_widgets.dart';
import 'outbound.dart' show EmptyModule;

/// M09 · Put away: pallet list with suggested bins.
class PutAwayScreen extends StatelessWidget {
  const PutAwayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.watch<MockRepo>().ofType(TaskType.putAway).firstOrNull;
    if (t == null) return const EmptyModule('Put away', 'No pallets waiting.');
    final first = t.lines.where((l) => l.done == 0).firstOrNull;
    return ScanListener(
      onScan: (c) => context.push('/scan/result?code=${Uri.encodeComponent(c)}'),
      child: AppPage(
        top: ListHeader('Put away', trailing: Text('${t.lines.length} pallets', style: T.body.copyWith(fontSize: 13))),
        actions: [if (first != null) PrimaryButton('Put away ${first.part}', arrow: true, onPressed: () => context.push('/task/${t.id}'))],
        children: [
          Board(columns: const ['Pallet · part', 'Goes to', 'At'], flex: const [3, 2, 1], rows: [
            for (final l in t.lines) BoardLine(title: l.part, sub: l.desc, cells: [l.bin, 'DK2'], now: l == first, onTap: () => context.push('/task/${t.id}')),
          ]),
          const SizedBox(height: 8),
          Row(children: [const Icon(Icons.qr_code_scanner, size: 16), const SizedBox(width: 6), Expanded(child: Text('Or scan any pallet to put it away.', style: T.body.copyWith(fontSize: 13)))]),
        ],
      ),
    );
  }
}

/// M10 · Move stock: Location / Pallet / Ex-bond. Posts when the "to" bin is scanned.
class MoveStockScreen extends StatefulWidget {
  const MoveStockScreen({super.key, this.type = 'location'});
  final String type;
  @override
  State<MoveStockScreen> createState() => _MoveStockScreenState();
}

class _MoveStockScreenState extends State<MoveStockScreen> {
  static const _types = ['Location', 'Pallet', 'Ex-bond'];
  late String _type = switch (widget.type) { 'pallet' => 'Pallet', 'exbond' => 'Ex-bond', _ => 'Location' };
  String? _from, _item, _to;

  int get _step => _from == null ? 1 : _item == null ? 2 : 3;

  void _scan(String c) {
    c = c.toUpperCase();
    setState(() {
      if (_from == null) {
        _from = c;
      } else if (_item == null) {
        _item = _type == 'Location' ? '$c × 12' : c;
      } else {
        _to = c;
      }
    });
    if (_to != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Moved $_item from $_from to $_to.')));
      setState(() => _from = _item = _to = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prompt = ['Scan where it is', _type == 'Pallet' ? 'Scan the pallet' : 'Scan the part', 'Scan where it goes'][_step - 1];
    return ScanListener(
      onScan: _scan,
      child: AppPage(
        top: const ListHeader('Move stock'),
        actions: [
          ScanButtons(onCamera: () async {
            final v = await scanWithCamera(context, prompt: prompt);
            if (v != null) _scan(v);
          }),
        ],
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.muted, width: 1.5)),
            child: Row(children: [
              for (final t in _types)
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => (_type = t, _from = null, _item = null)),
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: t == _type ? C.ink : null, borderRadius: BorderRadius.circular(10)),
                      child: Text(t, style: T.strong.copyWith(fontSize: 13, color: t == _type ? Colors.white : C.ink)),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 20),
          TitleBlock(eyebrow: 'Step $_step of 3', title: prompt),
          const SizedBox(height: 16),
          StatusBoard(rows: [
            BoardRow('From', _from ?? (_step == 1 ? 'SCAN BIN' : '–'), highlight: _step == 1),
            BoardRow(_type == 'Pallet' ? 'Pallet' : 'Item', _item ?? (_step == 2 ? 'SCAN' : '–'), highlight: _step == 2),
            if (_type == 'Ex-bond') ...[const BoardRow('Bond no.', '[Bond no.]'), const BoardRow('Bill of entry', '[BOE no.]')],
            BoardRow('To', _step == 3 ? 'SCAN BIN' : '–', highlight: _step == 3),
          ]),
          const SizedBox(height: 8),
          Text('Posts straight away when you scan the bin.', style: T.body.copyWith(fontSize: 13)),
        ],
      ),
    );
  }
}
