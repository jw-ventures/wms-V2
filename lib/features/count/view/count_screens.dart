import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/epicor/epicor_client.dart';
import '../../../core/scan.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/fields.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/task_widgets.dart';
import '../../modules/view/outbound.dart' show ModuleHead;
import '../bloc/count_bloc.dart';
import '../data/count_repo.dart';

String _q(num n) => n == n.roundToDouble() ? '${n.round()}' : '$n';
String _hand(CountRow r, {bool audit = false}) => '/m/count/hand?row=${Uri.encodeQueryComponent(r.key1)}${audit ? '&audit=1' : ''}';

/// Loads the work orders from Epicor once per visit (sample data otherwise).
void _refresh(BuildContext context, CountBloc b) {
  if (context.read<EpicorClient>().signedIn) b.add(const CountTasksRequested());
}

const _spinner = Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()));

/// More than one work order assigned: pick one.
class _Chooser extends StatelessWidget {
  const _Chooser(this.bloc, this.s, this.kicker);
  final CountBloc bloc;
  final CountState s;
  final String kicker;

  @override
  Widget build(BuildContext context) => AppPage(top: ModuleHead(kicker: kicker, title: 'Pick a count'), children: [
        if (s.loading) _spinner,
        if (!s.loading) Board(columns: const ['Work order', 'Whse'], flex: const [2, 1], rows: [for (final t in s.tasks) BoardLine(title: t.id, cells: [t.whs], onTap: () => bloc.add(CountTaskOpened(t.id)))]),
        ErrorLine(s.error),
      ]);
}

/// M11 · Count list (blind): bins of the open work order.
class CountListScreen extends StatefulWidget {
  const CountListScreen({super.key});
  @override
  State<CountListScreen> createState() => _CountListScreenState();
}

class _CountListScreenState extends State<CountListScreen> {
  @override
  void initState() {
    super.initState();
    _refresh(context, context.read<CountBloc>());
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<CountBloc, CountState>(builder: (context, s) {
        final t = s.task;
        if (t == null) return _Chooser(context.read<CountBloc>(), s, 'Cycle count · blind');
        final bins = s.bins;
        final now = bins.where((b) => !s.binDone(b)).firstOrNull;
        void finish() {
          context.read<CountBloc>().add(const CountFinished());
          context.pop();
        }

        return AppPage(
          top: ModuleHead(kicker: 'Cycle count · blind', title: t.id),
          actions: [
            if (now != null) ...[
              PrimaryButton('Count $now', arrow: true, onPressed: () => context.push('/m/count/sweep?bin=${Uri.encodeQueryComponent(now)}')),
              SecondaryButton('Finish count', onPressed: finish),
            ] else
              PrimaryButton('Finish count', onPressed: s.loading ? null : finish),
          ],
          children: [
            if (s.loading) _spinner,
            Board(
              top: StatsRow([('${bins.where(s.binDone).length}/${bins.length}', 'bins counted'), (t.whs, 'warehouse'), ('${s.rows.length}', 'lines')]),
              columns: const ['Bin · route', 'Status'],
              flex: const [2, 1],
              rows: [
                for (final b in bins)
                  BoardLine(title: b, cells: [s.binDone(b) ? 'Counted ✓' : b == now ? 'NOW' : 'To count'], now: b == now, onTap: () => context.push('/m/count/sweep?bin=${Uri.encodeQueryComponent(b)}')),
              ],
            ),
            ErrorLine(s.error),
            const SizedBox(height: 8),
            Text("Blind count: you won't see what the system expects.", style: T.body.copyWith(fontSize: 13)),
          ],
        );
      });
}

/// M11 · Bin count. Counts come from scans (wedge or camera); RFID needs a
/// reader SDK that this device doesn't have yet.
class RfidSweepScreen extends StatelessWidget {
  const RfidSweepScreen({super.key, required this.bin});
  final String bin;

