import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/epicor/epicor_client.dart';
import '../../../core/mock.dart';
import '../../../core/session_store.dart';
import '../../../core/theme.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/fields.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/pin_pad.dart';
import '../../../widgets/status_board.dart';
import '../bloc/change_password_bloc.dart';
import '../bloc/forgot_bloc.dart';
import '../bloc/login_bloc.dart';
import '../bloc/session_bloc.dart';
import '../bloc/submit_state.dart';

/// 03 · Log in
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _user = TextEditingController(), _pw = TextEditingController();
  String _lang = 'EN';

  @override
  void dispose() {
    _user.dispose();
    _pw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = context.read<SessionStore>().enrolment!;
    return BlocProvider(
      create: (c) => LoginBloc(c.read<SessionStore>(), c.read<EpicorClient>()),
      child: BlocConsumer<LoginBloc, SubmitState>(
        listener: (context, s) {
          if (!s.done) return;
          if (s.result == AfterLogin.changePassword) {
            context.push('/change-password', extra: (context.read<LoginBloc>().pendingUser, _pw.text));
            return;
          }
          final store = context.read<SessionStore>();
          context.read<MockRepo>().setRole(Role.values.byName(store.prefs(store.shift!.user).role));
          // The router moves on (onboarding or set PIN) once the session sees the new shift.
          context.read<SessionBloc>().add(const SessionRefreshed());
        },
        builder: (context, s) {
          void submit() => context.read<LoginBloc>().add(LoginSubmitted(_user.text, _pw.text));
          return AppPage(
            top: Padding(
              padding: const EdgeInsets.only(bottom: 56),
              child: Row(children: [
                const JwlMark(),
                const Spacer(),
                // ponytail: language choice is remembered per user in onboarding; Hindi strings arrive with l10n.
                SizedBox(width: 120, child: ChoiceRow(options: const ['EN', 'हि'], selected: _lang, onSelected: (v) => setState(() => _lang = v))),
              ]),
            ),
            actions: [
              SecondaryButton('Forgot password?', onPressed: () => context.push('/forgot')),
              PrimaryButton('Log in', arrow: true, busy: s.busy, onPressed: submit),
            ],
            children: [
              const TitleBlock(eyebrow: 'Start your shift', title: 'Log in', hindi: 'लॉग इन करें', body: 'Use your Epicor username and password.'),
              const SizedBox(height: 28),
              AutofillGroup(
                child: FieldCard(children: [
                  CardField(label: 'Username', controller: _user, autofill: const [AutofillHints.username]),
                  CardField(label: 'Password', controller: _pw, password: true, action: TextInputAction.done, onSubmitted: (_) => submit(), autofill: const [AutofillHints.password]),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('PLANT', style: T.eyebrow),
                    const SizedBox(height: 2),
                    Text(e.plantName.isEmpty ? e.plant : e.plantName, style: T.monoSmall),
                  ]),
                  const Spacer(),
                  const OnlineChip(),
                ]),
              ),
              ErrorLine(s.error),
            ],
          );
        },
      ),
    );
  }
}

/// 04 · Forgot password  →  05 · Request sent
class ForgotScreen extends StatefulWidget {
  const ForgotScreen({super.key});
  @override
  State<ForgotScreen> createState() => _ForgotScreenState();
}

class _ForgotScreenState extends State<ForgotScreen> {
  final _who = TextEditingController(), _note = TextEditingController();

  @override
  void dispose() {
    _who.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (_) => ForgotBloc(),
        child: BlocConsumer<ForgotBloc, SubmitState>(
          listener: (context, s) {
            if (s.done) context.pushReplacement('/forgot/sent', extra: s.result);
          },
          builder: (context, s) => AppPage(
            top: const TopBar(),
            actions: [
              Text("No Wi-Fi? We'll send it as soon as you're back online.", style: T.body.copyWith(fontSize: 13, color: C.label), textAlign: TextAlign.center),
              PrimaryButton('Send request to IT', busy: s.busy, onPressed: () => context.read<ForgotBloc>().add(ResetRequested(_who.text, _note.text))),
            ],
            children: [
              const TitleBlock(eyebrow: 'Password help', title: 'Forgot password?', hindi: 'पासवर्ड भूल गए?', body: "IT resets Epicor passwords. Send a request and they'll give you a temporary one."),
              const SizedBox(height: 20),
              for (final (i, t) in ['Send a request from here', 'IT gives you a temporary password', 'Log in with it and set a new one'].indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    CircleAvatar(radius: 11, backgroundColor: i == 0 ? C.ink : C.line, child: Text('${i + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: i == 0 ? Colors.white : C.ink))),
                    const SizedBox(width: 10),
                    Text(t, style: T.body),
                  ]),
                ),
              const SizedBox(height: 16),
              BoxField(label: 'Username or employee ID', controller: _who, mono: true),
              const SizedBox(height: 16),
              BoxField(label: 'Note for IT (optional)', controller: _note, hint: 'e.g. Locked out, night shift', lines: 3),
              ErrorLine(s.error),
            ],
          ),
        ),
      );
}

