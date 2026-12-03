import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/media.dart';
import '../../../core/scan.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/fields.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../../../widgets/task_widgets.dart';
import '../../modules/view/outbound.dart' show ModuleHead;
import '../bloc/receiving_bloc.dart';
import '../data/receiving_repo.dart';

String _q(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);
String _asnPath(Asn a) => '/m/asn/${Uri.encodeComponent(a.id)}';

void _snack(BuildContext context, String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

/// 25 · error sheet for an Epicor refusal: the plain message, then call or carry on.
Future<void> _refused(BuildContext context, String message) => showModalBottomSheet<void>(
      context: context,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Epicor said no', style: T.strong.copyWith(color: C.danger, fontSize: 18)),
          const SizedBox(height: 6),
          Text(message, style: T.body),
          const SizedBox(height: 20),
          Row(children: [
            IconSquare(Icons.call_outlined, size: 72, tooltip: 'Call supervisor', onPressed: () => context.push('/call/out')),
            const SizedBox(width: 8),
            Expanded(child: PrimaryButton('OK, fix it', onPressed: () => Navigator.pop(c))),
          ]),
        ]),
      ),
    );

/// Shows a write's outcome: refusal sheet, or [ok] (with a "saved offline" note when queued).
void _onResult(BuildContext context, ReceivingResult r, String ok, {VoidCallback? then}) {
  if (r.refused != null) {
    _refused(context, r.refused!);
    return;
  }
  then?.call();
  _snack(context, r.queued ? 'Saved on this device. Will sync when Wi-Fi is back.' : ok);
}

class _Missing extends StatelessWidget {
  const _Missing(this.id, this.s);
  final String id;
  final ReceivingState s;
  @override
  Widget build(BuildContext context) => AppPage(
        top: ModuleHead(kicker: 'Receive', title: id),
        children: [s.error != null ? ErrorLine(s.error!) : Text(s.loading ? 'Loading…' : 'This ASN is not assigned to you.', style: T.body)],
      );
}

/// M05 · Receiving: the ASNs assigned to this user; the first open one is NOW.
class ReceivingScreen extends StatefulWidget {
  const ReceivingScreen({super.key});
  @override
  State<ReceivingScreen> createState() => _ReceivingScreenState();
}

class _ReceivingScreenState extends State<ReceivingScreen> {
  @override
  void initState() {
    super.initState();
    context.read<ReceivingBloc>().add(const ReceivingLoaded());
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<ReceivingBloc, ReceivingState>(builder: (context, s) {
        final open = s.asns.where((a) => !a.completed).toList();
        final here = open.firstOrNull;
        return AppPage(
          top: const ListHeader('Receiving'),
          actions: [if (here != null) PrimaryButton('Receive ${here.id}', arrow: true, onPressed: () => context.push(_asnPath(here)))],
          children: [
            if (s.error != null) ...[ErrorLine(s.error!), const SizedBox(height: 12)],
            Board(
              top: StatsRow([('${open.length}', 'to receive'), ('${open.where((a) => a.received.isNotEmpty).length}', 'started'), ('${s.asns.length - open.length}', 'done')]),
              columns: const ['ASN · supplier', 'Dock', 'PO'],
              rows: [
                for (final a in s.asns)
                  BoardLine(
                    title: a.id,
                    sub: '${a.supplier}${a.lines.isEmpty ? '' : ' · ${a.lines.length} lines'}',
                    cells: [a.dock.isEmpty ? '–' : a.dock, a.completed ? 'DONE ✓' : a.poNum == 0 ? '–' : '${a.poNum}'],
                    now: a == here,
                    onTap: a.completed ? null : () => context.push(_asnPath(a)),
                  ),
              ],
            ),
            if (s.loading && s.asns.isEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text('Loading…', style: T.body)),
          ],
        );
      });
}

/// M06 · ASN detail and GRN lines. Scan a product (or tap a line) to receive it;
/// tap a received line to correct or delete it; Complete GRN when all are in.
class AsnDetailScreen extends StatefulWidget {
  const AsnDetailScreen({super.key, required this.id});
  final String id;
  @override
  State<AsnDetailScreen> createState() => _AsnDetailScreenState();
}

class _AsnDetailScreenState extends State<AsnDetailScreen> {
  @override
  void initState() {
    super.initState();
    context.read<ReceivingBloc>().add(AsnOpened(widget.id));
  }

