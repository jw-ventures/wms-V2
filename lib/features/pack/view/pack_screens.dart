import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/scan.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/fields.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../../../widgets/task_widgets.dart';
import '../../modules/view/outbound.dart' show ModuleHead;
import '../bloc/pack_bloc.dart';
import '../data/pack_repo.dart';

String _qty(num v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);
void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

/// M14 · Pack entry: the pack header and the user's other packs; scan an item to start.
class PackEntryScreen extends StatefulWidget {
  const PackEntryScreen({super.key, this.id = 'DO-1042'});
  final String id;
  @override
  State<PackEntryScreen> createState() => _PackEntryScreenState();
}

class _PackEntryScreenState extends State<PackEntryScreen> {
  @override
  void initState() {
    super.initState();
    context.read<PackBloc>().add(PackOpened(widget.id));
  }

  void _open(String c) {
    final s = context.read<PackBloc>().state;
    if (s.assigned.any((a) => '${a['ShipHead_PackNum']}' == c.trim())) {
      context.pushReplacement('/m/pack/${c.trim()}');
      return;
    }
    // v1 PackEntry: no packing until both temperatures are recorded.
    if (s.pack != null && !s.pack!.tempsSet) return _toast(context, 'Record the first and last temperature on the checklist first.');
    context.read<PackBloc>().add(PackScanned(c));
    context.pushReplacement('/m/pack/${widget.id}/details');
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<PackBloc, PackState>(
        builder: (context, s) {
          final p = s.pack, h = p?.head ?? const {};
          final pickEa = (p?.lines ?? const []).fold(0.0, (t, l) => t + PackRepo.n(l['PickedOrders_Quantity']));
          final packedEa = (p?.packed ?? const []).fold(0.0, (t, l) => t + PackRepo.n(l['ShipDtl_OurInventoryShipQty']));
          final others = s.assigned.where((a) => '${a['ShipHead_PackNum']}' != widget.id).toList();
          return ScanListener(
            onScan: _open,
            child: AppPage(
              top: ModuleHead(kicker: 'Pack · ${h['Customer_Name'] ?? ''}', title: widget.id),
              actions: [
                SecondaryButton('Shipment checklist', onPressed: p == null ? null : () => context.push('/m/pack/${widget.id}/checklist')),
                ScanButtons(onCamera: () async {
                  final v = await scanWithCamera(context, prompt: 'Scan an item on this pack');
                  if (v != null) _open(v);
                }),
              ],
              children: [
                const TitleBlock(eyebrow: 'Step 1 · Start packing', title: 'Scan an item', hindi: 'आइटम स्कैन करें', body: 'Then set how many go on this shipment.'),
                const SizedBox(height: 16),
                if (s.loading) const LinearProgressIndicator(),
                if (s.error != null) ErrorLine(s.error),
                if (p != null)
                  StatusBoard(rows: [
                    BoardRow('To pack', '${p.lines.length} lines · ${_qty(pickEa)} EA'),
                    BoardRow('Packed', '${p.packed.length} lines · ${_qty(packedEa)} EA'),
                    BoardRow('Ship to', '${h['ShipTo_Name'] ?? ''}'),
                    BoardRow('Temps', p.tempsSet ? '${h['ShipHead_VS_FirstTemp_c']} / ${h['ShipHead_VS_LastTemp_c']} °C' : 'NOT RECORDED', highlight: !p.tempsSet),
                    if ('${h['ShipHead_LegalNumber'] ?? ''}'.isNotEmpty) BoardRow('Legal no.', '${h['ShipHead_LegalNumber']}'),
                  ]),
                if (others.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('YOUR OTHER PACKS', style: T.eyebrow),
                  for (final a in others)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${a['ShipHead_PackNum']}', style: T.monoSmall),
                      subtitle: Text('${a['Customer_Name'] ?? ''}${'${a['OrderHed_PONum'] ?? ''}'.isEmpty ? '' : ' · PO ${a['OrderHed_PONum']}'}'),
                      onTap: () => context.pushReplacement('/m/pack/${a['ShipHead_PackNum']}'),
                    ),
                ],
              ],
            ),
          );
        },
      );
}

/// M15 · Pack details: picked lines, ship qty, kg from part net weight;
/// save lines, put the rest back, complete the DO (legal number).
class PackDetailsScreen extends StatefulWidget {
  const PackDetailsScreen({super.key, this.id = 'DO-1042'});
  final String id;
  @override
  State<PackDetailsScreen> createState() => _PackDetailsScreenState();
}

class _PackDetailsScreenState extends State<PackDetailsScreen> {
  @override
  void initState() {
    super.initState();
    final b = context.read<PackBloc>();
    if (b.state.id != widget.id || b.state.pack == null) b.add(PackOpened(widget.id));
  }

