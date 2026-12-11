import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'core/epicor/epicor_client.dart';
import 'core/mock.dart';
import 'core/queue.dart';
import 'features/picking/data/picking_repo.dart';
import 'features/picking/bloc/group_pick_bloc.dart';
import 'features/picked_orders/bloc/picked_orders_bloc.dart';
import 'features/picked_orders/data/picked_orders_repo.dart';
import 'features/receiving/bloc/receiving_bloc.dart';
import 'features/receiving/data/receiving_repo.dart';
import 'features/receiving/view/receiving_screens.dart';
import 'features/move/bloc/move_bloc.dart';
import 'features/move/data/move_repo.dart';
import 'features/move/view/move_screen.dart';
import 'features/putaway/bloc/putaway_bloc.dart';
import 'features/putaway/data/putaway_repo.dart';
import 'features/putaway/view/putaway_screens.dart';
import 'features/auth/bloc/session_bloc.dart';
import 'core/session_store.dart';
import 'core/theme.dart';
import 'features/auth/view/auth_screens.dart';
import 'features/comms/view/comms_screens.dart';
import 'features/count/bloc/count_bloc.dart';
import 'features/count/data/count_repo.dart';
import 'features/count/view/count_screens.dart';
import 'features/enrol/bloc/enrol_bloc.dart';
import 'features/enrol/view/enrol_screens.dart';
import 'features/home/bloc/home_bloc.dart';
import 'features/home/view/home_screens.dart';
import 'features/hub/view/hub_screens.dart';
import 'features/lookup/data/lookup_repo.dart';
import 'features/lookup/view/lookup_screens.dart';
import 'features/me/view/me_screens.dart';
import 'features/modules/view/inventory.dart';
import 'features/modules/view/outbound.dart';
import 'features/pack/bloc/pack_bloc.dart';
import 'features/pack/data/pack_repo.dart';
import 'features/pack/view/pack_screens.dart';
import 'features/gate/bloc/gate_bloc.dart';
import 'features/gate/data/gate_repo.dart';
import 'features/gate/view/gate_screens.dart';
import 'features/onboarding/view/onboarding_screen.dart';
import 'features/shift/view/shift_screens.dart';
import 'features/task_run/view/task_run_screens.dart';
import 'widgets/task_widgets.dart';

class WmsApp extends StatefulWidget {
  const WmsApp({super.key, required this.store, required this.epicor, required this.picking, required this.queue, this.receiving, this.putaway, this.move, this.pack, this.gate});
  final SessionStore store;
  final EpicorClient epicor;
  final PickingRepo picking;
  final OfflineQueue queue;
  final ReceivingRepo? receiving;
  final PutAwayRepo? putaway;
  final MoveRepo? move;
  final PackRepo? pack;
  final GateRepo? gate;

  @override
  State<WmsApp> createState() => _WmsAppState();
}

class _WmsAppState extends State<WmsApp> with WidgetsBindingObserver {
  late final SessionBloc _session = SessionBloc(widget.store, widget.epicor);
  late final MockRepo _repo = MockRepo()
    ..queue = widget.queue;
  late final GoRouter _router = buildRouter(_session, _repo);
  // ponytail: a 1-minute retry timer instead of a connectivity plugin; add one if battery matters.
  late final Timer _retry = Timer.periodic(const Duration(minutes: 1), (_) => _flush());

  void _flush() {
    if (widget.epicor.signedIn) widget.queue.flush();
    // Notices the 9-hour shift mark while the app is open.
    if (widget.store.shift?.over ?? false) _session.add(const SessionRefreshed());
  }

  @override
  void initState() {
    super.initState();
    _retry;
    WidgetsBinding.instance.addObserver(this);
    // The Epicor session died and a silent sign-in failed: lock, so the PIN
    // unlock signs in again or the worker switches user (issue #3).
    widget.epicor.onSignedOut = () {
      if (widget.store.shift?.pinHash != null) _session.add(const LockRequested());
    };
    final u = widget.store.shift?.user;
    if (u != null) _repo.role = Role.values.byName(widget.store.prefs(u).role);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) _session.add(const AppPaused());
    if (s == AppLifecycleState.resumed) {
      _session.add(const AppResumed());
      _flush();
    }
  }

  @override
  void dispose() {
    _retry.cancel();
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
        child: ChangeNotifierProvider.value(
          value: _repo,
          child: MultiBlocProvider(
            providers: [
              BlocProvider.value(value: _session),
              BlocProvider(create: (_) => EnrolBloc(widget.store, widget.epicor)),
              BlocProvider(create: (_) => HomeBloc(_repo, picking: widget.picking, queue: widget.queue)),
              BlocProvider(create: (_) => CountBloc(repo: CountRepo(widget.epicor, widget.store), queue: widget.queue)),
              BlocProvider(create: (_) => AuditBloc(repo: CountRepo(widget.epicor, widget.store), queue: widget.queue)),
              BlocProvider(create: (_) => GroupPickBloc(_repo, widget.picking)),
              BlocProvider(create: (_) => PickedOrdersBloc(PickedOrdersRepo(widget.epicor, widget.store), queue: widget.queue)),
              BlocProvider(create: (_) => ReceivingBloc(_repo, repo: widget.receiving, queue: widget.queue)),
              BlocProvider(create: (_) => PutAwayBloc(_repo, repo: widget.putaway, queue: widget.queue)),
              BlocProvider(create: (_) => MoveBloc(repo: widget.move, queue: widget.queue)),
              BlocProvider(create: (_) => PackBloc(repo: widget.pack, queue: widget.queue, store: widget.store)),
              BlocProvider(create: (_) => GateBloc(repo: widget.gate, queue: widget.queue, store: widget.store)),
            ],
            child: MaterialApp.router(title: 'JWL Warehouse', theme: buildTheme(), routerConfig: _router, debugShowCheckedModeBanner: false),
          ),
        ),
      );
}