  void _scanned(Asn a, String code) {
    final l = a.match(code);
    if (l == null) return _snack(context, 'That item is not on ${a.id}.');
    if (l.done) _snack(context, 'You are scanning this product again.');
    context.push('${_asnPath(a)}/line/${l.poLine}');
  }

  Future<void> _complete(Asn a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Complete GRN?'),
        content: const Text('This posts the GRN to Epicor.\nक्या आप यह GRN पूरा करके पोस्ट करना चाहते हैं?'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Yes, post'))],
      ),
    );
    if (ok == true && mounted) context.read<ReceivingBloc>().add(GrnCompleted(a.id));
  }

  Future<void> _edit(Asn a, GrnLine g) async {
    var qty = g.qty.round();
    final bloc = context.read<ReceivingBloc>();
    await showModalBottomSheet<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${g.part} · line ${g.packLine}', style: T.strong.copyWith(fontSize: 18)),
            Text([if (g.bin.isNotEmpty) 'Bin ${g.bin}', if (g.pcid.isNotEmpty) 'Pallet ${g.pcid}', if (g.lot.isNotEmpty) 'Lot ${g.lot}'].join(' · '), style: T.body.copyWith(fontSize: 13)),
            const SizedBox(height: 16),
            QtyStepper(value: qty, uom: g.uom, onChanged: (v) => set(() => qty = v)),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: SecondaryButton('Delete line', onPressed: () async {
                final sure = await showDialog<bool>(
                  context: c,
                  builder: (d) => AlertDialog(
                    content: const Text('Delete this receipt line from Epicor?'),
                    actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('No')), TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Yes, delete'))],
                  ),
                );
                if (sure != true || !c.mounted) return;
                bloc.add(GrnLineChanged(a.id, g.packLine, 0));
                Navigator.pop(c);
              })),
              const SizedBox(width: 8),
              Expanded(child: PrimaryButton('Save', onPressed: qty == g.qty.round() || qty == 0 ? null : () {
                bloc.add(GrnLineChanged(a.id, g.packLine, qty));
                Navigator.pop(c);
              })),
            ]),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<ReceivingBloc, ReceivingState>(
        listenWhen: (p, n) => n.result != p.result && n.result?.asnId == widget.id && (n.result?.what == 'complete' || n.result?.what == 'edit'),
        listener: (context, s) => s.result!.what == 'complete'
            ? _onResult(context, s.result!, 'GRN posted.', then: () => context.pop())
            : _onResult(context, s.result!, 'GRN line updated.'),
        builder: (context, s) {
          final a = s.byId(widget.id);
          if (a == null) return _Missing(widget.id, s);
          final next = a.lines.where((l) => !l.done).firstOrNull;
          return ScanListener(
            onScan: (c) => _scanned(a, c),
            child: AppPage(
              top: ModuleHead(kicker: 'Receive${a.dock.isEmpty ? '' : ' · ${a.dock}'}', title: a.id),
              actions: [
                SecondaryButton('Photos and info · ${a.attachments.length + a.photosWaiting}', onPressed: () => context.push('${_asnPath(a)}/info')),
                next == null && a.lines.isNotEmpty
                    ? PrimaryButton('Complete GRN', busy: s.busy == '${a.id}/complete', onPressed: () => _complete(a))
                    : PrimaryButton('Scan next item', icon: Icons.qr_code_scanner, onPressed: () async {
                        final v = await scanWithCamera(context, prompt: next == null ? 'Scan the product label' : 'Scan ${next.part}');
                        if (v != null && context.mounted) _scanned(a, v);
                      }),
              ],
              children: [
                if (s.error != null) ...[ErrorLine(s.error!), const SizedBox(height: 12)],
                Board(
                  top: Column(children: [
                    for (final (k, v) in [('Supplier', a.supplier), ('PO', a.poNum == 0 ? '–' : '${a.poNum}'), ('Progress', '${a.lines.where((l) => l.done).length}/${a.lines.length} lines')])
                      Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [Text(k.toUpperCase(), style: T.eyebrow.copyWith(color: C.boardLabel, fontSize: 11)), const SizedBox(width: 12), Expanded(child: Text(v, textAlign: TextAlign.end, overflow: TextOverflow.ellipsis, style: T.monoSmall.copyWith(color: Colors.white)))])),
                  ]),
                  columns: const ['Part', 'Exp', 'Got'],
                  rows: [
                    for (final l in a.lines)
                      BoardLine(
                        title: l.part,
                        sub: '${l.desc} · ${l.askUom}',
                        cells: [_q(l.orderQty), l.receivedQty == 0 ? '0' : '${_q(l.receivedQty)}${l.done ? ' ✓' : ' !'}'],
                        now: l == next,
                        highlight: l.receivedQty > 0 && !l.done,
                        onTap: () => context.push('${_asnPath(a)}/line/${l.poLine}'),
                      ),
                  ],
                ),
                if (a.received.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const Text('RECEIVED · TAP TO CORRECT', style: T.eyebrow),
                  const SizedBox(height: 8),
                  Board(columns: const ['Part · pallet', 'Bin', 'Qty'], rows: [
                    for (final g in a.received) BoardLine(title: g.part, sub: g.pcid.isEmpty ? g.desc : 'Pallet ${g.pcid}', cells: [g.bin, '${_q(g.qty)} ${g.uom}'], onTap: () => _edit(a, g)),
                  ]),
                ],
              ],
            ),
          );
        },
      );
}

