import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/epicor/epicor_client.dart';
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
import '../bloc/lookup_bloc.dart';
import '../data/lookup_repo.dart';

LookupRepo _repo(BuildContext c) => LookupRepo(c.read<EpicorClient>(), c.read<SessionStore>());
String _n(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);
Set<String> _distinct(Iterable<String> xs) => {for (final x in xs) if (x.isNotEmpty) x};

/// 21 · Scan result: what the code is in Epicor, and what to do next.
/// A scanned task id opens the task instead.
class ScanResultScreen extends StatelessWidget {
  const ScanResultScreen({super.key, required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    final c = code.trim().toUpperCase();
    final task = context.read<MockRepo>().tasks.where((t) => t.id == c).firstOrNull;
    if (task != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => context.pushReplacement('/task/${task.id}'));
      return const Scaffold(backgroundColor: C.paper);
    }
    return BlocProvider(create: (ctx) => LookupBloc(_repo(ctx))..add(CodeLookedUp(c)), child: _ScanResultView(c));
  }
}

class _ScanResultView extends StatelessWidget {
  const _ScanResultView(this.code);
  final String code;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<LookupBloc>().state;
    final r = s.result;
    Widget page(String title, List<BoardRow> rows, {Widget? tag, Widget? primary, List<(String, IconData, String)> tiles = const [], Widget? note}) => AppPage(
          top: const ListHeader('You scanned', close: true),
          actions: [?primary],
          children: [
            StatusBoard(title: title, tag: tag, rows: [BoardRow(title.split(' ').first, code, stacked: true), ...rows]),
            const SizedBox(height: 12),
            if (tiles.isNotEmpty)
              Row(children: [
                for (final (i, (label, icon, path)) in tiles.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: TileButton(label, icon, onPressed: () => context.push(path)))],
              ]),
            ?note,
          ],
        );

    if (!s.searched || s.busy) return page('Code · looking up', const [], note: const LinearProgressIndicator(color: C.signal));
    if (s.error != null) {
      return page('Code · scan', const [],
          note: WarnBox(title: "Couldn't look this up", body: s.error!),
          primary: PrimaryButton('Try again', onPressed: () => context.read<LookupBloc>().add(CodeLookedUp(code))));
    }
    if (s.notFound || r == null) {
      return page('Unknown · scan', const [],
          note: Text("This code isn't a bin, pallet, part or task we know.", style: T.body),
          primary: PrimaryButton('Scan again', arrow: true, onPressed: () => context.pushReplacement('/scan')));
    }
    final rows = r.rows;
    final parts = _distinct(rows.map((x) => x.part));
    final qty = '${_n(r.total)} ${r.uom}'.trim();
    final enc = Uri.encodeQueryComponent(code);
    return switch (r.kind) {
      LookupKind.pallet => page('Pallet · scan', [
          BoardRow('Part', parts.length == 1 ? parts.first : '${parts.length} parts'),
          BoardRow('Qty', qty),
          BoardRow('Now at', rows.first.bin, highlight: true),
        ],
          primary: PrimaryButton('Put away', arrow: true, onPressed: () => context.pushReplacement('/m/putaway')),
          tiles: [('Move', Icons.swap_horiz, '/m/move?type=pallet'), ('Part info', Icons.info_outline, '/m/part?by=pallet&code=$enc')]),
      LookupKind.bin => page('Bin · scan', [
          BoardRow('Parts', '${parts.length}'),
          BoardRow('Units', qty),
          BoardRow('Pallets', '${_distinct(rows.map((x) => x.pcid)).length}', highlight: true),
        ],
          primary: PrimaryButton('Stock in this bin', arrow: true, onPressed: () => context.pushReplacement('/m/part?by=bin&code=$enc')),
          tiles: [('Move', Icons.swap_horiz, '/m/move?type=location'), ('Count', Icons.fact_check_outlined, '/m/counts')]),
      LookupKind.part => page('Part · scan', [
          BoardRow('Part', parts.join(', ')),
          if (rows.first.desc.isNotEmpty) BoardRow('Description', rows.first.desc),
          BoardRow('On hand', qty),
          if (r.pallet != null) BoardRow('On pallet', r.pallet!.pcid),
          BoardRow('Main bin', (rows.toList()..sort((a, b) => b.qty.compareTo(a.qty))).first.bin, highlight: true),
        ],
          tag: r.pallet == null || r.pallet!.status.isEmpty ? null : Tag(r.pallet!.status),
          primary: PrimaryButton('Part info', arrow: true, onPressed: () => context.pushReplacement('/m/part?by=part&code=$enc')),
          tiles: [('Move', Icons.swap_horiz, '/m/move?type=location'), ('Stock status', Icons.inventory_2_outlined, '/m/stock')]),
    };
  }
}

