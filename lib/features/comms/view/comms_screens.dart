import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/mock.dart';
import '../../../core/theme.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/task_widgets.dart';

// ponytail: calls and messages are UI only. Wi-Fi VoIP needs a signalling backend
// (JW-One uses livekit_client + flutter_callkit_incoming); wire them in phase 4.

/// C01 · Team
class TeamScreen extends StatelessWidget {
  const TeamScreen({super.key});

  @override
  Widget build(BuildContext context) => context.watch<MockRepo>().samples ? _build(context) : const EmptyFeature('Team', back: false);

  Widget _build(BuildContext context) {
    final sup = MockRepo.team.firstWhere((p) => p.supervisor);
    return AppPage(
      top: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('ON SHIFT NOW · ${MockRepo.team.length}', style: T.eyebrow), Text('Team', style: T.title.copyWith(fontSize: 24))])),
          Badge(label: Text('${MockRepo.alerts.length}'), child: IconSquare(Icons.notifications_none, tooltip: 'Notifications', onPressed: () => context.push('/notifications'))),
        ]),
      ),
      children: [
        Material(
          color: C.signal,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => context.push('/call/out'),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                const CircleAvatar(radius: 24, backgroundColor: C.ink, child: Icon(Icons.call, color: Colors.white)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Call my supervisor', style: T.strong.copyWith(fontSize: 18)), Text('${sup.name} · Zone ${sup.zone}', style: T.body.copyWith(color: C.ink, fontSize: 13))])),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
          child: Column(children: [
            for (final (i, p) in MockRepo.team.indexed)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: C.boardLine))),
                child: Row(children: [
                  CircleAvatar(backgroundColor: const Color(0xFF2A2A2A), child: Text(p.initials, style: T.monoSmall.copyWith(color: Colors.white, fontSize: 12))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: T.strong.copyWith(color: Colors.white)),
                      Text('${p.role} · ${p.zone} · ${p.status}', style: T.body.copyWith(color: C.boardLabel, fontSize: 12), overflow: TextOverflow.ellipsis),
                    ]),
                  ),
                  _round(Icons.chat_bubble_outline, 'Message ${p.name}', () => context.push('/thread/${Uri.encodeComponent(p.name)}'), dark: true),
                  const SizedBox(width: 6),
                  _round(Icons.call_outlined, 'Call ${p.name}', p.status == 'Offline' ? null : () => context.push('/call/out')),
                ]),
              ),
          ]),
        ),
      ],
    );
  }

  Widget _round(IconData i, String tip, VoidCallback? onTap, {bool dark = false}) => Tooltip(
        message: tip,
        child: Material(
          color: dark ? const Color(0xFF2A2A2A) : (onTap == null ? C.boardLine : Colors.white),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(borderRadius: BorderRadius.circular(12), onTap: onTap, child: SizedBox.square(dimension: 48, child: Icon(i, color: dark ? Colors.white : C.ink, size: 20))),
        ),
      );
}

/// C02 · Incoming call
class IncomingCallScreen extends StatelessWidget {
  const IncomingCallScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.ink,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            child: Column(children: [
              Text('INCOMING VIDEO CALL · WI-FI', style: T.eyebrow.copyWith(color: C.boardLabel)),
              const Spacer(),
              Container(
                width: 160,
                height: 160,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.boardLine, width: 2)),
                alignment: Alignment.center,
                child: const CircleAvatar(radius: 56, backgroundColor: C.paper, child: Text('PS', style: TextStyle(fontFamily: F.mono, fontSize: 28, fontWeight: FontWeight.w800, color: C.ink))),
              ),
              const SizedBox(height: 24),
              Text('Priya S.', style: T.title.copyWith(color: Colors.white, fontSize: 28)),
              Text('Supervisor · Zone C1–C3', style: T.body.copyWith(color: C.boardLabel)),
              const SizedBox(height: 24),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(16)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('ABOUT', style: T.eyebrow.copyWith(color: C.boardLabel)),
                  Text('DO-1042 · line 5', style: T.monoSmall.copyWith(color: Colors.white, fontSize: 18)),
                  Text('Your report: damaged, 2 EA, 1 photo', style: T.body.copyWith(color: C.boardLabel, fontSize: 13)),
                ]),
              ),
              const Spacer(),
              Row(children: [
                Expanded(child: _big('Decline', Icons.close, C.danger, () => context.pop())),
                const SizedBox(width: 8),
                Expanded(child: _big('Answer', Icons.videocam_outlined, C.ok, () => context.pushReplacement('/call/in'))),
              ]),
              const SizedBox(height: 8),
              SecondaryButton('Answer voice only', onPressed: () => context.pushReplacement('/call/in')),
            ]),
          ),
        ),
      );

  Widget _big(String l, IconData i, Color c, VoidCallback onTap) => FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: c, minimumSize: const Size(0, 72), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
        onPressed: onTap,
        icon: Icon(i, color: Colors.white),
        label: Text(l, style: T.button.copyWith(color: Colors.white)),
      );
}

