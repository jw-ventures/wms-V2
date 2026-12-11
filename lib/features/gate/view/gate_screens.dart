import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/media.dart';
import '../../../core/mock.dart';
import '../../../core/scan.dart';
import '../../../core/session_store.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/fields.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../../../widgets/task_widgets.dart';
import '../bloc/gate_bloc.dart';
import '../data/gate_repo.dart';

/// M17 · Gate vehicle queue (Gate role's home tab).
// ponytail: sample list. v1 had no vehicle list (it starts from a gate pass scan);
// needs a BAQ over UD16 (today's entries for this plant) before it can be real.
class GateQueueScreen extends StatelessWidget {
  const GateQueueScreen({super.key, this.history = false});
  final bool history;

  @override
  Widget build(BuildContext context) {
    final e = context.read<SessionStore>().enrolment!;
    final list = context.watch<MockRepo>().vehicles.where((v) => history ? v.status == 'Left' : v.status != 'Left').toList();
    return AppPage(
      top: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('GATE 1 · ${e.plantName.isEmpty ? e.plant : e.plantName}'.toUpperCase(), style: T.eyebrow), Text(history ? 'History' : 'Vehicles', style: T.title.copyWith(fontSize: 24))])),
          const OnlineChip(),
        ]),
      ),
      actions: [if (!history) PrimaryButton('Check in vehicle', arrow: true, onPressed: () => context.push('/m/gate/entry'))],
      children: [
        Board(
          top: StatsRow([('${list.where((v) => v.status == 'At gate').length}', 'at the gate'), ('${list.where((v) => v.status == 'Inside').length}', 'inside'), ('${list.where((v) => v.status == 'Left').length}', 'out today')]),
          columns: const ['Vehicle · for', 'Dock', 'Status'],
          rows: [
            for (final (i, v) in list.indexed)
              BoardLine(title: v.number, sub: '${v.kind == 'Coming in' ? 'In' : 'Out'} · ${v.party.split(' · ').last}', cells: ['DK${i + 1}', v.status.toUpperCase()], now: !history && i == 0, onTap: history ? null : () => context.push('/m/gate/entry')),
          ],
        ),
        if (list.isEmpty) ...[
          const SizedBox(height: 24),
          TitleBlock(title: history ? 'No history here yet' : 'No vehicle list yet', body: 'Scan the gate pass to check a vehicle in or out.'),
        ],
      ],
    );
  }
}

void _sentMessage(BuildContext context, GateSent s) {
  context.go('/home');
  final what = switch (s.action) { GateAction.accept => 'let in', GateAction.reject => 'rejected', GateAction.cancel => 'entry cancelled' };
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${s.vehicle} $what. Saved, sending to Epicor.')));
}

/// M18 · Vehicle entry: scan the gate pass, pick ship-to / purchase point, let in.
class VehicleEntryScreen extends StatefulWidget {
  const VehicleEntryScreen({super.key});
  @override
  State<VehicleEntryScreen> createState() => _VehicleEntryScreenState();
}

class _VehicleEntryScreenState extends State<VehicleEntryScreen> {
  final _gate = TextEditingController(), _invoice = TextEditingController();
  final _photos = <String?>[null, null]; // front + plate, seal close-up

  @override
  void initState() {
    super.initState();
    final s = context.read<GateBloc>().state;
    _gate.text = s.pass?.gateNo ?? '';
    _invoice.text = s.invoice;
  }

  @override
  void dispose() {
    _gate.dispose();
    _invoice.dispose();
    super.dispose();
  }

  void _scan(String v) {
    _gate.text = v;
    context.read<GateBloc>().add(GatePassScanned(v));
  }

  Future<void> _photo(int i) async {
    final p = await captureProof();
    if (p == null || !mounted) return;
    setState(() => _photos[i] = p);
    context.read<GateBloc>().add(GateDraftChanged(photos: _photos.nonNulls.toList()));
  }