/// M20 · Part info: stock by product label, bin or pallet (v1 Part Information).
class PartInfoScreen extends StatelessWidget {
  const PartInfoScreen({super.key, this.code = '', this.by = LookupKind.part});
  final String code;
  final LookupKind by;

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (ctx) {
          final b = LookupBloc(_repo(ctx));
          if (code.isNotEmpty) b.add(CodeLookedUp(code, by));
          return b;
        },
        child: _PartInfoView(code, by),
      );
}

class _PartInfoView extends StatefulWidget {
  const _PartInfoView(this.code, this.by);
  final String code;
  final LookupKind by;
  @override
  State<_PartInfoView> createState() => _PartInfoViewState();
}

class _PartInfoViewState extends State<_PartInfoView> {
  late final _q = TextEditingController(text: widget.code);
  late LookupKind _by = widget.by;
  static const _labels = {LookupKind.part: 'Part', LookupKind.bin: 'Bin', LookupKind.pallet: 'Pallet'};

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _look() => context.read<LookupBloc>().add(CodeLookedUp(_q.text, _by));

  @override
  Widget build(BuildContext context) {
    final s = context.watch<LookupBloc>().state;
    final rows = s.result?.rows ?? const <BinStock>[];
    final parts = _distinct(rows.map((x) => x.part));
    return AppPage(
      top: const ListHeader('Part info', close: true),
      actions: [
        SecondaryButton('Stock status', onPressed: () => context.push('/m/stock')),
        PrimaryButton('Move this stock', arrow: true, onPressed: () => context.push('/m/move?type=${_by == LookupKind.pallet ? 'pallet' : 'location'}')),
      ],
      children: [
        ChoiceRow(options: _labels.values.toList(), selected: _labels[_by]!, onSelected: (v) {
          setState(() => _by = _labels.entries.firstWhere((e) => e.value == v).key);
          if (_q.text.trim().isNotEmpty) _look();
        }),
        const SizedBox(height: 12),
        _SearchField(controller: _q, label: _by == LookupKind.part ? 'Product label' : _labels[_by]!, onSubmit: _look),
        if (s.busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator(color: C.signal)),
        ErrorLine(s.error ?? (s.notFound ? 'Nothing in Epicor for this ${_labels[_by]!.toLowerCase()}.' : null)),
        if (rows.isNotEmpty) ...[
          const SizedBox(height: 16),
          if (parts.length == 1) ...[Text(parts.first, style: T.value.copyWith(fontSize: 28)), Text(rows.first.desc, style: T.body), const SizedBox(height: 16)],
          Board(
            top: StatsRow([(_n(s.result!.total), 'on hand'), ('${_distinct(rows.map((x) => x.bin)).length}', 'bins'), ('${_distinct(rows.map((x) => x.pcid)).length}', 'pallets')]),
            columns: const ['Bin', 'Lot', 'Qty'],
            flex: const [2, 1, 1],
            rows: [for (final b in rows) BoardLine(title: b.bin, sub: parts.length > 1 ? b.part : (b.pcid.isEmpty ? null : b.pcid), cells: [b.lot, _n(b.qty)])],
          ),
        ],
      ],
    );
  }
}

