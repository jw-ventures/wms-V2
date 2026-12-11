import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/media.dart';
import '../../../core/mock.dart';
import '../../../core/scan.dart';
import '../../../core/theme.dart';
import '../../../widgets/bin_tiles.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../../../widgets/task_widgets.dart';
import '../../home/bloc/home_bloc.dart';
import '../bloc/task_run_bloc.dart';

/// 22 · Task execution (the hero screen) with the 25 · Error sheet.
class TaskRunScreen extends StatelessWidget {
  const TaskRunScreen({super.key, required this.task});
  final Task task;

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (_) => TaskRunBloc(task),
        child: BlocConsumer<TaskRunBloc, RunState>(
          listener: (context, s) {
            if (s.finished) context.pushReplacement('/task/${task.id}/review');
          },
          builder: (context, s) {
            final bloc = context.read<TaskRunBloc>();
            final l = bloc.current;
            Future<void> camera() async {
              final v = await scanWithCamera(context, prompt: s.step == RunStep.bin ? 'Scan bin ${l.bin}' : 'Scan ${l.part}');
              if (v != null) bloc.add(ItemScanned(v));
            }

            final (stepLabel, title, hindi) = switch (s.step) {
              RunStep.bin => ('Step 1 of 3 · Location', 'Scan bin', 'बिन स्कैन करें'),
              RunStep.item => ('Step 2 of 3 · Item', 'Scan part', 'पार्ट स्कैन करें'),
              RunStep.qty => ('Step 3 of 3 · Quantity', bloc.blind ? 'Count it' : 'How many?', 'कितने?'),
            };
            return ScanListener(
              onScan: (c) => bloc.add(ItemScanned(c)),
              child: Stack(children: [
                AppPage(
                  top: Column(children: [TaskHeader(task: task), ProgressSegments(current: s.line + 1, total: task.lines.length), const SizedBox(height: 20)]),
                  actions: [
                    Row(children: [
                      Expanded(child: SecondaryButton('Skip line', onPressed: () => bloc.add(const LineSkipped()))),
                      const SizedBox(width: 8),
                      Expanded(child: SecondaryButton('Report', onPressed: () => context.push('/task/${task.id}/report', extra: l))),
                    ]),
                    s.step == RunStep.qty
                        ? PrimaryButton(bloc.blind ? 'Confirm count · ${s.qty}' : 'Confirm ${s.qty} ${l.uom}', onPressed: () => bloc.add(const QtyConfirmed()))
                        : ScanButtons(onCamera: camera),
                  ],
                  children: [
                    Text(stepLabel.toUpperCase(), style: T.eyebrow),
                    const SizedBox(height: 4),
                    Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.end, children: [
                      Text(title, style: T.title.copyWith(fontSize: 28)),
                      Text(hindi, style: T.hindi),
                    ]),
                    const SizedBox(height: 12),
                    if (s.step == RunStep.bin) ...[
                      BinTiles(l.bin),
                      const SizedBox(height: 10),
                      const _Inputs(),
                    ] else ...[
                      Row(children: [const Icon(Icons.check_circle, color: C.ok, size: 20), const SizedBox(width: 6), Text('Bin ${l.bin}', style: T.monoSmall.copyWith(color: C.okText))]),
                    ],
                    const SizedBox(height: 20),
                    PaperCard(
                      padding: EdgeInsets.zero,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text((s.step == RunStep.bin ? 'Then ${task.type.label.toLowerCase()}' : task.type.label).toUpperCase(), style: T.eyebrow),
                                const SizedBox(height: 4),
                                Text(l.part, style: T.monoSmall.copyWith(fontSize: 18)),
                              ]),
                            ),
                            if (!bloc.blind) Text.rich(TextSpan(children: [TextSpan(text: '${l.asked}', style: T.value.copyWith(fontSize: 32)), TextSpan(text: l.uom, style: T.eyebrow)])),
                          ]),
                        ),
                        const Divider(height: 1, color: C.line),
                        Padding(padding: const EdgeInsets.all(16), child: Text('${l.desc}${l.lot.isEmpty ? '' : ' · Lot ${l.lot}'}', style: T.body.copyWith(fontSize: 14))),
                      ]),
                    ),
                    if (s.step == RunStep.qty) ...[
                      const SizedBox(height: 16),
                      // A pick can't exceed what Epicor asked for (issue #5); a count is blind.
                      QtyStepper(value: s.qty, uom: l.uom, max: bloc.blind ? null : l.asked, onChanged: (q) => bloc.add(QtyChanged(q))),
                      if (!bloc.blind && s.qty < l.asked)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text('Only ${s.qty}? The rest will be reported short.', style: T.body.copyWith(color: C.danger)),
                        ),
                    ],
                  ],
                ),
                if (s.wrong != null) _ErrorSheet(task: task, line: l, step: s.step, scanned: s.wrong!),
              ]),
            );
          },
        ),
      );
}

