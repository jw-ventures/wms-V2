import 'package:flutter/material.dart';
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
import '../../../widgets/task_widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// M17 · Gate vehicle queue (Gate role's home tab).
class GateQueueScreen extends StatelessWidget {
  const GateQueueScreen({super.key, this.history = false});
  final bool history;

  @override
  Widget build(BuildContext context) {
    final e = context.read<SessionStore>().enrolment!;
    final list = MockRepo.vehicles.where((v) => history ? v.status == 'Left' : v.status != 'Left').toList();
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
          top: StatsRow([('${list.where((v) => v.status == 'At gate').length}', 'at the gate'), ('4', 'inside'), ('11', 'out today')]),
          columns: const ['Vehicle · for', 'Dock', 'Status'],
          rows: [
            for (final (i, v) in list.indexed)
              BoardLine(title: v.number, sub: '${v.kind == 'Coming in' ? 'In' : 'Out'} · ${v.party.split(' · ').last}', cells: ['DK${i + 1}', v.status.toUpperCase()], now: !history && i == 0, onTap: history ? null : () => context.push('/m/gate/entry')),
          ],
        ),
      ],
    );
  }
}

/// M18 · Vehicle entry
class VehicleEntryScreen extends StatefulWidget {
  const VehicleEntryScreen({super.key});
  @override
  State<VehicleEntryScreen> createState() => _VehicleEntryScreenState();
}

class _VehicleEntryScreenState extends State<VehicleEntryScreen> {
  String _kind = 'Coming in';
  String? _expected = 'ASN-5530 · DK1';
  final _plate = TextEditingController(), _driver = TextEditingController(), _seal = TextEditingController();
  int _photos = 0;

  @override
  void dispose() {
    _plate.dispose();
    _driver.dispose();
    _seal.dispose();
    super.dispose();
  }

  Widget _field(String label, TextEditingController c, String hint, {bool scan = false}) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: c,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: label.toUpperCase(), labelStyle: T.eyebrow, hintText: hint, floatingLabelBehavior: FloatingLabelBehavior.always, border: InputBorder.none),
            ),
          ),
          if (scan)
            IconSquare(Icons.qr_code_scanner, dark: true, tooltip: 'Scan seal', onPressed: () async {
              final v = await scanWithCamera(context, prompt: 'Scan the seal');
              if (v != null) c.text = v;
            }),
        ]),
      );

  @override
  Widget build(BuildContext context) => AppPage(
        top: const ListHeader('Check in vehicle'),
        actions: [
          Row(children: [
            SizedBox(
              width: 110,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 72), foregroundColor: C.danger, side: const BorderSide(color: C.danger, width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
                onPressed: () => context.push('/m/gate/reject'),
                child: const Text('Reject', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: PrimaryButton('Let in · Dock 1', onPressed: () => context.pop())),
          ]),
        ],
        children: [
          ChoiceRow(options: const ['Coming in', 'Collecting'], selected: _kind, onSelected: (v) => setState(() => _kind = v)),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.muted, width: 1.5)),
            child: Column(children: [
              _field('Vehicle number', _plate, '[Vehicle no.]'),
              const Divider(height: 1, color: C.line),
              _field('Driver name', _driver, 'As on licence'),
              const Divider(height: 1, color: C.line),
              _field('Seal number', _seal, 'Scan the seal', scan: true),
            ]),
          ),
          const SizedBox(height: 16),
          ChipChoice(label: 'Expected · pick one', options: const ['ASN-5530 · DK1', 'ASN-5534', 'Not expected'], selected: _expected, onSelected: (v) => setState(() => _expected = v)),
          const SizedBox(height: 16),
          Text('PHOTOS · $_photos OF 2', style: T.eyebrow),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TileButton(_photos >= 1 ? 'Front + plate ✓' : 'Front + plate', Icons.photo_camera_outlined, onPressed: () async {
              if (await captureProof() != null) setState(() => _photos = _photos < 1 ? 1 : _photos);
            })),
            const SizedBox(width: 8),
            Expanded(child: TileButton(_photos >= 2 ? 'Seal close-up ✓' : 'Seal close-up', Icons.photo_camera_outlined, onPressed: () async {
              if (await captureProof() != null) setState(() => _photos = 2);
            })),
          ]),
        ],
      );
}

/// M19 · Reject / cancel vehicle
class RejectVehicleScreen extends StatefulWidget {
  const RejectVehicleScreen({super.key});
  @override
  State<RejectVehicleScreen> createState() => _RejectVehicleScreenState();
}

class _RejectVehicleScreenState extends State<RejectVehicleScreen> {
  String _mode = 'Reject', _why = 'Seal broken';
  int _proof = 0;

  @override
  Widget build(BuildContext context) => AppPage(
        top: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(children: [
            IconSquare(Icons.close, tooltip: 'Close', onPressed: () => context.pop()),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('GATE 1 · ASN-5530', style: T.eyebrow.copyWith(fontSize: 11)), Text('[Vehicle no.]', style: T.monoSmall.copyWith(fontSize: 18))]),
          ]),
        ),
        actions: [
          Row(children: [
            IconSquare(Icons.call_outlined, size: 72, tooltip: 'Call supervisor', onPressed: () => context.push('/call/out')),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: C.danger, minimumSize: const Size(0, 72), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
                onPressed: () {
                  context.go('/home');
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Vehicle ${_mode == 'Reject' ? 'rejected' : 'entry cancelled'}. Supervisor told.')));
                },
                child: Text(_mode == 'Reject' ? 'Reject vehicle' : 'Cancel entry', style: T.button.copyWith(color: Colors.white)),
              ),
            ),
          ]),
        ],
        children: [
          ChoiceRow(options: const ['Reject', 'Cancel entry'], selected: _mode, onSelected: (v) => setState(() => _mode = v)),
          const SizedBox(height: 20),
          const TitleBlock(title: 'Why turn it away?', hindi: 'वापस क्यों भेजें?'),
          const SizedBox(height: 12),
          ChipChoice(options: const ['Seal broken', 'No paperwork', 'Not expected', 'Wrong vehicle', 'Unsafe load', 'Other'], selected: _why, onSelected: (v) => setState(() => _why = v)),
          const SizedBox(height: 20),
          const Text('PROOF', style: T.eyebrow),
          const SizedBox(height: 8),
          Row(children: [
            for (var i = 0; i < _proof; i++) ...[Container(width: 72, height: 72, decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(16)), child: const Icon(Icons.check)), const SizedBox(width: 8)],
            IconSquare(Icons.add, size: 72, tooltip: 'Add photo', onPressed: () async {
              if (await captureProof() != null) setState(() => _proof++);
            }),
          ]),
          const SizedBox(height: 12),
          Text('The supervisor and the receiving team are told straight away.', style: T.body.copyWith(fontSize: 13)),
        ],
      );
}