/// M06 · Receive one line: quantity (supplier or our UOM), where it was
/// unloaded, pallet, warehouse, lot, and a quality hold. Scans fill bin, then pallet.
class ReceiveLineScreen extends StatefulWidget {
  const ReceiveLineScreen({super.key, required this.id, required this.poLine});
  final String id;
  final int poLine;
  @override
  State<ReceiveLineScreen> createState() => _ReceiveLineScreenState();
}

class _ReceiveLineScreenState extends State<ReceiveLineScreen> {
  late final ReceivingBloc _bloc = context.read<ReceivingBloc>();
  late final AsnLine? _line = _bloc.state.byId(widget.id)?.lines.where((l) => l.poLine == widget.poLine).firstOrNull;
  late int _qty = _line == null ? 0 : (_line.orderQty - _line.receivedQty).clamp(0, double.infinity).round();
  late String _bin = _bloc.state.lastBin;
  late String _target = _bin.isEmpty ? 'Bin' : 'Pallet';
  String _pcid = '';
  String? _whse, _reason;
  bool _our = false, _hold = false;
  final _remarks = TextEditingController();

  @override
  void initState() {
    super.initState();
    _bloc.add(LineOpened(widget.id, widget.poLine));
  }

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  void _scan(String c) => setState(() {
        c = c.trim().toUpperCase();
        if (_target == 'Bin') {
          _bin = c;
          _target = 'Pallet';
        } else {
          _pcid = c;
        }
      });

