import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/mock.dart';
import '../../../core/queue.dart';
import '../../auth/bloc/login_bloc.dart' show appVersion;
import '../../../core/session_store.dart';
import '../../../core/theme.dart';
import '../../../widgets/board.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/fields.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../../../widgets/task_widgets.dart';

String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// P01 · Profile
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.read<SessionStore>();
    final repo = context.watch<MockRepo>();
    final s = store.shift!, e = store.enrolment!, p = store.prefs(s.user);
    Widget link(IconData i, String t, String path, {int badge = 0}) => ListTile(
          minTileHeight: 56,
          leading: Icon(i, color: C.ink),
          title: Text(t, style: T.strong),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [if (badge > 0) Badge(label: Text('$badge'), backgroundColor: C.signal), const Icon(Icons.chevron_right)]),
          onTap: () => context.push(path),
        );
    return AppPage(
      actions: [SecondaryButton('End shift and log out', onPressed: () => context.push('/end-shift'))],
      children: [
        Row(children: [
          CircleAvatar(radius: 28, backgroundColor: C.ink, child: Text(s.name.split(' ').map((w) => w.isEmpty ? '' : w[0]).take(2).join(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s.name, style: T.title.copyWith(fontSize: 22)), Text('${s.user} · ${repo.role.name}', style: T.monoSmall.copyWith(fontSize: 12))]),
        ]),
        const SizedBox(height: 16),
        StatusBoard(
          rows: [
            BoardRow('Plant', e.plantName.isEmpty ? e.plant : e.plantName),
            BoardRow('Shift', '${_hm(s.started)} – ${_hm(s.ends)}'),
            BoardRow('Home zone', p.zone.isEmpty ? '–' : p.zone),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
          child: StatsRow([('${repo.done.length}', 'tasks today'), ('${repo.linesToday}', 'lines'), ('5', 'day streak')]),
        ),
        const SizedBox(height: 12),
        PaperCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            link(Icons.sync, 'Waiting to sync', '/me/sync', badge: repo.pending),
            link(Icons.settings_outlined, 'Settings', '/me/settings'),
            if (repo.role == Role.supervisor) link(Icons.factory_outlined, 'Switch plant', '/me/plant'),
            link(Icons.phone_android, 'This device', '/me/device'),
            link(Icons.shield_outlined, 'Monitoring notice', '/me/notice'),
          ]),
        ),
      ],
    );
  }
}

/// P02 · Waiting to sync
class SyncScreen extends StatelessWidget {
  const SyncScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<MockRepo>();
    final queued = repo.tasks.where((t) => t.queued).toList();
    return AppPage(
      top: ListHeader('Waiting to sync', trailing: OnlineChip(online: repo.online)),
      actions: [
        Text('Posted today: ${repo.done.length - queued.length}', style: T.monoSmall.copyWith(fontSize: 12)),
        if (repo.queue == null) PrimaryButton(repo.online ? 'Retry now' : 'Go back online (test)', onPressed: () => repo.setOnline(true)),
      ],
      children: [
        Text('Nothing is lost. Each one stays on this device until Epicor confirms it.', style: T.body),
        const SizedBox(height: 12),
        // Real Epicor transactions saved on the device (drift), oldest first.
        if (repo.queue != null)
          StreamBuilder<List<Job>>(
            stream: repo.queue!.watch(),
            builder: (context, snap) {
              final me = context.read<SessionStore>().shift?.user;
              final jobs = snap.data ?? const <Job>[];
              final failed = jobs.where((j) => j.status == 'failed').toList();
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Board(columns: const ['Transaction', 'Status'], flex: const [3, 1], rows: [
                  for (final j in jobs)
                    BoardLine(
                        title: j.label,
                        sub: j.error,
                        // Another worker's job only posts under their login (issue #8).
                        cells: [j.status == 'failed' ? 'NEEDS YOU' : (OfflineQueue.ownerOf(j) ?? me) != me ? 'For ${OfflineQueue.ownerOf(j)}' : 'Waiting'],
                        now: j.status == 'failed',
                        onTap: j.status == 'failed' ? () => repo.queue!.retry(j.id) : null),
                ]),
                if (failed.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  WarnBox(title: '${failed.length} need${failed.length == 1 ? 's' : ''} you', body: 'Epicor refused ${failed.length == 1 ? 'it' : 'them'}: ${failed.first.error}. Tap the row to try again after fixing, or call your supervisor.'),
                ],
                const SizedBox(height: 8),
                PrimaryButton('Retry now', onPressed: () => repo.queue!.flush()),
              ]);
            },
          ),
        if (repo.queue == null)
          Board(columns: const ['Transaction', 'Status'], flex: const [3, 1], rows: [
            for (final t in queued) BoardLine(title: t.id, sub: '${t.type.label} · ${t.lines.length} lines', cells: [repo.online ? 'Sending…' : 'Waiting']),
          ]),
        const SizedBox(height: 12),
        SwitchListTile(
          title: const Text('Simulate offline', style: T.strong),
          subtitle: const Text('Test only: posts queue instead of sending'),
          value: !repo.online,
          onChanged: (v) => repo.setOnline(!v),
        ),
      ],
    );
  }
}

