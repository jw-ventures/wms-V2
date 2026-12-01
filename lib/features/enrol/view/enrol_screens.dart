import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/scan.dart';
import '../../auth/bloc/session_bloc.dart';
import '../../../core/theme.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/fields.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import '../bloc/enrol_bloc.dart';

/// 01 · Enrol device
class EnrolScreen extends StatelessWidget {
  const EnrolScreen({super.key});

  void _read(BuildContext context, String raw) => context.read<EnrolBloc>().add(QrScanned(raw));

  @override
  Widget build(BuildContext context) => ScanListener(
        onScan: (c) => _read(context, c),
        child: BlocConsumer<EnrolBloc, EnrolState>(
          // A good QR fills pending; then show the confirm screen.
          listenWhen: (a, b) => b.pending != null && a.pending != b.pending,
          listener: (context, _) => context.push('/enrol/confirm'),
          builder: (context, s) => AppPage(
            top: const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.only(bottom: 24), child: JwlMark())),
            actions: [
              SecondaryButton('Set up manually (IT sign-in)', onPressed: () => context.push('/enrol/manual')),
              Row(children: [
                Expanded(child: PrimaryButton('Press trigger', icon: Icons.qr_code_scanner, onPressed: () => _camera(context))),
                const SizedBox(width: 8),
                IconSquare(Icons.photo_camera_outlined, size: 72, tooltip: 'Scan with camera', onPressed: () => _camera(context)),
              ]),
            ],
            children: [
              const StatusBoard(title: 'Device status', tag: Tag('Not set up'), rows: [
                BoardRow('Company', '– –'),
                BoardRow('Plant', '– –'),
                BoardRow('Server', '– –'),
                BoardRow('Device', '[Device ID]'),
              ]),
              const SizedBox(height: 28),
              const TitleBlock(title: 'Scan the setup code', body: 'IT has a QR code for each plant. Scanning it fills in the board above.'),
              ErrorLine(s.error),
            ],
          ),
        ),
      );

  Future<void> _camera(BuildContext context) async {
    final v = await scanWithCamera(context, prompt: 'Scan the setup code');
    if (v != null && context.mounted) _read(context, v);
  }
}

/// 02 · Confirm plant
class ConfirmPlantScreen extends StatelessWidget {
  const ConfirmPlantScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final e = context.watch<EnrolBloc>().state.pending!;
    return AppPage(
      top: const TopBar(trailing: Tag('IT only', color: C.ink, textColor: Colors.white)),
      actions: [
        SecondaryButton('Wrong plant? Scan again', onPressed: () => context.go('/enrol')),
        BlocListener<EnrolBloc, EnrolState>(
          // Saved: the session sees the enrolment and the router moves to login.
          listenWhen: (a, b) => b.saved && !a.saved,
          listener: (context, _) => context.read<SessionBloc>().add(const SessionRefreshed()),
          child: PrimaryButton('Enrol device', onPressed: () => context.read<EnrolBloc>().add(const EnrolConfirmed())),
        ),
      ],
      children: [
        const Row(children: [Icon(Icons.check, color: C.ok, size: 18), SizedBox(width: 6), Text('Setup code read', style: TextStyle(color: C.okText, fontWeight: FontWeight.w600))]),
        const SizedBox(height: 4),
        const TitleBlock(title: 'Is this the right plant?', body: "After you enrol, workers can't change these settings."),
        const SizedBox(height: 20),
        StatusBoard(
          title: 'Device status',
          tag: const Tag('Ready to enrol', color: Colors.white),
          rows: [
            BoardRow('Company', e.company),
            BoardRow('Plant', e.plantName.isEmpty ? e.plant : '${e.plantName} · ${e.plant}', highlight: true),
            BoardRow('Site', e.site.isEmpty ? '–' : e.site),
            BoardRow('Server', '${e.host}${Uri.parse(e.server).path}', stacked: true),
            BoardRow('Device', e.deviceId),
          ],
        ),
      ],
    );
  }
}

/// Manual set-up: IT signs in with Epicor, picks company and plant
/// (the Padeghar 3D Stock flow), then lands on the same confirm screen.
class ManualEnrolScreen extends StatefulWidget {
  const ManualEnrolScreen({super.key});
  @override
  State<ManualEnrolScreen> createState() => _ManualEnrolScreenState();
}

class _ManualEnrolScreenState extends State<ManualEnrolScreen> {
  final _user = TextEditingController(), _pw = TextEditingController();
  String _server = epicorServers.keys.first;

  @override
  void dispose() {
    _user.dispose();
    _pw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<EnrolBloc, EnrolState>(
      listenWhen: (a, b) => b.pending != null && a.pending != b.pending,
      listener: (context, _) => context.pushReplacement('/enrol/confirm'),
      builder: (context, s) {
        final bloc = context.read<EnrolBloc>();
        final signed = s.user != null;
        return AppPage(
          top: const TopBar(trailing: Tag('IT only', color: C.ink, textColor: Colors.white)),
          actions: [
            signed
                ? PrimaryButton('Continue', arrow: true, onPressed: s.plant.isEmpty ? null : () => bloc.add(const ManualChoiceUsed()))
                : PrimaryButton('Sign in', arrow: true, busy: s.busy, onPressed: () => bloc.add(ManualSignInRequested(epicorServers[_server]!, _user.text.trim(), _pw.text))),
          ],
          children: [
            TitleBlock(eyebrow: 'Set up by hand', title: signed ? 'Pick the plant' : 'IT sign-in', body: signed ? 'Signed in as ${s.user!.name}.' : 'Use your own Epicor login. It is not kept on the device.'),
            const SizedBox(height: 24),
            if (!signed) ...[
              ChoiceRow(label: 'Server', options: epicorServers.keys.toList(), selected: _server, onSelected: (v) => setState(() => _server = v)),
              const SizedBox(height: 16),
              FieldCard(children: [
                CardField(label: 'Username', controller: _user, autofill: const [AutofillHints.username]),
                CardField(label: 'Password', controller: _pw, password: true, action: TextInputAction.done, autofill: const [AutofillHints.password]),
              ]),
            ] else ...[
              _Pick(label: 'Company', value: s.company, items: {for (final c in s.user!.companies) c.id: '${c.id} · ${c.name}'}, onChanged: (c) => bloc.add(CompanyPicked(c))),
              const SizedBox(height: 16),
              _Pick(label: 'Plant', value: s.plant, items: {for (final p in s.companyPlants) p.id: '${p.name} · ${p.id}'}, onChanged: (p) => bloc.add(PlantPicked(p))),
            ],
            ErrorLine(s.error),
          ],
        );
      });
}

class _Pick extends StatelessWidget {
  const _Pick({required this.label, required this.value, required this.items, required this.onChanged});
  final String label, value;
  final Map<String, String> items;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label.toUpperCase(), style: T.eyebrow),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: items.containsKey(value) ? value : null,
          isExpanded: true,
          hint: Text(items.isEmpty ? 'None available' : 'Choose', style: T.body),
          items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => v == null ? null : onChanged(v),
          decoration: InputDecoration(
            filled: true,
            fillColor: C.card,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.muted, width: 1.5)),
          ),
        ),
      ]);
}