  Future<void> _pickWarehouse(List<String> all) async {
    final w = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => ListView(shrinkWrap: true, children: [
        ListTile(title: const Text('From the bin (Epicor decides)', style: T.strong), onTap: () => Navigator.pop(c, '')),
        for (final w in all) ListTile(title: Text(w, style: T.monoSmall), selected: w == _whse, onTap: () => Navigator.pop(c, w)),
      ]),
    );
    if (w != null) setState(() => _whse = w.isEmpty ? null : w);
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<ReceivingBloc, ReceivingState>(
        listenWhen: (p, n) => n.result != p.result && n.result?.asnId == widget.id && n.result?.what == 'line',
        listener: (context, s) => _onResult(context, s.result!, 'Received ${_line?.part}.', then: () => context.pop()),
        builder: (context, s) {
          final l = _line;
          if (l == null) return _Missing(widget.id, s);
          final uom = l.converts && _our ? l.uom : l.askUom;
          return ScanListener(
            onScan: _scan,
            child: AppPage(
              top: ModuleHead(kicker: 'Receive · ${widget.id}', title: l.part, close: true),
              actions: [
                Row(children: [
                  IconSquare(Icons.photo_camera_outlined, size: 72, tooltip: 'Scan ${_target.toLowerCase()} with camera', onPressed: () async {
                    final v = await scanWithCamera(context, prompt: 'Scan the ${_target.toLowerCase()}');
                    if (v != null) _scan(v);
                  }),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PrimaryButton('Receive $_qty $uom', busy: s.busy == '${widget.id}/line', onPressed: () {
                      _bloc.add(LineReceived(widget.id, l.poLine, ReceiveInput(
                        qty: _qty, ourBasis: l.converts && _our, bin: _bin, pcid: _pcid, warehouse: _whse,
                        hold: _hold, reason: _hold ? (_reason ?? '') : '', remarks: _remarks.text.trim(),
                      )));
                    }),
                  ),
                ]),
              ],
              children: [
                PaperCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.desc, style: T.strong),
                    const SizedBox(height: 4),
                    Text('ASN ${_q(l.orderQty)} ${l.askUom} · got ${_q(l.receivedQty)}', style: T.monoSmall),
                    if (l.converts && l.factor > 0) Text('1 ${l.supplierUom} = ${_q(l.factor)} ${l.uom}', style: T.body.copyWith(fontSize: 13)),
                  ]),
                ),
                const SizedBox(height: 16),
                if (l.converts) ...[
                  ChoiceRow(label: 'Count in', options: [l.supplierUom, l.uom], selected: _our ? l.uom : l.supplierUom, onSelected: (u) => setState(() {
                    final our = u == l.uom;
                    if (our != _our && l.factor > 0) _qty = (our ? _qty * l.factor : _qty / l.factor).round();
                    _our = our;
                  })),
                  const SizedBox(height: 12),
                ],
                QtyStepper(value: _qty, uom: uom, onChanged: (v) => setState(() => _qty = v)),
                const SizedBox(height: 16),
                ChoiceRow(label: 'Next scan fills', options: const ['Bin', 'Pallet'], selected: _target, onSelected: (v) => setState(() => _target = v)),
                const SizedBox(height: 12),
                StatusBoard(rows: [
                  BoardRow('Unloaded at', _bin.isEmpty ? 'SCAN BIN' : _bin, highlight: _target == 'Bin'),
                  BoardRow('Pallet', _pcid.isEmpty ? 'SCAN PALLET' : _pcid, highlight: _target == 'Pallet'),
                  BoardRow('Warehouse', _whse ?? 'From bin'),
                  BoardRow('Lot', l.lot.isEmpty ? '–' : l.lot),
                  if (l.batch.isNotEmpty) BoardRow('Batch', l.batch),
                ]),
                const SizedBox(height: 12),
                if (s.pallets.isNotEmpty) ...[
                  ChipChoice(label: 'Or start a new pallet', options: [for (final p in s.pallets) '${p.$1} · ${p.$2}'], selected: null, onSelected: (v) => setState(() => _pcid = s.pallets.firstWhere((p) => '${p.$1} · ${p.$2}' == v).$2)),
                  const SizedBox(height: 12),
                ],
                if (s.warehouses.isNotEmpty) ...[SecondaryButton('Change warehouse', onPressed: () => _pickWarehouse(s.warehouses)), const SizedBox(height: 12)],
                PaperCard(
                  padding: EdgeInsets.zero,
                  child: CheckboxListTile(
                    value: _hold,
                    onChanged: (v) => setState(() => _hold = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Hold for quality check', style: T.strong),
                  ),
                ),
                if (_hold && s.qualityReasons.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ChipChoice(label: 'Why', options: s.qualityReasons, selected: _reason, onSelected: (v) => setState(() => _reason = v)),
                ],
                const SizedBox(height: 16),
                BoxField(label: 'Remarks', controller: _remarks, lines: 2),
              ],
            ),
          );
        },
      );
}