/// P03 · Settings
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _size = 'Normal';
  bool _sounds = true, _vibe = true, _speak = false, _alerts = true;

  @override
  Widget build(BuildContext context) {
    final store = context.read<SessionStore>();
    final repo = context.watch<MockRepo>();
    final u = store.shift!.user;
    final p = store.prefs(u);
    Widget sw(String t, String s, bool v, ValueChanged<bool> f) => SwitchListTile(title: Text(t, style: T.strong), subtitle: Text(s, style: T.body.copyWith(fontSize: 12)), value: v, onChanged: f, activeTrackColor: C.ink);
    return AppPage(
      top: const ListHeader('Settings'),
      actions: [SecondaryButton('Change my PIN', onPressed: () => context.push('/set-pin'))],
      children: [
        ChoiceRow(label: 'Language', options: const ['English', 'हिन्दी'], selected: p.lang == 'hi' ? 'हिन्दी' : 'English', onSelected: (v) => setState(() => store.savePrefs(u, p.copyWith(lang: v == 'English' ? 'en' : 'hi')))),
        const SizedBox(height: 16),
        ChoiceRow(label: 'Text size', options: const ['Normal', 'Large', 'Largest'], selected: _size, onSelected: (v) => setState(() => _size = v)),
        const SizedBox(height: 16),
        PaperCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            sw('Scan sounds', 'Different beeps for right and wrong scans', _sounds, (v) => setState(() => _sounds = v)),
            sw('Vibration', 'Buzz on every scan', _vibe, (v) => setState(() => _vibe = v)),
            sw('Speak instructions', 'Reads the next step aloud', _speak, (v) => setState(() => _speak = v)),
            sw('Task alerts', 'New and urgent tasks', _alerts, (v) => setState(() => _alerts = v)),
          ]),
        ),
        // Role comes only from Epicor security groups at login (issue #4).
        // Debug builds keep a switch so screens can be checked without Epicor.
        if (kDebugMode) ...[
          const SizedBox(height: 16),
          Text('ROLE (DEBUG BUILD ONLY)', style: T.eyebrow),
          const SizedBox(height: 8),
          ChipChoice(options: [for (final r in Role.values) r.name], selected: repo.role.name, onSelected: (v) => repo.setRole(Role.values.byName(v))),
        ],
      ],
    );
  }
}

/// P04 · Switch plant (supervisor). Plant list comes from Epicor PlantSvc,
/// as on the 3D Stock page; waits for unsynced work.
class SwitchPlantScreen extends StatefulWidget {
  const SwitchPlantScreen({super.key});
  @override
  State<SwitchPlantScreen> createState() => _SwitchPlantScreenState();
}

class _SwitchPlantScreenState extends State<SwitchPlantScreen> {
  List<Plant>? _plants;
  String? _error, _sel;