  @override
  Widget build(BuildContext context) => BlocBuilder<CountBloc, CountState>(builder: (context, s) {
        final bloc = context.read<CountBloc>();
        final lines = s.inBin(bin);
        final scanned = lines.fold(0, (n, r) => n + (s.counts[r.key1] ?? 0));
        void scan(String code) {
          // A pallet holds many units: open it to type the total.
          final p = lines.where((r) => r.pallet.isNotEmpty && r.pallet == code).firstOrNull;
          if (p != null) {
            context.push(_hand(p));
          } else {
            bloc.add(CountScanned(bin, code));
          }
        }

        return ScanListener(
          onScan: scan,
          child: AppPage(
            top: ModuleHead(kicker: '${s.task?.id ?? ''} · bin ${s.bins.indexOf(bin) + 1} of ${s.bins.length}', title: bin),
            actions: [
              ScanButtons(label: 'Scan item', onCamera: () async {
                final v = await scanWithCamera(context, prompt: 'Scan an item in $bin');
                if (v != null) scan(v);
              }),
              PrimaryButton('Save count for this bin', onPressed: lines.any((r) => s.counts.containsKey(r.key1)) ? () {
                        bloc.add(BinSaved(bin));
                        context.pop();
                      }
                    : null),
            ],
            children: [
              const TitleBlock(title: 'Count the bin', hindi: 'बिन गिनें', body: 'Scan each item, or tap a line to type the total.'),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Expanded(child: Text('ITEMS SCANNED', style: T.eyebrow.copyWith(color: C.boardLabel))), const Tag('RFID · needs reader', color: C.boardLabel)]),
                  Semantics(liveRegion: true, child: Text('$scanned', style: T.value.copyWith(color: Colors.white, fontSize: 48))),
                  const SizedBox(height: 8),
                  Board(columns: const ['Part found', 'Count'], flex: const [3, 1], rows: [
                    for (final r in lines)
                      BoardLine(
                        title: r.part,
                        sub: r.isNew ? r.desc : [r.lot, r.pallet].where((x) => x.isNotEmpty).join(' · '),
                        cells: ['${s.counts[r.key1] ?? (r.done ? _q(r.counted) : '–')}'],
                        now: r.isNew,
                        onTap: () => context.push(_hand(r)),
                      ),
                  ]),
                ]),
              ),
              ErrorLine(s.error),
            ],
          ),
        );
      });
}

/// M12 · Count by hand (and the auditor's verify): the total for one line.
class CountByHandScreen extends StatefulWidget {
  const CountByHandScreen({super.key, this.rowKey, this.audit = false});
  final String? rowKey;
  final bool audit;
  @override
  State<CountByHandScreen> createState() => _CountByHandScreenState();
}

class _CountByHandScreenState extends State<CountByHandScreen> {
  late final CountBloc _b;
  CountRow? _row;
  int _qty = 0;
  final _ctl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _b = widget.audit ? context.read<AuditBloc>() : context.read<CountBloc>();
    _row = _b.state.row(widget.rowKey) ?? _b.state.rows.firstOrNull;
    final r = _row;
    if (r != null) _qty = _b.state.counts[r.key1] ?? (widget.audit || r.done ? r.counted.round() : 0);
    _ctl.text = '$_qty';
    _ctl.addListener(() {
      final v = int.tryParse(_ctl.text);
      if (v != null && v != _qty) setState(() => _qty = v);
    });
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _set(int v) {
    setState(() => _qty = v);
    _ctl.text = '$v';
  }