/// M07/M08 · Photos (sent to Epicor attachments) and the receipt checklist.
class AsnInfoScreen extends StatefulWidget {
  const AsnInfoScreen({super.key, required this.id});
  final String id;
  @override
  State<AsnInfoScreen> createState() => _AsnInfoScreenState();
}

class _AsnInfoScreenState extends State<AsnInfoScreen> {
  late final ReceivingBloc _bloc = context.read<ReceivingBloc>();
  late final Map<String, dynamic> _head = _bloc.state.byId(widget.id)?.head ?? {};
  late final _first = TextEditingController(text: '${_head['VS_FirstTemp_c'] ?? ''}');
  late final _last = TextEditingController(text: '${_head['VS_LastTemp_c'] ?? ''}');
  late final _logger = TextEditingController(text: '${_head['VS_DataLogger_c'] ?? ''}');
  late final _checks = {for (final k in ReceivingRepo.checks.keys) k: _head[k] == true};
  // v1 stores "rejected" in VS_VehicleAccept_c.
  late String _vehicle = _head['VS_VehicleCancelled_c'] == true ? 'Cancelled' : _head['VS_VehicleAccept_c'] == true ? 'Rejected' : 'Accepted';
  late final _reason = TextEditingController(text: '${_head['VS_VehicleRejectedReason_c'] ?? ''}');

  // Design tile → v1 photo category (code in the file name, label on the attachment).
  static const _tiles = [('Truck', Icons.local_shipping_outlined, 'ContainerPhoto', 'Container Photo'), ('Seal', Icons.lock_outline, 'SealNumber', 'Seal Number'), ('Goods', Icons.inventory_2_outlined, 'Product', 'Product')];

  @override
  void initState() {
    super.initState();
    _bloc.add(InfoOpened(widget.id));
  }