  @override
  void initState() {
    super.initState();
    final e = context.read<SessionStore>().enrolment!;
    context.read<EpicorClient>().plants([e.company]).then((p) => setState(() => _plants = p), onError: (Object x) => setState(() => _error = friendly(x)));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<SessionStore>();
    final repo = context.watch<MockRepo>();
    final e = store.enrolment!;
    final sel = _plants?.where((p) => p.id == _sel).firstOrNull;
    return AppPage(
      top: const ListHeader('Switch plant', trailing: Tag('Supervisor', color: C.ink, textColor: Colors.white)),
      actions: [
        PrimaryButton(sel == null ? 'Pick a plant' : 'Switch to ${sel.name}', onPressed: sel == null || repo.pending > 0
            ? null
            : () async {
                await store.saveEnrolment(Enrolment(server: e.server, company: e.company, plant: sel.id, plantName: sel.name, site: e.site, deviceId: e.deviceId));
                if (context.mounted) context.go('/home');
              }),
      ],
      children: [
        if (_plants == null && _error == null) const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator())),
        ErrorLine(_error),
        if (_plants != null)
          Board(columns: const ['Plants you can supervise', ''], flex: const [3, 1], rows: [
            for (final p in _plants!)
              BoardLine(title: p.name, sub: p.id == e.plant ? 'This device is enrolled here' : p.id, cells: [p.id == e.plant ? 'NOW' : p.id == _sel ? 'SELECTED' : ''], now: p.id == _sel, onTap: p.id == e.plant ? null : () => setState(() => _sel = p.id)),
          ]),
        if (repo.pending > 0) ...[
          const SizedBox(height: 12),
          WarnBox(title: '${repo.pending} transactions still syncing', body: 'They finish posting to ${e.plantName.isEmpty ? e.plant : e.plantName} first, then the switch happens.'),
        ],
      ],
    );
  }
}

/// P05 · This device
class DeviceScreen extends StatelessWidget {
  const DeviceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.read<SessionStore>();
    final e = store.enrolment!;
    final repo = context.watch<MockRepo>();
    return AppPage(
      top: const ListHeader('This device'),
      actions: [
        SecondaryButton('Re-enrol device (IT)', onPressed: () => showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Re-enrol this device?'),
                content: const Text('This ends the shift and asks IT to scan a new setup code.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                  TextButton(
                    onPressed: () async {
                      Navigator.pop(c);
                      await store.clearEnrolment();
                      if (context.mounted) context.go('/enrol');
                    },
                    child: const Text('Re-enrol'),
                  ),
                ],
              ),
            )),
        PrimaryButton('Send details to IT', onPressed: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sent to IT.')))),
      ],
      children: [
        StatusBoard(rows: [
          BoardRow('Device', e.deviceId.isEmpty ? '[Device ID]' : e.deviceId),
          const BoardRow('Model', '[Model]'),
          const BoardRow('Inputs', 'Barcode · Camera'),
          const BoardRow('Wi-Fi', '[Zone] · strong'),
          const BoardRow('Battery', '[Battery]'),
          BoardRow('Enrolled', e.plantName.isEmpty ? e.plant : e.plantName),
          BoardRow('Server', e.host),
          const BoardRow('App', appVersion),
          BoardRow('Waiting to sync', '${repo.pending}'),
        ]),
        const SizedBox(height: 8),
        Text("Problems with the scanner or Wi-Fi? Send this to IT and they'll see what the device sees.", style: T.body.copyWith(fontSize: 13)),
      ],
    );
  }
}

/// Monitoring notice, read-only from Me.
class NoticeReadScreen extends StatelessWidget {
  const NoticeReadScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.read<SessionStore>();
    final at = store.prefs(store.shift!.user).noticeAcceptedAt;
    return AppPage(
      top: const ListHeader('Monitoring notice'),
      children: [
        const StatusBoard(rows: [
          BoardRow('Your work', 'Tasks · scans · times'),
          BoardRow('Location', 'Zone only', highlight: true),
          BoardRow('Device', 'Battery · Wi-Fi'),
          BoardRow('Apps & web', 'Device management'),
        ]),
        const SizedBox(height: 12),
        Text(at == null ? 'Not accepted on this device yet.' : 'You accepted this on ${at.substring(0, 10)}.', style: T.body),
      ],
    );
  }
}
