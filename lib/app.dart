import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'core/epicor/epicor_client.dart';
import 'core/session_cubit.dart';
import 'core/session_store.dart';
import 'core/theme.dart';
import 'features/auth/auth_screens.dart';
import 'features/enrol/enrol_cubit.dart';
import 'features/enrol/enrol_screens.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/shift/shift_screens.dart';

class WmsApp extends StatefulWidget {
  const WmsApp({super.key, required this.store, required this.epicor});
  final SessionStore store;
  final EpicorClient epicor;

  @override
  State<WmsApp> createState() => _WmsAppState();
}

class _WmsAppState extends State<WmsApp> with WidgetsBindingObserver {
  late final SessionCubit _session = SessionCubit(widget.store, widget.epicor);
  late final GoRouter _router = buildRouter(_session);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) _session.paused();
    if (s == AppLifecycleState.resumed) _session.resumed();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiRepositoryProvider(
        providers: [
          RepositoryProvider.value(value: widget.store),
          RepositoryProvider.value(value: widget.epicor),
        ],
        child: MultiBlocProvider(
          providers: [
            BlocProvider.value(value: _session),
            BlocProvider(create: (_) => EnrolCubit(widget.store, widget.epicor)),
          ],
          child: MaterialApp.router(title: 'JWL Warehouse', theme: buildTheme(), routerConfig: _router, debugShowCheckedModeBanner: false),
        ),
      );
}

/// Every route decision comes from [SessionState]:
/// not enrolled → /enrol · no shift → /login · locked → /unlock · no PIN → onboarding/set-pin · else /home.
GoRouter buildRouter(SessionCubit session) => GoRouter(
      initialLocation: '/home',
      refreshListenable: _StreamListenable(session.stream),
      redirect: (context, st) {
        final s = session.state;
        final at = st.matchedLocation;
        bool under(String p) => at == p || at.startsWith('$p/');
        if (!s.enrolled) return under('/enrol') ? null : '/enrol';
        if (!s.inShift) return under('/login') || under('/forgot') || under('/change-password') ? null : '/login';
        if (s.locked) return under('/unlock') || under('/end-shift') ? null : '/unlock';
        if (!s.hasPin) return under('/onboarding') || under('/set-pin') ? null : '/set-pin';
        if (under('/enrol') || under('/login') || under('/unlock') || under('/onboarding') || under('/set-pin')) return '/home';
        return null;
      },
      routes: [
        GoRoute(path: '/enrol', builder: (_, _) => const EnrolScreen(), routes: [
          GoRoute(path: 'confirm', builder: (_, _) => const ConfirmPlantScreen()),
          GoRoute(path: 'manual', builder: (_, _) => const ManualEnrolScreen()),
        ]),
        GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
        GoRoute(path: '/forgot', builder: (_, _) => const ForgotScreen(), routes: [
          GoRoute(path: 'sent', builder: (_, st) {
            final (who, id) = st.extra! as (String, String);
            return RequestSentScreen(who: who, requestId: id);
          }),
        ]),
        GoRoute(path: '/change-password', builder: (_, st) {
          final (user, current) = st.extra! as (String?, String);
          return ChangePasswordScreen(user: user ?? '', current: current);
        }),
        GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingScreen()),
        GoRoute(path: '/set-pin', builder: (_, _) => const SetPinScreen()),
        GoRoute(path: '/unlock', builder: (_, _) => const UnlockScreen()),
        GoRoute(path: '/end-shift', builder: (_, _) => const EndShiftScreen()),
        GoRoute(path: '/home', builder: (_, _) => const HomePlaceholder()),
      ],
    );

class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<Object?> s) : _sub = s.listen((_) => {}) {
    _sub.onData((_) => notifyListeners());
  }
  final StreamSubscription<Object?> _sub;
  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