class _Inputs extends StatelessWidget {
  const _Inputs();
  // ponytail: shows both chips; detecting RFID/trigger hardware needs the device SDKs.
  @override
  Widget build(BuildContext context) => Row(children: [
        for (final t in ['RFID', 'Barcode'])
          Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(99), border: Border.all(color: C.muted, width: 1.5)),
            child: Row(children: [const Icon(Icons.circle, size: 6), const SizedBox(width: 6), Text(t, style: T.strong.copyWith(fontSize: 12))]),
          ),
        Expanded(child: Text('Hold near the bin tag', style: T.body.copyWith(fontSize: 12, color: C.label))),
      ]);
}

/// 25 · Error sheet: plain cause, "Do this instead" with the fix, call next to it.
class _ErrorSheet extends StatelessWidget {
  const _ErrorSheet({required this.task, required this.line, required this.step, required this.scanned});
  final Task task;
  final TaskLine line;
  final RunStep step;
  final String scanned;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<TaskRunBloc>();
    final bin = step == RunStep.bin;
    // Mock: the suggested bin is the same rack one level down.
    final fix = bin ? '${line.bin.substring(0, line.bin.length - 1)}${line.bin.endsWith('A') ? 'B' : 'A'}' : line.part;
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0x99111111),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: C.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            clipBehavior: Clip.antiAlias,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: double.infinity,
                color: const Color(0xFFFDE7E4),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Semantics(
                  liveRegion: true,
                  child: Row(children: [
                    const CircleAvatar(radius: 14, backgroundColor: C.danger, child: Icon(Icons.priority_high, size: 16, color: Colors.white)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(bin ? 'Wrong bin' : 'Wrong part', style: T.strong.copyWith(color: C.danger, fontSize: 18)),
                        Text(bin ? '$scanned is not on this task.' : 'You scanned $scanned.', style: T.body.copyWith(fontSize: 13)),
                      ]),
                    ),
                    IconButton(onPressed: () => bloc.add(const ErrorDismissed()), icon: const Icon(Icons.close), tooltip: 'Close'),
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('DO THIS INSTEAD', style: T.eyebrow),
                  const SizedBox(height: 6),
                  Text(bin ? 'Pick the same part from the next bin.' : 'Scan ${line.part} (${line.desc}).', style: T.strong),
                  const SizedBox(height: 12),
                  if (bin) ...[BinTiles(fix, max: 44), const SizedBox(height: 8), Text('Same rack, one level down · stock on hand', style: T.body.copyWith(fontSize: 13))],
                  const SizedBox(height: 24),
                  Row(children: [
                    IconSquare(Icons.call_outlined, size: 72, tooltip: 'Call supervisor', onPressed: () => context.push('/call/out')),
                    const SizedBox(width: 8),
                    Expanded(child: PrimaryButton(bin ? 'Use $fix' : 'Scan again', arrow: true, onPressed: () => bloc.add(bin ? SuggestedBinUsed(fix) : const ErrorDismissed()))),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 23 · Review and post
class ReviewScreen extends StatelessWidget {
  const ReviewScreen({super.key, required this.task, required this.repo});
  final Task task;
  final MockRepo repo;

  @override
  Widget build(BuildContext context) {
    final lines = task.lines.where((l) => !l.skipped).toList();
    return AppPage(
      top: TaskHeader(task: task, call: false),
      actions: [
        _PostButton(task: task, repo: repo, lines: lines.length),
      ],
      children: [
        const TitleBlock(title: 'Review and post', body: 'Check each line before it goes to Epicor.'),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Row(children: [
                Expanded(child: Text('${lines.length} LINES · ${lines.fold(0, (s, l) => s + l.done)} ${lines.firstOrNull?.uom ?? ''}', style: T.eyebrow.copyWith(color: C.boardLabel, fontSize: 11))),
                Text(task.type == TaskType.count ? 'COUNTED' : 'DONE / ASKED', style: T.eyebrow.copyWith(color: C.boardLabel, fontSize: 11)),
              ]),
            ),
            for (final l in task.lines)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                decoration: BoxDecoration(color: l.problem != null || l.skipped ? C.signal : null, borderRadius: BorderRadius.circular(10), border: const Border(top: BorderSide(color: C.boardLine))),
                child: Row(children: [
                  Text(l.no.toString().padLeft(2, '0'), style: T.monoSmall.copyWith(color: C.boardLabel, fontSize: 12)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(l.part, style: T.monoSmall.copyWith(color: l.problem != null || l.skipped ? C.ink : Colors.white)),
                      if (l.problem != null || l.skipped) Text(l.skipped ? 'Skipped' : '${l.problem} · reported', style: T.body.copyWith(fontSize: 12, color: C.ink)),
                    ]),
                  ),
                  Text(task.type == TaskType.count ? '${l.done}' : '${l.done}/${l.asked}', style: T.monoSmall.copyWith(color: l.problem != null || l.skipped ? C.ink : Colors.white)),
                ]),
              ),
          ]),
        ),
      ],
    );
  }
}

