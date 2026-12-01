import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../../../widgets/task_widgets.dart';
import 'outbound.dart' show ModuleHead;

// ponytail: sample bins for counts/audit until Epicor cycle-count (CCHdr/CCDtl) calls land in phase 3 wiring.
const _countBins = ['C3-B-30-A', 'C3-B-30-B', 'C3-B-31-A', 'C3-B-31-B', 'C3-B-32-A', 'C3-B-32-B', 'C3-B-32-C', 'C3-B-32-D'];

/// M11 · Count list (blind)
class CountListScreen extends StatelessWidget {
  const CountListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const now = 5;
    return AppPage(
      top: const ModuleHead(kicker: 'Cycle count · blind', title: 'CC-118'),
      actions: [PrimaryButton('Count ${_countBins[now]}', arrow: true, onPressed: () => context.push('/m/count/sweep?bin=${_countBins[now]}'))],
      children: [
        Board(
          top: const StatsRow([('5/12', 'bins counted'), ('C3', 'zone'), ('13:00', 'due')]),
          columns: const ['Bin · route', 'Status'],
          flex: const [2, 1],
          rows: [
            for (final (i, b) in _countBins.indexed)
              BoardLine(title: b, cells: [i < now ? 'Counted ✓' : i == now ? 'NOW' : 'To count'], now: i == now, onTap: i >= now ? () => context.push('/m/count/sweep?bin=$b') : null),
          ],
        ),
        const SizedBox(height: 8),
        Text("Blind count: you won't see what the system expects.", style: T.body.copyWith(fontSize: 13)),
      ],
    );
  }
}

/// M11 · RFID bin sweep: live tag counter; the unexpected part is the orange row.
class RfidSweepScreen extends StatefulWidget {
  const RfidSweepScreen({super.key, required this.bin});
  final String bin;
  @override
  State<RfidSweepScreen> createState() => _RfidSweepScreenState();
}

class _RfidSweepScreenState extends State<RfidSweepScreen> {
  // Simulated reader until the handheld RFID SDK is wired.
  int _tags = 0;
  Timer? _t;

  void _sweep() {
    _t?.cancel();
    setState(() => _tags = 0);
    _t = Timer.periodic(const Duration(milliseconds: 150), (t) {
      if (_tags >= 13) return t.cancel();
      setState(() => _tags++);
    });
  }

  @override
  void initState() {
    super.initState();
    _sweep();
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppPage(
        top: ModuleHead(kicker: 'CC-118 · bin 6 of 12', title: widget.bin),
        actions: [
          Row(children: [
            Expanded(child: SecondaryButton('Add by hand', onPressed: () => context.push('/m/count/hand?bin=${widget.bin}'))),
            const SizedBox(width: 8),
            Expanded(child: SecondaryButton('Sweep again', onPressed: _sweep)),
          ]),
          PrimaryButton('Save count for this bin', onPressed: () => context.pop()),
        ],
        children: [
          const TitleBlock(title: 'Sweep the bin', hindi: 'बिन स्वीप करें', body: 'Hold the trigger and move slowly along the bin.'),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('TAGS READ', style: T.eyebrow.copyWith(color: C.boardLabel)),
              Semantics(liveRegion: true, child: Text('$_tags', style: T.value.copyWith(color: Colors.white, fontSize: 48))),
              const SizedBox(height: 8),
              Board(columns: const ['Part found', 'Count'], flex: const [3, 1], rows: [
                BoardLine(title: 'JW-PT-88213', sub: 'Hex bolt M10×40', cells: ['${min(_tags, 12)}']),
                if (_tags > 12) const BoardLine(title: 'JW-PT-40211', sub: 'Not usually in this bin', cells: ['1'], now: true),
              ]),
            ]),
          ),
          const SizedBox(height: 8),
          Text('Untagged items? Count them by hand after the sweep.', style: T.body.copyWith(fontSize: 13)),
        ],
      );
}

/// M12 · Count by hand / add item
class CountByHandScreen extends StatefulWidget {
  const CountByHandScreen({super.key, required this.bin});
  final String bin;
  @override
  State<CountByHandScreen> createState() => _CountByHandScreenState();
}

class _CountByHandScreenState extends State<CountByHandScreen> {
  int _qty = 25;