  Future<void> _complete(PackBloc b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Complete this DO?'),
        content: const Text('Saves the lines, takes a legal number and marks it ready to invoice.\nक्या आप यह DO पूरा करना चाहते हैं?'),
        actions: [TextButton(onPressed: () => c.pop(false), child: const Text('Cancel')), FilledButton(onPressed: () => c.pop(true), child: const Text('Complete'))],
      ),
    );
    if (ok == true) b.add(const PackCompleted());
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<PackBloc, PackState>(
        listenWhen: (a, b) => a.done != b.done,
        listener: (context, s) => switch (s.done!.what) {
          'completed' => context.push('/m/pack/${widget.id}/checklist'),
          'unpicked' => _toast(context, 'Rest of the line put back. Sending to Epicor.'),
          _ => _toast(context, 'Lines saved. Sending to Epicor.'),
        },
        builder: (context, s) {
          final b = context.read<PackBloc>();
          final lines = s.pack?.lines ?? const [];
          final packed = s.pack?.packed ?? const [];
          double kg(Map l, num q) => PackRepo.n(l['Part_NetWeight']) * q;
          final pick = lines.fold(0.0, (t, l) => t + PackRepo.n(l['PickedOrders_Quantity']));
          final ship = s.ship.values.fold<num>(0, (t, q) => t + q);
          final weight = [for (final (i, l) in lines.indexed) kg(l, s.ship[i] ?? 0)].fold(0.0, (t, k) => t + k);
          final sel = s.selected != null && s.selected! < lines.length ? s.selected : null;
          return ScanListener(
            onScan: (c) => b.add(PackScanned(c)),
            child: AppPage(
              top: ModuleHead(kicker: 'Packing · ${s.pack?.head['Customer_Name'] ?? ''}', title: widget.id),
              actions: [
                Row(children: [
                  Expanded(child: SecondaryButton('Save lines', onPressed: ship == 0 || s.busy ? null : () => b.add(const PackSaved()))),
                  const SizedBox(width: 8),
                  Expanded(child: PrimaryButton('Complete DO', busy: s.busy, onPressed: s.pack == null ? null : () => _complete(b))),
                ]),
              ],
              children: [
                if (s.loading) const LinearProgressIndicator(),
                if (s.error != null) ...[ErrorLine(s.error), const SizedBox(height: 8)],
                Board(
                  top: StatsRow([('${DecimalQtyStepper.show(ship)}/${_qty(pick)}', 'EA to ship'), ('${lines.length}', 'lines'), (weight.toStringAsFixed(1), 'kg net')]),
                  columns: const ['Part · bin', 'EA', 'KG'],
                  flex: const [3, 1, 1],
                  rows: [
                    for (final (i, l) in lines.indexed)
                      BoardLine(
                        title: '${l['PickedOrders_PartNum']}',
                        sub: '${l['PickedOrders_BinNum'] ?? ''} · ${l['PickedOrders_LotNum'] ?? ''}',
                        cells: ['${DecimalQtyStepper.show(s.ship[i] ?? 0)}/${_qty(PackRepo.n(l['PickedOrders_Quantity']))}', (s.ship[i] ?? 0) > 0 ? kg(l, s.ship[i]!).toStringAsFixed(1) : '–'],
                        now: i == sel,
                        onTap: () => b.add(PackLineSelected(i)),
                      ),
                    for (final l in packed) BoardLine(title: '${l['ShipDtl_PartNum']}', sub: 'Packed ✓', cells: [_qty(PackRepo.n(l['ShipDtl_OurInventoryShipQty'])), '']),
                  ],
                ),
                if (sel != null) ...[
                  const SizedBox(height: 12),
                  Text('SHIP NOW · ${lines[sel]['OrderDtl_LineDesc'] ?? lines[sel]['PickedOrders_PartNum']}'.toUpperCase(), style: T.eyebrow),
                  const SizedBox(height: 8),
                  DecimalQtyStepper(value: s.ship[sel] ?? 0, max: PackRepo.n(lines[sel]['PickedOrders_Quantity']), uom: '${lines[sel]['PickedOrders_UOM'] ?? 'EA'}', onChanged: (v) => b.add(PackQtyChanged(v))),
                  const SizedBox(height: 8),
                  SecondaryButton('Put the rest back', onPressed: s.busy
                      ? null
                      : () async {
                          final bin = await scanWithCamera(context, prompt: 'Scan the drop bin');
                          if (bin != null) b.add(PackUnpicked(bin));
                        }),
                ] else if (lines.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Scan an item or tap a line to set how many ship.', style: T.body.copyWith(fontSize: 13)),
                ],
              ],
            ),
          );
        },
      );
}

/// M16 · Shipment checklist: the ShipHead checks, temperatures, dock, gate pass
/// and vehicle status (v1 AdditionalPackInfo + ShipmentChecklist).
class ShipmentChecklistScreen extends StatefulWidget {
  const ShipmentChecklistScreen({super.key, this.id = 'DO-1042'});
  final String id;
  @override
  State<ShipmentChecklistScreen> createState() => _ShipmentChecklistScreenState();
}