/// Mono search box with a camera button, as on the old Stock status.
class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.label, required this.onSubmit});
  final TextEditingController controller;
  final String label;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: TextField(
            controller: controller,
            onSubmitted: (_) => onSubmit(),
            textInputAction: TextInputAction.search,
            textCapitalization: TextCapitalization.characters,
            style: T.monoSmall,
            decoration: _box(label),
          ),
        ),
        const SizedBox(width: 8),
        IconSquare(Icons.qr_code_scanner, dark: true, size: 64, tooltip: 'Scan $label', onPressed: () async {
          final v = await scanWithCamera(context);
          if (v == null) return;
          controller.text = v;
          onSubmit();
        }),
      ]);
}

InputDecoration _box(String label) => InputDecoration(
      labelText: label,
      filled: true,
      fillColor: C.card,
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.ink, width: 1.5)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.ink, width: 2)),
    );

/// M21 · Stock status: v1's customer / part / warehouse / batch filters,
/// then one row per bin and lot (VS_StockStatus_NEW_App).
class StockStatusScreen extends StatelessWidget {
  const StockStatusScreen({super.key, this.tab = false});
  final bool tab;

  @override
  Widget build(BuildContext context) => BlocProvider(create: (ctx) => StockBloc(_repo(ctx))..add(const StockOpened()), child: _StockView(tab));
}

class _StockView extends StatefulWidget {
  const _StockView(this.tab);
  final bool tab;
  @override
  State<_StockView> createState() => _StockViewState();
}

class _StockViewState extends State<_StockView> {
  final _customer = TextEditingController(), _part = TextEditingController(), _warehouse = TextEditingController(), _batch = TextEditingController();

  @override
  void dispose() {
    for (final c in [_customer, _part, _warehouse, _batch]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _pick(String label, TextEditingController c, List<(String, String)> items, [ValueChanged<String?>? onSelected]) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: DropdownMenu<String>(
          controller: c,
          label: Text(label),
          expandedInsets: EdgeInsets.zero,
          enableFilter: true,
          requestFocusOnTap: true,
          menuHeight: 320,
          textStyle: T.monoSmall,
          onSelected: onSelected,
          dropdownMenuEntries: [for (final (v, d) in items) DropdownMenuEntry(value: v, label: v, labelWidget: Text(d.isEmpty ? v : '$v · $d'))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = context.watch<StockBloc>().state;
    final bloc = context.read<StockBloc>();
    return AppPage(
      top: ListHeader('Stock status', back: !widget.tab),
      actions: [
        PrimaryButton('Show stock', arrow: true, busy: s.busy, onPressed: () => bloc.add(StockSearched(customer: _customer.text.trim(), part: _part.text.trim(), warehouse: _warehouse.text.trim(), batch: _batch.text.trim()))),
      ],
      children: [
        _pick('Customer', _customer, [for (final c in s.customers) (c, '')], (v) {
          _part.clear();
          bloc.add(StockCustomerPicked(v ?? ''));
        }),
        _pick('Part', _part, s.parts),
        _pick('Warehouse', _warehouse, s.warehouses),
        TextField(controller: _batch, textCapitalization: TextCapitalization.characters, style: T.monoSmall, decoration: _box('Batch')),
        ErrorLine(s.error),
        if (s.searched) ...[
          const SizedBox(height: 12),
          Board(
            top: StatsRow([(_n(s.rows.fold(0.0, (a, r) => a + r.qty)), 'on hand'), ('${_distinct(s.rows.map((r) => r.bin)).length}', 'bins')]),
            columns: const ['Bin', 'Part', 'Qty'],
            flex: const [2, 2, 1],
            rows: [
              for (final r in s.rows)
                BoardLine(
                  title: r.bin,
                  sub: r.batch.isEmpty && r.customer.isEmpty ? null : [r.batch, r.customer].where((x) => x.isNotEmpty).join(' · '),
                  cells: [r.part, _n(r.qty)],
                  onTap: () => context.push('/m/part?by=bin&code=${Uri.encodeQueryComponent(r.bin)}'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