  @override
  Widget build(BuildContext context) {
    final r = _row;
    if (r == null) return const AppPage(top: ModuleHead(kicker: 'Count by hand', title: '–'), children: [TitleBlock(title: 'Nothing to count', body: 'Open a count first.')]);
    return ScanListener(
      onScan: (c) {
        if (r.matches(c)) _set(_qty + 1);
      },
      child: AppPage(
        top: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(children: [IconSquare(Icons.chevron_left, tooltip: 'Back', onPressed: () => context.pop()), const SizedBox(width: 12), Expanded(child: Text('${r.wo}  ·  ${r.bin}', style: T.monoSmall))]),
        ),
        actions: [
          PrimaryButton(widget.audit ? 'Save audit · $_qty' : 'Set count to $_qty', onPressed: () {
            _b.add(widget.audit ? AuditSaved(r.key1, _qty) : CountSet(r.key1, _qty));
            context.pop();
          }),
        ],
        children: [
          TitleBlock(eyebrow: widget.audit ? 'Verify' : 'Count by hand', title: 'How many?', hindi: 'कितने हैं?'),
          const SizedBox(height: 16),
          PaperCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.isNew ? 'PART · NEW IN THIS BIN' : 'PART', style: T.eyebrow),
              Text(r.part, style: T.value),
              Text([r.desc, if (r.lot.isNotEmpty) 'Lot ${r.lot}', if (r.pallet.isNotEmpty) 'Pallet ${r.pallet}'].where((x) => x.isNotEmpty).join(' · '), style: T.body),
              if (widget.audit) Text('System ${_q(r.sys)} · counted ${_q(r.counted)}', style: T.strong),
            ]),
          ),
          const SizedBox(height: 16),
          QtyStepper(value: _qty, uom: r.uom, onChanged: _set),
          const SizedBox(height: 12),
          BoxField(label: 'Or type the total', controller: _ctl, mono: true, keyboard: TextInputType.number),
          const SizedBox(height: 10),
          Text('Tip: scan each item to count +1, or type the total.', style: T.body.copyWith(fontSize: 13)),
        ],
      ),
    );
  }
}

/// M13 · Auditor: system vs counted, differences only.
class AuditorScreen extends StatefulWidget {
  const AuditorScreen({super.key});
  @override
  State<AuditorScreen> createState() => _AuditorScreenState();
}

class _AuditorScreenState extends State<AuditorScreen> {
  @override
  void initState() {
    super.initState();
    _refresh(context, context.read<AuditBloc>());
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<AuditBloc, CountState>(builder: (context, s) {
        final bloc = context.read<AuditBloc>();
        final t = s.task;
        if (t == null) return _Chooser(bloc, s, 'Audit');
        final diffs = s.diffs;
        final next = diffs.firstOrNull;
        final match = s.rows.where((r) => r.counted == r.sys).length;
        void finish() {
          bloc.add(const CountFinished());
          context.pop();
        }

        return ScanListener(
          onScan: (code) {
            final hit = s.rows.where((r) => r.matches(code)).firstOrNull;
            if (hit != null) {
              context.push(_hand(hit, audit: true));
            } else {
              bloc.add(AuditLookedUp(code));
            }
          },
          child: AppPage(
            top: ModuleHead(kicker: 'Audit · ${t.whs}', title: t.id),
            actions: [
              if (next != null) ...[
                PrimaryButton('Verify ${next.bin}', arrow: true, onPressed: () => context.push(_hand(next, audit: true))),
                SecondaryButton('Finish audit', onPressed: finish),
              ] else
                PrimaryButton('Finish audit', onPressed: s.loading ? null : finish),
            ],
            children: [
              if (s.loading) _spinner,
              Board(
                top: StatsRow([('${s.rows.length}', 'lines'), ('$match', 'match'), ('${diffs.length}', 'to verify')]),
                columns: const ['Bin · part', 'Sys', 'Cnt', 'Diff'],
                flex: const [3, 1, 1, 1],
                rows: [
                  for (final (i, r) in diffs.indexed)
                    BoardLine(title: r.bin, sub: r.part, cells: [_q(r.sys), _q(r.counted), '${r.counted > r.sys ? '+' : ''}${_q(r.counted - r.sys)}'], now: i == 0, onTap: () => context.push(_hand(r, audit: true))),
                ],
              ),
              ErrorLine(s.error),
              const SizedBox(height: 8),
              Text("$match matching lines are hidden. You see the system quantity; the counter didn't. Scan a label to find any line.", style: T.body.copyWith(fontSize: 13)),
            ],
          ),
        );
      });
}