  @override
  Widget build(BuildContext context) => AppPage(
        top: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(children: [IconSquare(Icons.chevron_left, tooltip: 'Back', onPressed: () => context.pop()), const SizedBox(width: 12), Expanded(child: Text('CC-118  ·  ${widget.bin}', style: T.monoSmall))]),
        ),
        actions: [PrimaryButton('Add $_qty to count', onPressed: () => context.pop())],
        children: [
          const TitleBlock(eyebrow: 'Count by hand', title: 'How many?', hindi: 'कितने हैं?'),
          const SizedBox(height: 16),
          const PaperCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('PART · SCANNED', style: T.eyebrow),
              Text('JW-PT-40211', style: T.value),
              Text('Washer M10, zinc · no RFID tag', style: T.body),
            ]),
          ),
          const SizedBox(height: 16),
          QtyStepper(value: _qty, onChanged: (v) => setState(() => _qty = v)),
          const SizedBox(height: 10),
          Text('Tip: scan each item to count +1, or type the total.', style: T.body.copyWith(fontSize: 13)),
        ],
      );
}

/// M13 · Auditor: system vs counted, differences only.
class AuditorScreen extends StatelessWidget {
  const AuditorScreen({super.key});
  static const _diffs = [('C3-B-32-B', 'JW-PT-88213', 14, 12), ('C3-B-30-A', 'JW-PT-11007', 20, 18), ('C3-B-32-B', 'JW-PT-40211', 0, 25)];

  @override
  Widget build(BuildContext context) => AppPage(
        top: const ModuleHead(kicker: 'Audit · counted by JWL166', title: 'CC-118'),
        actions: [
          SecondaryButton('Send back for recount', onPressed: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sent back to the counter.')))),
          PrimaryButton('Verify ${_diffs.first.$1}', arrow: true, onPressed: () => context.push('/m/count/sweep?bin=${_diffs.first.$1}')),
        ],
        children: [
          Board(
            top: const StatsRow([('12', 'bins'), ('9', 'match'), ('3', 'to verify')]),
            columns: const ['Bin · part', 'Sys', 'Cnt', 'Diff'],
            flex: const [3, 1, 1, 1],
            rows: [
              for (final (i, (b, p, sys, cnt)) in _diffs.indexed)
                BoardLine(title: b, sub: p, cells: ['$sys', '$cnt', '${cnt - sys > 0 ? '+' : ''}${cnt - sys}'], now: i == 0),
            ],
          ),
          const SizedBox(height: 8),
          Text("9 matching bins are hidden. You see the system quantity; the counter didn't.", style: T.body.copyWith(fontSize: 13)),
        ],
      );
}

/// Find item (RFID locator): 10-bar strength meter.
class FindItemScreen extends StatefulWidget {
  const FindItemScreen({super.key, this.code = 'P-00412'});
  final String code;
  @override
  State<FindItemScreen> createState() => _FindItemScreenState();
}

class _FindItemScreenState extends State<FindItemScreen> {
  int _strength = 3;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    // Simulated signal until the RFID SDK is wired.
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _strength = (_strength + Random().nextInt(3) - 0).clamp(1, 10)));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppPage(
        top: ModuleHead(kicker: 'Find · pallet', title: widget.code, close: true),
        actions: [PrimaryButton('Found it · scan pallet', onPressed: () => context.pushReplacement('/scan/result?code=${widget.code}'))],
        children: [
          TitleBlock(title: _strength > 7 ? 'Very close' : _strength > 4 ? 'Getting warmer' : 'Keep looking', hindi: 'आप पास हैं', body: 'Hold the trigger and point the device around you.'),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
            child: Column(children: [
              Semantics(
                label: 'Signal $_strength of 10',
                excludeSemantics: true,
                child: SizedBox(
                  height: 160,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (var i = 1; i <= 10; i++)
                      Expanded(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          height: 30.0 + i * 13,
                          decoration: BoxDecoration(color: i < _strength ? C.paper : i == _strength ? C.signal : const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(3)),
                        ),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              BoardRow('Signal', '$_strength / 10'),
              const BoardRow('Last seen', 'Zone C2'),
            ]),
          ),
          const SizedBox(height: 8),
          Text('The beep gets faster as you get closer. Hearing protection on? Watch the bars.', style: T.body.copyWith(fontSize: 13)),
        ],
      );
}
