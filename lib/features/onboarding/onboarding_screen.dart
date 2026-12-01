import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/session_store.dart';
import '../../core/theme.dart';
import '../../widgets/bin_tiles.dart';
import '../../widgets/buttons.dart';
import '../../widgets/fields.dart';
import '../../widgets/layout.dart';
import '../../widgets/status_board.dart';

/// Which onboarding screen is showing: intro 0–2, permissions 3–6, notice 7, profile 8.
class OnboardingCubit extends Cubit<int> {
  OnboardingCubit(this._store) : super(0);
  final SessionStore _store;

  static const intro = 0, perms = 3, notice = 7, profile = 8;

  void next() => emit(state + 1);
  void skipIntro() => emit(perms);

  Future<void> acceptNotice() async {
    final u = _store.shift!.user;
    await _store.savePrefs(u, _store.prefs(u).copyWith(noticeAcceptedAt: DateTime.now().toIso8601String()));
    next();
  }

  Future<void> finish(String lang, String shiftName, String zone) async {
    final u = _store.shift!.user;
    await _store.savePrefs(u, _store.prefs(u).copyWith(onboarded: true, lang: lang, shiftName: shiftName, zone: zone));
  }
}

class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (c) => OnboardingCubit(c.read<SessionStore>()),
        child: BlocBuilder<OnboardingCubit, int>(
          builder: (context, step) => switch (step) {
            < OnboardingCubit.perms => _Intro(step),
            < OnboardingCubit.notice => _Permission(_perms[step - OnboardingCubit.perms], step - OnboardingCubit.perms),
            OnboardingCubit.notice => const _Notice(),
            _ => const _Profile(),
          },
        ),
      );
}

// ---------------------------------------------------------------- 07–09 Intro

class _Intro extends StatelessWidget {
  const _Intro(this.i);
  final int i;

  static const _slides = [
    ('Your next task comes to you', 'अगला काम खुद आपके पास', 'No more hunting through menus. Open the app and your most urgent job is on top.'),
    ('Scan anything', 'कुछ भी स्कैन करें', 'Bins, pallets and parts. Use the trigger, RFID or the camera. The app knows what you scanned.'),
    ('Help is one tap away', 'मदद बस एक टैप दूर', 'Stuck? Call or video-call your supervisor over Wi-Fi. They see the task you are on.'),
  ];

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<OnboardingCubit>();
    final (title, hindi, body) = _slides[i];
    return AppPage(
      top: Row(children: [
        Text('0${i + 1}/03', style: T.monoSmall.copyWith(fontSize: 13)),
        const Spacer(),
        TextButton(onPressed: cubit.skipIntro, child: const Text('Skip', style: T.strong)),
      ]),
      actions: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var d = 0; d < 3; d++)
            Container(margin: const EdgeInsets.all(3), width: d == i ? 24 : 6, height: 6, decoration: BoxDecoration(color: d == i ? C.ink : C.muted, borderRadius: BorderRadius.circular(3))),
        ]),
        const SizedBox(height: 16),
        PrimaryButton(i == 2 ? 'Get started' : 'Next', onPressed: cubit.next),
      ],
      children: [
        const SizedBox(height: 16),
        AspectRatio(
          aspectRatio: 1,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(24)),
            child: Center(child: [_nextUp(), _scan(), _call()][i]),
          ),
        ),
        const SizedBox(height: 32),
        TitleBlock(title: title, hindi: hindi, body: body),
      ],
    );
  }

  Widget _nextUp() => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16)),
        child: const Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Text('NEXT UP', style: T.eyebrow), SizedBox(width: 8), Tag('Urgent')]),
          SizedBox(height: 8),
          Text('Pick · DO-1042', style: T.strong),
          SizedBox(height: 8),
          SizedBox(width: 120, child: BinTiles('C3-B-B', max: 28)),
          SizedBox(height: 12),
          SizedBox(width: 200, child: PrimaryButton('Start', onPressed: null)),
        ]),
      );

  Widget _scan() => Column(mainAxisSize: MainAxisSize.min, children: [
        const BinTiles('C3-B-32-B', max: 48, dark: true),
        const SizedBox(height: 16),
        Wrap(spacing: 8, children: [
          for (final t in ['RFID', 'Barcode', 'Camera'])
            Chip(label: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)), backgroundColor: const Color(0xFF2A2A2A), side: BorderSide.none, shape: const StadiumBorder()),
        ]),
      ]);

  Widget _call() => Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 96, height: 96, decoration: const BoxDecoration(color: C.signal, shape: BoxShape.circle), child: const Icon(Icons.call_outlined, size: 40, color: C.ink)),
        const SizedBox(height: 20),
        Text('Calling your supervisor…', style: T.strong.copyWith(color: Colors.white)),
        const SizedBox(height: 6),
        Text('Over Wi-Fi · they see your task', style: T.body.copyWith(color: C.boardLabel, fontSize: 13)),
      ]);
}

