import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/scan.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/task_widgets.dart';
import '../../modules/view/outbound.dart' show ModuleHead;
import '../bloc/putaway_bloc.dart';

/// M09 · Put away: received GRNs with pallets waiting.
class PutAwayScreen extends StatefulWidget {
  const PutAwayScreen({super.key});
  @override
  State<PutAwayScreen> createState() => _PutAwayScreenState();
}

class _PutAwayScreenState extends State<PutAwayScreen> {
  @override
  void initState() {
    super.initState();
    context.read<PutAwayBloc>().add(const PutAwayOpened());
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<PutAwayBloc, PutAwayState>(builder: (context, s) {
        final first = s.grns.firstOrNull;
        return AppPage(
          top: ListHeader('Put away', trailing: Text(s.loading ? 'Loading…' : '${s.grns.length} GRNs', style: T.body.copyWith(fontSize: 13))),
          actions: [if (first != null) PrimaryButton('Put away ${first.id}', arrow: true, onPressed: () => context.push('/m/putaway/${first.id}'))],
          children: [
            Board(columns: const ['GRN · supplier', 'Received'], flex: const [3, 2], rows: [
              for (final g in s.grns) BoardLine(title: g.id, sub: [g.vendor, g.ref].where((x) => x.isNotEmpty).join(' · '), cells: [g.date], now: g == first, onTap: () => context.push('/m/putaway/${g.id}')),
            ]),
            ErrorLine(s.error),
          ],
        );
      });
}

/// M09 · Put away one GRN: scan a pallet, then scan the bin it goes to. Posts on the bin scan.
class PutAwayRunScreen extends StatefulWidget {
  const PutAwayRunScreen({super.key, required this.grn});
  final String grn;
  @override
  State<PutAwayRunScreen> createState() => _PutAwayRunScreenState();
}

class _PutAwayRunScreenState extends State<PutAwayRunScreen> {
  @override
  void initState() {
    super.initState();
    context.read<PutAwayBloc>().add(PutAwayGrnOpened(widget.grn));
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<PutAwayBloc, PutAwayState>(builder: (context, s) {
        final bloc = context.read<PutAwayBloc>();
        final p = s.current, next = s.next;
        final left = s.pallets.where((x) => !s.done.contains(x.pcid)).length;
        final prompt = p == null ? (left == 0 && s.pallets.isNotEmpty ? 'All pallets put away' : 'Scan a pallet') : 'Scan where it goes';
        return ScanListener(
          onScan: (c) => bloc.add(PutAwayScanned(c)),
          child: AppPage(
            top: ModuleHead(kicker: 'Put away · ${s.pallets.length - left}/${s.pallets.length} done', title: widget.grn),
            actions: [
              if (s.posting)
                const PrimaryButton('Posting', busy: true, onPressed: null)
              else
                ScanButtons(onCamera: () async {
                  final v = await scanWithCamera(context, prompt: prompt);
                  if (v != null) bloc.add(PutAwayScanned(v));
                }),
            ],
            children: [
              TitleBlock(eyebrow: p == null ? 'Step 1 of 2 · Pallet' : 'Step 2 of 2 · Bin · ${p.pcid}', title: prompt, body: p == null ? null : 'Suggested bin ${p.suggested}. Any bin works.'),
              const SizedBox(height: 16),
              Board(columns: const ['Pallet', 'Goes to', ''], flex: const [3, 2, 1], rows: [
                for (final x in s.pallets)
                  BoardLine(title: x.pcid, sub: x.desc, cells: [x.suggested, s.done.contains(x.pcid) ? '✓' : ''], now: x == next && !s.done.contains(x.pcid), onTap: s.done.contains(x.pcid) ? null : () => bloc.add(PutAwayPalletChosen(x.pcid))),
              ]),
              if (s.loading) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              if (s.note != null) _Note(s.note!),
              ErrorLine(s.error),
            ],
          ),
        );
      });
}

/// Green tick line after a post (or a save for later).
class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Semantics(
          liveRegion: true,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.check_circle, color: C.ok, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: T.body.copyWith(color: C.okText))),
          ]),
        ),
      );
}