class _PostButton extends StatefulWidget {
  const _PostButton({required this.task, required this.repo, required this.lines});
  final Task task;
  final MockRepo repo;
  final int lines;
  @override
  State<_PostButton> createState() => _PostButtonState();
}

class _PostButtonState extends State<_PostButton> {
  Future<void> _done(BuildContext context, PostResult r) async {
    final refused = r.refused;
    if (refused == null) {
      context.pushReplacement('/task/${widget.task.id}/done');
      return;
    }
    // 25 · error sheet: Epicor said no. Plain message, then help or carry on.
    await showModalBottomSheet<void>(
      context: context,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Epicor refused a line', style: T.strong.copyWith(color: C.danger, fontSize: 18)),
          const SizedBox(height: 6),
          Text(refused, style: T.body),
          const SizedBox(height: 8),
          Text('It is saved in Waiting to sync. Fix it there or ask your supervisor.', style: T.body.copyWith(fontSize: 13)),
          const SizedBox(height: 20),
          Row(children: [
            IconSquare(Icons.call_outlined, size: 72, tooltip: 'Call supervisor', onPressed: () => context.push('/call/out')),
            const SizedBox(width: 8),
            Expanded(child: PrimaryButton('Open Waiting to sync', arrow: true, onPressed: () => context.pushReplacement('/me/sync'))),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<HomeBloc, HomeState>(
        listenWhen: (a, b) => b.lastPost != a.lastPost && b.lastPost?.taskId == widget.task.id,
        listener: (context, s) => _done(context, s.lastPost!),
        builder: (context, s) => PrimaryButton('Post ${widget.lines} lines',
            busy: s.posting == widget.task.id, onPressed: () => context.read<HomeBloc>().add(TaskPostRequested(widget.task))),
      );
}

/// 24 · Success (posted, or queued offline) with the next task as a NOW row.
class SuccessScreen extends StatelessWidget {
  const SuccessScreen({super.key, required this.task, required this.repo});
  final Task task;
  final MockRepo repo;

  @override
  Widget build(BuildContext context) {
    final next = repo.nextUp;
    final queued = task.queued;
    final short = task.lines.where((l) => l.problem != null).length;
    return AppPage(
      actions: [
        if (next != null) PrimaryButton('Start next task', arrow: true, onPressed: () => context.pushReplacement('/task/${next.id}')),
        SecondaryButton('Back to home', onPressed: () => context.go('/home')),
      ],
      children: [
        const SizedBox(height: 32),
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(color: queued ? C.warnLine : C.ok, shape: BoxShape.circle),
          child: Icon(queued ? Icons.cloud_upload_outlined : Icons.check, color: Colors.white, size: 32),
        ),
        const SizedBox(height: 28),
        TitleBlock(
          title: queued ? 'Saved on this device' : 'Posted to Epicor',
          body: queued ? 'Will sync when Wi-Fi is back. Nothing is lost.' : '${task.id} is done.${short > 0 ? ' $short short line${short > 1 ? 's were' : ' was'} reported.' : ''}',
        ),
        const SizedBox(height: 20),
        StatusBoard(rows: [
          BoardRow('Lines', '${task.lines.where((l) => !l.skipped).length} / ${task.lines.length}'),
          BoardRow('Units', '${task.lines.fold(0, (s, l) => s + l.done)} ${task.lines.first.uom}'),
          BoardRow('Today', '${repo.done.length} tasks'),
        ]),
        if (next != null) ...[
          const SizedBox(height: 12),
          Material(
            color: C.signal,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => context.pushReplacement('/task/${next.id}'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  const Text('NOW', style: T.eyebrow),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(next.id, style: T.monoSmall),
                      Text('${next.type.label} · ${next.lines.length} lines · Zone ${next.zone}', style: T.body.copyWith(fontSize: 13, color: C.ink)),
                    ]),
                  ),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 26 · Exception report
class ExceptionScreen extends StatefulWidget {
  const ExceptionScreen({super.key, required this.task, required this.line});
  final Task task;
  final TaskLine line;
  @override
  State<ExceptionScreen> createState() => _ExceptionScreenState();
}

class _ExceptionScreenState extends State<ExceptionScreen> {
  String _what = 'Damaged';
  int _qty = 1;
  final _proof = <String>[];

  Future<void> _add({bool video = false}) async {
    final p = await captureProof(video: video);
    if (p != null) setState(() => _proof.add(p));
  }

  @override
  Widget build(BuildContext context) => AppPage(
        top: const ListHeader('Report a problem', close: true),
        actions: [
          Row(children: [
            IconSquare(Icons.call_outlined, size: 72, tooltip: 'Call supervisor', onPressed: () => context.push('/call/out')),
            const SizedBox(width: 8),
            Expanded(
              child: PrimaryButton('Send report', onPressed: () {
                widget.line.problem = '$_what $_qty';
                context.pop();
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Report sent to your supervisor.')));
              }),
            ),
          ]),
        ],
        children: [
          StatusBoard(rows: [
            BoardRow('Task', '${widget.task.id} · line ${widget.line.no}'),
            BoardRow('Part', widget.line.part),
            BoardRow('Bin', widget.line.bin, highlight: true),
          ]),
          const SizedBox(height: 20),
          ChipChoice(label: 'What happened', options: const ['Damaged', 'Short', 'Wrong part', 'Bin blocked', 'Label missing'], selected: _what, onSelected: (v) => setState(() => _what = v)),
          const SizedBox(height: 20),
          const Text('HOW MANY AFFECTED', style: T.eyebrow),
          const SizedBox(height: 8),
          QtyStepper(value: _qty, uom: widget.line.uom, onChanged: (v) => setState(() => _qty = v)),
          const SizedBox(height: 20),
          const Text('PROOF', style: T.eyebrow),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Container(height: 72, decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(16)), child: Center(child: Text(_proof.isEmpty ? 'No proof yet' : '${_proof.length} added', style: T.strong.copyWith(fontSize: 13))))),
            const SizedBox(width: 8),
            Expanded(child: TileButton('Photo', Icons.photo_camera_outlined, onPressed: _add)),
            const SizedBox(width: 8),
            Expanded(child: TileButton('Video', Icons.videocam_outlined, onPressed: () => _add(video: true))),
          ]),
        ],
      );
}