// ---------------------------------------------------------------- 10–13 Permissions

class _Perm {
  const _Perm(this.title, this.hindi, this.icon, this.why, this.without, this.permissions);
  final String title, hindi, without;
  final IconData icon;
  final List<String> why;
  final List<Permission> permissions;
}

const _perms = [
  _Perm('Camera', 'कैमरा', Icons.photo_camera_outlined, ['Scan barcodes when there is no scanner', 'Photo and video evidence for damage or short receipts'],
      "Without it: phones can only scan by typing codes, and you can't attach photos.", [Permission.camera]),
  _Perm('Location and nearby devices', 'लोकेशन और आस-पास के डिवाइस', Icons.location_on_outlined, ["Shows which zone you're in, so help reaches you fast", 'Reads RFID tags and Wi-Fi zones on the floor'],
      "Without it: tasks can't be matched to your zone, and RFID may not work.", [Permission.locationWhenInUse, Permission.bluetoothScan, Permission.bluetoothConnect]),
  _Perm('Microphone', 'माइक्रोफ़ोन', Icons.mic_none, ['Voice and video calls with your supervisor', 'Voice notes on reports'],
      "Without it: you can send messages but can't call.", [Permission.microphone]),
  _Perm('Notifications', 'सूचनाएं', Icons.notifications_none, ['New and urgent tasks', 'Incoming calls and shift notices'],
      "Without it: you won't hear about urgent tasks or calls until you open the app.", [Permission.notification]),
];

class _Permission extends StatelessWidget {
  const _Permission(this.p, this.i);
  final _Perm p;
  final int i;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<OnboardingCubit>();
    return AppPage(
      top: Padding(
        padding: const EdgeInsets.only(bottom: 32),
        child: Row(children: [
          Text('0${i + 1}/04', style: T.monoSmall.copyWith(fontSize: 13)),
          const SizedBox(width: 12),
          for (var d = 0; d < 4; d++)
            Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 2), height: 3, color: d < i ? C.ink : d == i ? C.signal : C.muted)),
        ]),
      ),
      actions: [
        SecondaryButton('Not now', onPressed: cubit.next),
        PrimaryButton('Allow', onPressed: () async {
          await p.permissions.request();
          cubit.next();
        }),
      ],
      children: [
        Container(width: 72, height: 72, decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(16)), child: Icon(p.icon, color: C.signal, size: 32)),
        const SizedBox(height: 24),
        TitleBlock(eyebrow: 'Permission ${i + 1} of 4', title: p.title, hindi: p.hindi),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x0F111111), offset: Offset(0, 8), blurRadius: 24)]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('WHY THE APP NEEDS IT', style: T.eyebrow),
            const SizedBox(height: 8),
            for (final w in p.why)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Icon(Icons.check, size: 18, color: C.ink), const SizedBox(width: 8), Expanded(child: Text(w, style: T.body.copyWith(color: C.ink, fontSize: 16)))]),
              ),
            const Divider(color: C.line, height: 20),
            Text(p.without, style: T.body.copyWith(fontSize: 14)),
          ]),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- 14 Monitoring notice