class RequestSentScreen extends StatelessWidget {
  const RequestSentScreen({super.key, required this.who, required this.requestId});
  final String who, requestId;

  @override
  Widget build(BuildContext context) => AppPage(
        actions: [PrimaryButton('Back to login', onPressed: () => context.go('/login'))],
        children: [
          const SizedBox(height: 72),
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: C.ok, borderRadius: BorderRadius.circular(16)),
            child: const Icon(Icons.check, color: Colors.white, size: 36),
          ),
          const SizedBox(height: 32),
          const TitleBlock(eyebrow: 'Request sent', title: 'IT has your request', hindi: 'अनुरोध भेज दिया',
              body: "They'll give you a temporary password. Log in with it and you'll be asked to set a new one."),
          const SizedBox(height: 20),
          FieldCard(children: [_kv('Request', '#$requestId'), _kv('For', who)]),
          const SizedBox(height: 12),
          Text('Urgent? Ask your supervisor to call IT.', style: T.body.copyWith(fontSize: 13)),
        ],
      );

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        child: Row(children: [Text(k.toUpperCase(), style: T.eyebrow), const Spacer(), Text(v, style: T.monoSmall)]),
      );
}

/// 06 · Change password
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key, required this.user, required this.current});
  final String user, current;
  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _next = TextEditingController(), _again = TextEditingController();

  @override
  void initState() {
    super.initState();
    _next.addListener(() => setState(() {}));
    _again.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Widget _check(bool ok, String okText, String badText) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Icon(ok ? Icons.check : Icons.radio_button_unchecked, size: 18, color: ok ? C.ok : C.danger),
          const SizedBox(width: 6),
          Text(ok ? okText : badText, style: T.body.copyWith(fontSize: 13, color: ok ? C.okText : C.danger)),
        ]),
      );

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (c) => ChangePasswordBloc(c.read<EpicorClient>()),
        child: BlocConsumer<ChangePasswordBloc, SubmitState>(
          listener: (context, s) {
            if (s.done) context.go('/login');
          },
          builder: (context, s) => AppPage(
            top: Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Row(children: [Text(widget.user, style: T.monoSmall), const SizedBox(width: 8), const Tag('Temporary password')]),
            ),
            actions: [PrimaryButton('Save password', busy: s.busy, onPressed: () => context.read<ChangePasswordBloc>().add(PasswordChangeSubmitted(widget.user, widget.current, _next.text, _again.text)))],
            children: [
              const TitleBlock(eyebrow: 'One more step', title: 'Set a new password', hindi: 'नया पासवर्ड बनाएं', body: "You'll use it to log in to Epicor and this app."),
              const SizedBox(height: 20),
              FieldCard(children: [
                CardField(label: 'New password', controller: _next, password: true),
                CardField(label: 'Type it again', controller: _again, password: true, action: TextInputAction.done),
              ]),
              _check(ChangePasswordBloc.meetsRules(_next.text), 'Meets Epicor password rules', 'At least 8 characters'),
              _check(_next.text.isNotEmpty && _next.text == _again.text, 'The two passwords match', "The two passwords don't match yet"),
              Padding(padding: const EdgeInsets.only(top: 8), child: Text('[Epicor password rules: length, characters]', style: T.body.copyWith(fontSize: 12, color: C.label))),
              ErrorLine(s.error),
            ],
          ),
        ),
      );
}

/// 16 · Set PIN (twice, to confirm)
class SetPinScreen extends StatefulWidget {
  const SetPinScreen({super.key});
  @override
  State<SetPinScreen> createState() => _SetPinScreenState();
}

class _SetPinScreenState extends State<SetPinScreen> {
  String? _first, _error;
  DateTime? _start; // shift start the worker picked; null = as logged in