/// C02 · In call (also used for outgoing "Call supervisor").
class InCallScreen extends StatefulWidget {
  const InCallScreen({super.key, this.outgoing = false});
  final bool outgoing;
  @override
  State<InCallScreen> createState() => _InCallScreenState();
}

class _InCallScreenState extends State<InCallScreen> {
  final _start = DateTime.now();
  Timer? _t;
  bool _mute = false, _video = true, _speaker = true;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = DateTime.now().difference(_start);
    final calling = widget.outgoing && d.inSeconds < 3;
    final time = '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    Widget ctl(IconData on, IconData off, bool v, String tip, VoidCallback f) => Tooltip(
          message: tip,
          child: Material(color: const Color(0xFF3A3A3A), shape: const CircleBorder(), child: InkWell(customBorder: const CircleBorder(), onTap: f, child: SizedBox.square(dimension: 56, child: Icon(v ? on : off, color: Colors.white)))),
        );
    return Scaffold(
      backgroundColor: const Color(0xFF2A2A2A),
      body: SafeArea(
        child: Stack(children: [
          Center(child: Text(calling ? 'Calling Priya S.…' : '[Supervisor video]', style: T.body.copyWith(color: C.boardLabel))),
          Positioned(
            left: 16,
            top: 16,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Priya S.', style: T.strong.copyWith(color: Colors.white)), Text(calling ? 'Ringing · Wi-Fi' : '$time · Wi-Fi good', style: T.monoSmall.copyWith(color: C.boardLabel, fontSize: 12))]),
            ),
          ),
          if (_video)
            Positioned(right: 16, top: 16, child: Container(width: 96, height: 128, decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white)), alignment: Alignment.center, child: Text('[You]', style: T.body.copyWith(color: C.boardLabel)))),
          Positioned(
            left: 16,
            right: 16,
            bottom: 120,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: C.paper, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                Container(width: 44, height: 44, decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(8))),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('SHARED IN CALL', style: T.eyebrow.copyWith(fontSize: 11)), const Text('DO-1042 · line 5 · 2 EA damaged', style: T.strong)])),
              ]),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              color: C.ink,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                ctl(Icons.mic_none, Icons.mic_off, !_mute, _mute ? 'Unmute' : 'Mute', () => setState(() => _mute = !_mute)),
                ctl(Icons.videocam_outlined, Icons.videocam_off_outlined, _video, _video ? 'Video off' : 'Video on', () => setState(() => _video = !_video)),
                ctl(Icons.cameraswitch_outlined, Icons.cameraswitch_outlined, true, 'Switch camera', () {}),
                ctl(Icons.volume_up_outlined, Icons.volume_off_outlined, _speaker, 'Speaker', () => setState(() => _speaker = !_speaker)),
                Tooltip(
                  message: 'End call',
                  child: Material(color: C.danger, shape: const CircleBorder(), child: InkWell(customBorder: const CircleBorder(), onTap: () => context.pop(), child: const SizedBox.square(dimension: 72, child: Icon(Icons.call_end, color: Colors.white, size: 32)))),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// C03 · Thread
class ThreadScreen extends StatefulWidget {
  const ThreadScreen({super.key, required this.name});
  final String name;
  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  final _msg = TextEditingController();
  final _mine = <String>[];

  @override
  void dispose() {
    _msg.dispose();
    super.dispose();
  }

  void _send(String t) {
    if (t.trim().isEmpty) return;
    setState(() => _mine.add(t.trim()));
    _msg.clear();
  }

  Widget _bubble(Widget child, {bool me = false}) => Align(
        alignment: me ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          constraints: const BoxConstraints(maxWidth: 280),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: me ? C.ink : C.card, borderRadius: BorderRadius.circular(16)),
          child: DefaultTextStyle(style: T.body.copyWith(color: me ? Colors.white : C.ink), child: child),
        ),
      );

  @override
  Widget build(BuildContext context) => AppPage(
        top: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(children: [
            IconSquare(Icons.chevron_left, tooltip: 'Back', onPressed: () => context.pop()),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(widget.name, style: T.strong), const OnlineChip()])),
            IconSquare(Icons.call_outlined, dark: true, tooltip: 'Call', onPressed: () => context.push('/call/out')),
          ]),
        ),
        actions: [
          Row(children: [
            for (final q in ['OK, thanks', 'On my way', 'Need help']) ...[Expanded(child: OutlinedButton(onPressed: () => _send(q), style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), foregroundColor: C.ink), child: Text(q, style: const TextStyle(fontSize: 13)))), const SizedBox(width: 6)],
          ]),
          Row(children: [
            IconSquare(Icons.add, tooltip: 'Attach', onPressed: () {}),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _msg,
                onSubmitted: _send,
                decoration: InputDecoration(hintText: 'Message', filled: true, fillColor: C.card, enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.ink, width: 1.5)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.ink, width: 2))),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(message: 'Send', child: Material(color: C.ink, shape: const CircleBorder(), child: InkWell(customBorder: const CircleBorder(), onTap: () => _send(_msg.text), child: const SizedBox.square(dimension: 56, child: Icon(Icons.send, color: C.signal))))),
          ]),
        ],
        children: [
          Center(child: Text('TODAY · 11:18', style: T.eyebrow.copyWith(fontSize: 11))),
          const SizedBox(height: 12),
          _bubble(
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(10)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [Container(width: 36, height: 36, color: C.line), const SizedBox(width: 8), Text('REPORT\nDO-1042 · line 5', style: T.monoSmall.copyWith(color: Colors.white, fontSize: 12))]),
              ),
              const SizedBox(height: 6),
              const Text('2 bolts damaged. Pick 18 or wait?'),
            ]),
            me: true,
          ),
          _bubble(const Text("Pick 18. I've approved the short line.")),
          Align(
            alignment: Alignment.centerLeft,
            child: Chip(avatar: const Icon(Icons.check, color: C.ok, size: 16), label: const Text('Short pick approved · DO-1042', style: TextStyle(color: C.okText)), backgroundColor: const Color(0xFFE3F1E5), side: BorderSide.none),
          ),
          for (final m in _mine) _bubble(Text(m), me: true),
        ],
      );
}