/// Every route decision comes from [SessionState]:
/// not enrolled → /enrol · no shift → /login · locked → /unlock · no PIN → onboarding/set-pin · else the app.
GoRouter buildRouter(SessionBloc session, MockRepo repo) => GoRouter(
      initialLocation: '/home',
      refreshListenable: _StreamListenable(session.stream),
      redirect: (context, st) {
        final s = session.state;
        final at = st.matchedLocation;
        bool under(String p) => at == p || at.startsWith('$p/');
        if (!s.enrolled) return under('/enrol') ? null : '/enrol';
        if (!s.inShift) return under('/login') || under('/forgot') || under('/change-password') ? null : '/login';
        if (s.locked) return under('/unlock') || under('/end-shift') ? null : '/unlock';
        if (s.shiftOver) return under('/end-shift') || under('/me/sync') ? null : '/end-shift';
        if (!s.hasPin) return under('/onboarding') || under('/set-pin') ? null : (s.onboarded ? '/set-pin' : '/onboarding');
        if (under('/enrol') || under('/login') || under('/unlock') || under('/onboarding')) return '/home';
        return null;
      },
      routes: [
        // ---- phase 1: auth and onboarding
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

        // ---- tabs: first two change by role, Scan is the raised centre button
        StatefulShellRoute.indexedStack(
          builder: (context, st, shell) => _Shell(shell: shell),
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(path: '/home', builder: (c, _) => switch (c.watch<MockRepo>().role) {
                    Role.worker => const HomeScreen(),
                    Role.gate => const GateQueueScreen(),
                    Role.manager => const KpiScreen(),
                    Role.supervisor => const HubScreen(),
                  }),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/tasks', builder: (c, _) => switch (c.watch<MockRepo>().role) {
                    Role.manager => const StockStatusScreen(tab: true),
                    Role.gate => const GateQueueScreen(history: true),
                    _ => const TasksScreen(),
                  }),
            ]),
            StatefulShellBranch(routes: [GoRoute(path: '/team', builder: (_, _) => const TeamScreen())]),
            StatefulShellBranch(routes: [GoRoute(path: '/me', builder: (_, _) => const ProfileScreen())]),
          ],
        ),

        // ---- phase 2: scan and the shared task pattern
        GoRoute(path: '/scan', builder: (_, _) => const ScanScreen(), routes: [
          GoRoute(path: 'result', builder: (_, st) => ScanResultScreen(code: st.uri.queryParameters['code'] ?? '')),
        ]),
        GoRoute(path: '/new-work', builder: (_, _) => const NewWorkScreen()),
        GoRoute(path: '/task/:id', builder: (_, st) => TaskRunScreen(task: repo.byId(st.pathParameters['id']!)), routes: [
          GoRoute(path: 'review', builder: (_, st) => ReviewScreen(task: repo.byId(st.pathParameters['id']!), repo: repo)),
          GoRoute(path: 'done', builder: (_, st) => SuccessScreen(task: repo.byId(st.pathParameters['id']!), repo: repo)),
          GoRoute(path: 'report', builder: (_, st) {
            final t = repo.byId(st.pathParameters['id']!);
            return ExceptionScreen(task: t, line: st.extra as TaskLine? ?? t.lines.first);
          }),
        ]),

        // ---- phase 3: modules M01–M21
        GoRoute(path: '/m/picks', builder: (_, st) => PickListScreen(id: st.uri.queryParameters['id'])),
        GoRoute(path: '/m/group-pick', builder: (_, _) => const GroupPickScreen()),
        GoRoute(path: '/m/picked', builder: (_, _) => const PickedOrdersScreen()),
        GoRoute(path: '/m/unpick', builder: (_, st) => UnpickScreen(row: st.extra as Map<String, dynamic>?)),
        GoRoute(path: '/m/receiving', builder: (_, _) => const ReceivingScreen()),
        GoRoute(path: '/m/asn/:id', builder: (_, st) => AsnDetailScreen(id: st.pathParameters['id']!), routes: [
          GoRoute(path: 'info', builder: (_, st) => AsnInfoScreen(id: st.pathParameters['id']!)),
          GoRoute(path: 'line/:no', builder: (_, st) => ReceiveLineScreen(id: st.pathParameters['id']!, poLine: int.parse(st.pathParameters['no']!))),
        ]),
        GoRoute(path: '/m/putaway', builder: (_, _) => const PutAwayScreen(), routes: [
          GoRoute(path: ':grn', builder: (_, st) => PutAwayRunScreen(grn: st.pathParameters['grn']!)),
        ]),
        GoRoute(path: '/m/move', builder: (_, st) => MoveStockScreen(type: st.uri.queryParameters['type'] ?? 'location')),
        GoRoute(path: '/m/counts', builder: (_, _) => const CountListScreen()),
        GoRoute(path: '/m/count/sweep', builder: (_, st) => RfidSweepScreen(bin: st.uri.queryParameters['bin'] ?? 'C3-B-32-B')),
        GoRoute(path: '/m/count/hand', builder: (_, st) => CountByHandScreen(rowKey: st.uri.queryParameters['row'], audit: st.uri.queryParameters['audit'] == '1')),
        GoRoute(path: '/m/audit', builder: (_, _) => const AuditorScreen()),
        GoRoute(path: '/m/find', builder: (_, st) => FindItemScreen(code: st.uri.queryParameters['code'] ?? 'P-00412')),
        GoRoute(path: '/m/pack', builder: (_, _) => const PickedOrdersScreen()),
        GoRoute(path: '/m/pack/:id', builder: (_, st) => PackEntryScreen(id: st.pathParameters['id']!), routes: [
          GoRoute(path: 'details', builder: (_, st) => PackDetailsScreen(id: st.pathParameters['id']!)),
          GoRoute(path: 'checklist', builder: (_, st) => ShipmentChecklistScreen(id: st.pathParameters['id']!)),
        ]),
        GoRoute(path: '/m/gate', builder: (_, _) => const GateQueueScreen(), routes: [
          GoRoute(path: 'entry', builder: (_, _) => const VehicleEntryScreen()),
          GoRoute(path: 'reject', builder: (_, _) => const RejectVehicleScreen()),
        ]),
        GoRoute(path: '/m/part', builder: (_, st) => PartInfoScreen(code: st.uri.queryParameters['code'] ?? '', by: LookupKind.values.asNameMap()[st.uri.queryParameters['by']] ?? LookupKind.part)),
        GoRoute(path: '/m/stock', builder: (_, _) => const StockStatusScreen()),

        // ---- phase 4: comms, supervisor, Me
        GoRoute(path: '/call/in', builder: (_, _) => const InCallScreen()),
        GoRoute(path: '/call/out', builder: (_, _) => const InCallScreen(outgoing: true)),
        GoRoute(path: '/call/incoming', builder: (_, _) => const IncomingCallScreen()),
        GoRoute(path: '/thread/:name', builder: (_, st) => ThreadScreen(name: st.pathParameters['name']!)),
        GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen()),
        GoRoute(path: '/broadcast', builder: (_, _) => const BroadcastScreen()),
        GoRoute(path: '/hub/map', builder: (_, _) => const LiveMapScreen()),
        GoRoute(path: '/hub/approvals', builder: (_, _) => const ApprovalsScreen()),
        GoRoute(path: '/hub/assign', builder: (_, _) => const AssignScreen()),
        GoRoute(path: '/hub/devices', builder: (_, _) => const DevicesScreen()),
        GoRoute(path: '/hub/kpis', builder: (_, _) => const KpiScreen()),
        GoRoute(path: '/me/sync', builder: (_, _) => const SyncScreen()),
        GoRoute(path: '/me/settings', builder: (_, _) => const SettingsScreen()),
        GoRoute(path: '/me/plant', builder: (_, _) => const SwitchPlantScreen()),
        GoRoute(path: '/me/device', builder: (_, _) => const DeviceScreen()),
        GoRoute(path: '/me/notice', builder: (_, _) => const NoticeReadScreen()),
      ],
    );

class _Shell extends StatelessWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<MockRepo>();
    // Nav index 0,1 | 2 = Scan | 3,4  →  branches 0,1,2,3
    final nav = shell.currentIndex < 2 ? shell.currentIndex : shell.currentIndex + 1;
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavBar(
        role: repo.role,
        index: nav,
        badge: repo.samples ? MockRepo.alerts.length : 0, // no sample alerts in the app (issue #9)
        onTap: (i) => i == 2 ? context.push('/scan') : shell.goBranch(i < 2 ? i : i - 1, initialLocation: i == nav),
      ),
    );
  }
}

class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<Object?> s) {
    _sub = s.listen((_) => notifyListeners());
  }
  late final StreamSubscription<Object?> _sub;
  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