class _ShipmentChecklistScreenState extends State<ShipmentChecklistScreen> {
  final _first = TextEditingController(), _last = TextEditingController(), _dock = TextEditingController(), _gate = TextEditingController();
  final _checks = {for (final k in PackRepo.checks.keys) k: false};
  String _vehicle = 'Accepted';
  String? _reason;
  DateTime _dockIn = DateTime.now();

  @override
  void initState() {
    super.initState();
    final b = context.read<PackBloc>();
    b.add(PackOpened(widget.id, checklist: true));
    _fill(b.state);
  }

  @override
  void dispose() {
    for (final c in [_first, _last, _dock, _gate]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(PackState s) {
    final h = s.pack?.head;
    if (h == null) return;
    String t(String k) => '${h[k] ?? ''}';
    _first.text = PackRepo.temp(h['ShipHead_VS_FirstTemp_c']) ? t('ShipHead_VS_FirstTemp_c') : '';
    _last.text = PackRepo.temp(h['ShipHead_VS_LastTemp_c']) ? t('ShipHead_VS_LastTemp_c') : '';
    _dock.text = t('ShipHead_VS_DockNum_c');
    _gate.text = t('ShipHead_VS_GatePassNum_c');
    _dockIn = DateTime.tryParse(t('ShipHead_VS_DockInTime_c')) ?? _dockIn;
    for (final k in _checks.keys) {
      _checks[k] = h['ShipHead_$k'] == true;
    }
  }

  Map<String, dynamic> _fields() => {
        ..._checks,
        'VS_FirstTemp_c': _first.text.trim(),
        'VS_LastTemp_c': _last.text.trim(),
        'VS_DockNum_c': _dock.text.trim(),
        'VS_DockInTime_c': _dockIn.toIso8601String(),
        'VS_DockOutTime_c': DateTime.now().toIso8601String(),
        'VS_VehicleAccept_c': _vehicle == 'Rejected', // sic: v1 stores "rejected" in VS_VehicleAccept_c
        'VS_VehicleCancelled_c': _vehicle == 'Cancelled',
        'VS_VehicleRejectedReason_c': _vehicle == 'Accepted' ? '' : _reason ?? '',
      };

  @override
  Widget build(BuildContext context) => BlocConsumer<PackBloc, PackState>(
        listenWhen: (a, b) => a.pack?.head != b.pack?.head,
        listener: (context, s) => setState(() => _fill(s)),
        builder: (context, s) {
          final done = _checks.values.where((v) => v).length;
          return BlocListener<PackBloc, PackState>(
            listenWhen: (a, b) => a.done != b.done && b.done?.what == 'info',
            listener: (context, _) {
              context.go('/home');
              _toast(context, 'Checklist saved. Sending to Epicor.');
            },
            child: AppPage(
              top: ModuleHead(kicker: 'Before it leaves · ${s.pack?.head['Customer_Name'] ?? ''}', title: widget.id),
              actions: [
                Text('Temperatures, dock and gate pass are needed to dispatch.', style: T.body.copyWith(fontSize: 13)),
                PrimaryButton('Save checklist', busy: s.busy, onPressed: () => context.read<PackBloc>().add(ChecklistSubmitted(_fields(), gatePass: _gate.text))),
              ],
              children: [
                Row(children: [Expanded(child: Text('Shipment checklist', style: T.title.copyWith(fontSize: 24))), Text('$done/${_checks.length}', style: T.monoSmall)]),
                if (s.error != null) ...[const SizedBox(height: 8), ErrorLine(s.error)],
                const SizedBox(height: 12),
                PaperCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(children: [
                    for (final (i, MapEntry(:key, :value)) in PackRepo.checks.entries.indexed) ...[
                      if (i > 0) const Divider(height: 1, color: C.line),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _checks[key],
                        onChanged: (v) => setState(() => _checks[key] = v ?? false),
                        title: Text(value, style: T.strong),
                      ),
                    ],
                  ]),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: BoxField(label: 'First temp °C', controller: _first, mono: true)),
                  const SizedBox(width: 8),
                  Expanded(child: BoxField(label: 'Last temp °C', controller: _last, mono: true)),
                ]),
                const SizedBox(height: 12),
                BoxField(label: 'Dock', controller: _dock, mono: true),
                const SizedBox(height: 12),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(child: BoxField(label: 'Gate pass', controller: _gate, mono: true)),
                  const SizedBox(width: 8),
                  IconSquare(Icons.qr_code_scanner, dark: true, size: 64, tooltip: 'Scan gate pass', onPressed: () async {
                    final v = await scanWithCamera(context, prompt: 'Scan the gate pass');
                    if (v != null) _gate.text = v;
                  }),
                ]),
                const SizedBox(height: 16),
                ChoiceRow(label: 'Vehicle', options: const ['Accepted', 'Rejected', 'Cancelled'], selected: _vehicle, onSelected: (v) => setState(() => _vehicle = v)),
                if (_vehicle != 'Accepted') ...[
                  const SizedBox(height: 12),
                  ChipChoice(label: 'Reason', options: s.reasons, selected: _reason, onSelected: (v) => setState(() => _reason = v)),
                ],
              ],
            ),
          );
        },
      );
}