class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) => AppPage(
        actions: [
          // ponytail: policy text lives with HR/legal; opens a placeholder until it exists.
          SecondaryButton('Read the full policy', onPressed: () => showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(title: const Text('Monitoring policy'), content: const Text('[Full policy text from HR / legal]'), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close'))]),
              )),
          PrimaryButton('I understand and accept', onPressed: context.read<OnboardingCubit>().acceptNotice),
        ],
        children: [
          const TitleBlock(eyebrow: 'Before you start', title: 'What this device records', hindi: 'यह डिवाइस क्या रिकॉर्ड करता है'),
          const SizedBox(height: 20),
          const StatusBoard(rows: [
            BoardRow('Your work', 'Tasks · scans · times', note: 'To post to Epicor and show progress.'),
            BoardRow('Location', 'Zone only', highlight: true, note: 'From Wi-Fi, not your exact spot. So help reaches you.'),
            BoardRow('Device', 'Battery · Wi-Fi', note: 'To find and fix devices.'),
            BoardRow('Apps & web', 'Device management', note: 'Company devices are for work.'),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _small('Who sees it', 'Supervisor, site managers, IT')),
            const SizedBox(width: 8),
            Expanded(child: _small('Kept for', '[Retention period]')),
          ]),
        ],
      );

  Widget _small(String k, String v) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(k.toUpperCase(), style: T.eyebrow.copyWith(fontSize: 12)), const SizedBox(height: 4), Text(v, style: T.body.copyWith(color: C.ink))]),
      );
}

// ---------------------------------------------------------------- 15 Profile

class _Profile extends StatefulWidget {
  const _Profile();
  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  // Placeholders from the design until the plant gives real shift and zone lists.
  static const _shifts = ['[Shift A]', '[Shift B]', '[Shift C]'];
  static const _zones = ['[Zone 1]', '[Zone 2]', '[Zone 3]'];
  String _lang = 'English', _shift = _shifts.first;
  String? _zone;

  @override
  Widget build(BuildContext context) {
    final s = context.read<SessionStore>().shift!;
    return AppPage(
      actions: [
        PrimaryButton('Continue', arrow: true, onPressed: () async {
          await context.read<OnboardingCubit>().finish(_lang == 'English' ? 'en' : 'hi', _shift, _zone ?? '');
          if (context.mounted) context.go('/set-pin');
        }),
      ],
      children: [
        const TitleBlock(eyebrow: 'Almost done', title: 'Your profile', hindi: 'आपकी प्रोफ़ाइल'),
        const SizedBox(height: 20),
        Row(children: [
          // ponytail: photo capture comes with the camera/evidence work in phase 3.
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.muted, width: 1.5)),
            child: const Icon(Icons.photo_camera_outlined, color: C.ink, semanticLabel: 'Add photo'),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.name, style: T.strong),
              Text(s.user, style: T.monoSmall.copyWith(fontSize: 13)),
              Text('Photo helps your team find you. Optional.', style: T.body.copyWith(fontSize: 13)),
            ]),
          ),
        ]),
        const SizedBox(height: 24),
        ChoiceRow(label: 'Language', options: const ['English', 'हिन्दी'], selected: _lang, onSelected: (v) => setState(() => _lang = v)),
        const SizedBox(height: 20),
        ChoiceRow(label: 'Shift', options: _shifts, selected: _shift, onSelected: (v) => setState(() => _shift = v)),
        const SizedBox(height: 20),
        const Text('HOME ZONE', style: T.eyebrow),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _zone,
          hint: const Text('[Choose a zone]'),
          items: [for (final z in _zones) DropdownMenuItem(value: z, child: Text(z))],
          onChanged: (v) => setState(() => _zone = v),
          decoration: InputDecoration(
            filled: true,
            fillColor: C.card,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.muted, width: 1.5)),
          ),
        ),
      ],
    );
  }
}