  String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _pickStart(DateTime current) async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current), helpText: 'Shift starts at');
    if (t == null) return;
    final now = DateTime.now();
    var start = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    // A start later than now means it began yesterday evening (night shift).
    if (start.isAfter(now.add(const Duration(minutes: 30)))) start = start.subtract(const Duration(days: 1));
    setState(() => _start = start);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<SessionStore>();
    final e = store.enrolment!;
    final firstPin = store.shift?.pinHash == null; // shift start is chosen once, with the first PIN
    final start = _start ?? store.shift?.started ?? DateTime.now();
    final page = AppPage(
      top: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 28),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: store.shift?.user ?? '', style: T.monoSmall),
            TextSpan(text: '  ·  ${e.plantName.isEmpty ? e.plant : e.plantName}', style: T.body.copyWith(fontSize: 13, color: C.label)),
          ])),
        ),
      ),
      children: [
        TitleBlock(
          eyebrow: 'For this shift',
          title: _first == null ? 'Set a 4-digit PIN' : 'Type the PIN again',
          hindi: '4 अंकों का पिन',
          body: 'Unlock quickly after a break. It ends when you log out.',
        ),
        if (firstPin) ...[
          const SizedBox(height: 20),
          // 9-hour shift from the time the worker picks; no fixed Day/Night shifts.
          Material(
            color: C.card,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: C.muted, width: 1.5)),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _pickStart(start),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('YOUR SHIFT · 9 HOURS', style: T.eyebrow),
                      const SizedBox(height: 4),
                      Text('${_hm(start)} – ${_hm(start.add(Shift.length))}', style: T.value),
                    ]),
                  ),
                  const Text('Change', style: T.strong),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            ),
          ),
        ],
        const SizedBox(height: 32),
        PinPad(
          key: ValueKey(_first),
          error: _error,
          onComplete: (pin) async {
            if (_first == null) return setState(() => (_first = pin, _error = null));
            if (pin != _first) return setState(() => (_first = null, _error = "PINs didn't match. Start again."));
            final bloc = context.read<SessionBloc>();
            final changing = bloc.state.hasPin; // from Settings: already have one
            bloc.add(PinSet(pin, shiftStart: _start));
            if (changing) context.go('/home');
          },
        ),
      ],
    );
    // First PIN of the shift: go home once the session has saved it.
    return BlocListener<SessionBloc, SessionState>(
      listenWhen: (a, b) => !a.hasPin && b.hasPin,
      listener: (context, _) => context.go('/home'),
      child: page,
    );
  }
}

/// 27 · PIN unlock
class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key});
  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  @override
  Widget build(BuildContext context) {
    final misses = context.select((SessionBloc b) => b.state.wrongPins);
    // At SessionStore.maxPinTries the shift ends and the router goes to Log in.
    final left = SessionStore.maxPinTries - misses;
    final error = misses == 0 ? null : 'Wrong PIN. $left ${left == 1 ? 'try' : 'tries'} left before you must log in again.';
    final store = context.read<SessionStore>();
    final s = store.shift!;
    final e = store.enrolment!;
    final now = TimeOfDay.now().format(context);
    return AppPage(
      actions: [
        TextButton(
          onPressed: () => context.push('/end-shift'),
          child: const Text('Not you? Switch user', style: TextStyle(color: C.ink, decoration: TextDecoration.underline, fontWeight: FontWeight.w600)),
        ),
      ],
      children: [
        StatusBoard(
          title: 'Locked',
          tag: Text(now, style: T.monoSmall.copyWith(color: Colors.white)),
          rows: const [],
          footer: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.name, style: T.title.copyWith(color: Colors.white, fontSize: 24)),
              Text(e.plantName.isEmpty ? e.plant : e.plantName, style: T.body.copyWith(color: C.boardLabel, fontSize: 13)),
              const SizedBox(height: 12),
              // ponytail: shift stats are placeholders until tasks exist (phase 2).
              const Row(children: [_Stat('0', 'Tasks'), _Stat('0', 'Lines'), _Stat('0', 'To sync')]),
            ]),
          ),
        ),
        const SizedBox(height: 24),
        const Center(child: Text('Enter your PIN', style: T.strong)),
        const SizedBox(height: 12),
        // Unlocking flips SessionState.locked; the router then leaves this screen.
        PinPad(error: error, onComplete: (pin) => context.read<SessionBloc>().add(UnlockRequested(pin))),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value, label;
  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: T.value.copyWith(color: Colors.white)),
          Text(label.toUpperCase(), style: T.eyebrow.copyWith(color: C.boardLabel, fontSize: 11)),
        ]),
      );
}