  Widget _field(String label, TextEditingController c, String hint, {ValueChanged<String>? onSubmitted, ValueChanged<String>? onChanged, VoidCallback? onScan}) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: c,
              onSubmitted: onSubmitted,
              onChanged: onChanged,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: label.toUpperCase(), labelStyle: T.eyebrow, hintText: hint, floatingLabelBehavior: FloatingLabelBehavior.always, border: InputBorder.none),
            ),
          ),
          if (onScan != null) IconSquare(Icons.qr_code_scanner, dark: true, tooltip: 'Scan $label', onPressed: onScan),
        ]),
      );

  @override
  Widget build(BuildContext context) => BlocConsumer<GateBloc, GateState>(
        listenWhen: (a, b) => a.sent != b.sent && b.sent?.action == GateAction.accept,
        listener: (context, s) => _sentMessage(context, s.sent!),
        builder: (context, s) {
          final p = s.pass;
          final bloc = context.read<GateBloc>();
          return ScanListener(
            onScan: _scan,
            child: AppPage(
              top: const ListHeader('Check in vehicle'),
              actions: [
                Row(children: [
                  SizedBox(
                    width: 110,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 72), foregroundColor: C.danger, side: const BorderSide(color: C.danger, width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
                      onPressed: p == null || s.busy ? null : () => context.push('/m/gate/reject'),
                      child: const Text('Reject', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: PrimaryButton(s.point == null ? 'Let in' : 'Let in · ${s.point}', busy: s.busy, onPressed: p == null ? null : () => bloc.add(const GateSubmitted(GateAction.accept)))),
                ]),
              ],
              children: [
                Container(
                  decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.muted, width: 1.5)),
                  child: Column(children: [
                    _field('Gate pass', _gate, 'Scan the gate pass', onSubmitted: _scan, onScan: () async {
                      final v = await scanWithCamera(context, prompt: 'Scan the gate pass');
                      if (v != null) _scan(v);
                    }),
                    const Divider(height: 1, color: C.line),
                    _field('Invoice number', _invoice, 'From the paperwork', onChanged: (v) => bloc.add(GateDraftChanged(invoice: v))),
                  ]),
                ),
                if (s.loading) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
                if (s.error != null) ...[const SizedBox(height: 12), ErrorLine(s.error!)],
                if (p != null) ...[
                  const SizedBox(height: 16),
                  StatusBoard(rows: [
                    BoardRow('Vehicle', p.vehicleNo, highlight: true),
                    BoardRow(p.custOrVend == '2' ? 'Vendor' : 'Customer', p.customer),
                    BoardRow('Entry', p.entryType),
                    BoardRow('PO / SO', p.poNum),
                    if (p.mode > 0) BoardRow('Status', p.mode == 2 ? 'Done before · updating' : 'Checked in · updating'),
                  ]),
                  if (p.points.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    ChipChoice(label: '${p.pointLabel} · pick one', options: p.points, selected: s.point, onSelected: (v) => bloc.add(GateDraftChanged(point: v))),
                  ],
                ],
                const SizedBox(height: 16),
                Text('PHOTOS · ${_photos.nonNulls.length} OF 2', style: T.eyebrow),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TileButton(_photos[0] != null ? 'Front + plate ✓' : 'Front + plate', Icons.photo_camera_outlined, onPressed: () => _photo(0))),
                  const SizedBox(width: 8),
                  Expanded(child: TileButton(_photos[1] != null ? 'Seal close-up ✓' : 'Seal close-up', Icons.photo_camera_outlined, onPressed: () => _photo(1))),
                ]),
              ],
            ),
          );
        },
      );
}

/// M19 · Reject / cancel vehicle
class RejectVehicleScreen extends StatefulWidget {
  const RejectVehicleScreen({super.key});
  @override
  State<RejectVehicleScreen> createState() => _RejectVehicleScreenState();
}

class _RejectVehicleScreenState extends State<RejectVehicleScreen> {
  String _mode = 'Reject';
  String? _why;
  final _remark = TextEditingController();
  final _proof = <String>[];

  @override
  void dispose() {
    _remark.dispose();
    super.dispose();
  }

  Map<String, int> get _reasons => _mode == 'Reject' ? GateRepo.rejectReasons : GateRepo.cancelReasons;

  @override
  Widget build(BuildContext context) => BlocConsumer<GateBloc, GateState>(
        listenWhen: (a, b) => a.sent != b.sent && b.sent?.action != GateAction.accept,
        listener: (context, s) => _sentMessage(context, s.sent!),
        builder: (context, s) => AppPage(
          top: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Row(children: [
              IconSquare(Icons.close, tooltip: 'Close', onPressed: () => context.pop()),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('GATE PASS · ${s.pass?.gateNo ?? '–'}', style: T.eyebrow.copyWith(fontSize: 11)),
                Text(s.pass?.vehicleNo ?? 'No gate pass scanned', style: T.monoSmall.copyWith(fontSize: 18), overflow: TextOverflow.ellipsis),
              ])),
            ]),
          ),
          actions: [
            Row(children: [
              IconSquare(Icons.call_outlined, size: 72, tooltip: 'Call supervisor', onPressed: () => context.push('/call/out')),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: C.danger, minimumSize: const Size(0, 72), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
                  onPressed: s.pass == null || s.busy
                      ? null
                      : () => context.read<GateBloc>().add(GateSubmitted(_mode == 'Reject' ? GateAction.reject : GateAction.cancel, reason: _reasons[_why], remark: _remark.text.trim(), photos: _proof)),
                  child: Text(_mode == 'Reject' ? 'Reject vehicle' : 'Cancel entry', style: T.button.copyWith(color: Colors.white)),
                ),
              ),
            ]),
          ],
          children: [
            ChoiceRow(options: const ['Reject', 'Cancel entry'], selected: _mode, onSelected: (v) => setState(() {
                  _mode = v;
                  _why = null;
                })),
            const SizedBox(height: 20),
            TitleBlock(title: _mode == 'Reject' ? 'Why turn it away?' : 'Why cancel the entry?', hindi: 'वापस क्यों भेजें?'),
            const SizedBox(height: 12),
            ChipChoice(options: _reasons.keys.toList(), selected: _why, onSelected: (v) => setState(() => _why = v)),
            const SizedBox(height: 16),
            BoxField(label: 'Remarks', controller: _remark, hint: 'Optional', lines: 2),
            const SizedBox(height: 20),
            const Text('PROOF', style: T.eyebrow),
            const SizedBox(height: 8),
            Row(children: [
              for (var i = 0; i < _proof.length; i++) ...[Container(width: 72, height: 72, decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(16)), child: const Icon(Icons.check)), const SizedBox(width: 8)],
              IconSquare(Icons.add, size: 72, tooltip: 'Add photo', onPressed: () async {
                final p = await captureProof();
                if (p != null) setState(() => _proof.add(p));
              }),
            ]),
            if (s.error != null) ...[const SizedBox(height: 12), ErrorLine(s.error!)],
          ],
        ),
      );
}