/// C04 · Notifications
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  static IconData _icon(String k) => switch (k) {
        'task' => Icons.shopping_basket_outlined,
        'broadcast' => Icons.campaign_outlined,
        'call' => Icons.call_outlined,
        'approval' => Icons.check,
        _ => Icons.sync,
      };

  @override
  Widget build(BuildContext context) => context.watch<MockRepo>().samples ? _build(context) : const EmptyFeature('Notifications');

  Widget _build(BuildContext context) => AppPage(
        top: ListHeader('Notifications', trailing: TextButton(onPressed: () {}, child: const Text('Mark all read', style: TextStyle(color: C.ink, decoration: TextDecoration.underline)))),
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
            child: Column(children: [
              for (final a in MockRepo.alerts)
                Material(
                  color: a.urgent ? C.signal : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: a.kind == 'task' ? () => context.push('/task/DO-1042') : null,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Container(width: 40, height: 40, decoration: BoxDecoration(color: a.urgent ? C.ink : const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(10)), child: Icon(_icon(a.kind), color: Colors.white, size: 20)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${a.title} · ${a.time}'.toUpperCase(), style: T.eyebrow.copyWith(fontSize: 11, color: a.urgent ? C.ink : C.boardLabel)),
                            Text(a.body, style: T.body.copyWith(color: a.urgent ? C.ink : Colors.white, fontSize: 14)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          Text('Older than today: cleared at the end of each shift.', style: T.body.copyWith(fontSize: 13)),
        ],
      );
}

/// C05 · Compose broadcast (supervisor)
class BroadcastScreen extends StatefulWidget {
  const BroadcastScreen({super.key});
  @override
  State<BroadcastScreen> createState() => _BroadcastScreenState();
}

class _BroadcastScreenState extends State<BroadcastScreen> {
  String _to = 'Docks · 5';
  bool _urgent = false;
  final _msg = TextEditingController(text: 'Dock 2 closes at 14:00 today. Finish receiving by 13:30.');

  @override
  void dispose() {
    _msg.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = _to.split('· ').last;
    return AppPage(
      top: const ListHeader('Broadcast', close: true, trailing: Tag('Supervisor', color: C.ink, textColor: Colors.white)),
      actions: [
        Text('$n people get this now, in their language setting.', style: T.body.copyWith(fontSize: 13)),
        PrimaryButton('Send to $_to', onPressed: () {
          context.pop();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sent to $_to.')));
        }),
      ],
      children: [
        ChipChoice(label: 'Send to', options: const ['Whole shift · 14', 'Docks · 5', 'Zone C · 6', 'Gate · 2'], selected: _to, onSelected: (v) => setState(() => _to = v)),
        const SizedBox(height: 16),
        TextField(
          controller: _msg,
          maxLines: 4,
          decoration: InputDecoration(labelText: 'MESSAGE', labelStyle: T.eyebrow, filled: true, fillColor: C.card, enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.ink, width: 1.5))),
        ),
        const SizedBox(height: 8),
        SecondaryButton('Hold to add a voice note', onPressed: () {}),
        const SizedBox(height: 8),
        PaperCard(
          padding: EdgeInsets.zero,
          child: CheckboxListTile(
            value: _urgent,
            onChanged: (v) => setState(() => _urgent = v ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Mark as urgent', style: T.strong),
            subtitle: const Text('Rings like a call and needs a tap to dismiss'),
          ),
        ),
      ],
    );
  }
}