  @override
  void dispose() {
    for (final c in [_first, _last, _logger, _reason]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _snap(String code, String label) async {
    final p = await captureProof();
    if (p != null) _bloc.add(PhotoTaken(widget.id, code, label, p));
  }

  void _save() => _bloc.add(InfoSaved(widget.id, {
        'VS_FirstTemp_c': _first.text.trim(),
        'VS_LastTemp_c': _last.text.trim(),
        'VS_DataLogger_c': _logger.text.trim(),
        ..._checks,
        'VS_DockInTime_c': _head['VS_DockInTime_c'] ?? DateTime.now().toIso8601String(),
        'VS_VehicleCancelled_c': _vehicle == 'Cancelled',
        'VS_VehicleAccept_c': _vehicle == 'Rejected',
        'VS_VehicleRejectedReason_c': _vehicle == 'Accepted' ? '' : _reason.text.trim(),
      }));

  void _preview(BuildContext context, (Attachment, dynamic) p) => showDialog<void>(
        context: context,
        builder: (c) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(p.$1.name, style: T.monoSmall, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 12),
              Flexible(
                child: p.$1.isImage
                    ? Image.memory(p.$2, fit: BoxFit.contain, errorBuilder: (_, _, _) => const Text("Can't show this file here.", style: T.body))
                    : const Text('This is a document (PDF). Open it in Epicor to read it.', style: T.body),
              ),
              const SizedBox(height: 12),
              SecondaryButton('Close', onPressed: () => Navigator.pop(c)),
            ]),
          ),
        ),
      ).then((_) => _bloc.add(const PreviewClosed()));

  @override
  Widget build(BuildContext context) => MultiBlocListener(
        listeners: [
          BlocListener<ReceivingBloc, ReceivingState>(
            listenWhen: (p, n) => n.preview != null && n.preview != p.preview,
            listener: (context, s) => _preview(context, s.preview!),
          ),
          BlocListener<ReceivingBloc, ReceivingState>(
            listenWhen: (p, n) => n.result != p.result && (n.result?.asnId == widget.id || n.result?.what == 'view'),
            listener: (context, s) {
              final r = s.result!;
              if (r.what == 'info') _onResult(context, r, 'Checklist saved.', then: () => context.pop());
              if (r.what == 'photo') _onResult(context, r, 'Photo sent to Epicor.');
              if (r.what == 'view' && r.refused != null) _refused(context, r.refused!);
            },
          ),
        ],
        child: BlocBuilder<ReceivingBloc, ReceivingState>(builder: _body),
      );

  Widget _body(BuildContext context, ReceivingState s) {
          final a = s.byId(widget.id);
          if (a == null) return _Missing(widget.id, s);
          return AppPage(
            top: ModuleHead(kicker: 'Photos and info', title: a.id, close: true),
            actions: [PrimaryButton('Save', busy: s.busy == '${a.id}/info', onPressed: _save)],
            children: [
              const Text('PHOTOS', style: T.eyebrow),
              const SizedBox(height: 8),
              Row(children: [
                for (final (i, t) in _tiles.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: TileButton(t.$1, t.$2, onPressed: s.busy == '${a.id}/photo' ? null : () => _snap(t.$3, t.$4)))],
              ]),
              const SizedBox(height: 8),
              Text('${a.attachments.length} on Epicor${a.photosWaiting > 0 ? ' · ${a.photosWaiting} waiting to sync' : ''}', style: T.body.copyWith(fontSize: 13)),
              for (final att in a.attachments)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(att.isImage ? Icons.image_outlined : Icons.description_outlined, color: C.ink),
                  title: Text(att.name, style: T.monoSmall.copyWith(fontSize: 13), overflow: TextOverflow.ellipsis),
                  subtitle: att.desc.isEmpty ? null : Text(att.desc, style: T.body.copyWith(fontSize: 12)),
                  onTap: () => _bloc.add(AttachmentOpened(att)),
                ),
              const SizedBox(height: 20),
              Row(children: [
                Expanded(child: BoxField(label: 'First temp °C', controller: _first, mono: true)),
                const SizedBox(width: 8),
                Expanded(child: BoxField(label: 'Last temp °C', controller: _last, mono: true)),
              ]),
              const SizedBox(height: 16),
              BoxField(label: 'Data logger', controller: _logger),
              const SizedBox(height: 20),
              const Text('CHECKLIST', style: T.eyebrow),
              const SizedBox(height: 8),
              PaperCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (final e in ReceivingRepo.checks.entries)
                    CheckboxListTile(
                      dense: true,
                      value: _checks[e.key],
                      onChanged: (v) => setState(() => _checks[e.key] = v ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(e.value, style: T.strong.copyWith(fontSize: 14)),
                    ),
                ]),
              ),
              const SizedBox(height: 20),
              ChoiceRow(label: 'Vehicle', options: const ['Accepted', 'Rejected', 'Cancelled'], selected: _vehicle, onSelected: (v) => setState(() => _vehicle = v)),
              if (_vehicle != 'Accepted') ...[
                const SizedBox(height: 12),
                s.rejectReasons.isEmpty
                    ? BoxField(label: 'Reason', controller: _reason)
                    : ChipChoice(label: 'Reason', options: s.rejectReasons, selected: _reason.text, onSelected: (v) => setState(() => _reason.text = v)),
              ],
            ],
          );
  }
}
