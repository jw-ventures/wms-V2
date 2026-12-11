import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/app.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/mock.dart';
import 'package:jwl_wms/features/hub/view/hub_screens.dart';
import 'package:jwl_wms/features/comms/view/comms_screens.dart';
import 'package:jwl_wms/widgets/task_widgets.dart';
import 'package:jwl_wms/features/auth/bloc/session_bloc.dart';
import 'package:jwl_wms/features/count/bloc/count_bloc.dart';
import 'package:jwl_wms/features/home/bloc/home_bloc.dart';
import 'package:jwl_wms/features/move/bloc/move_bloc.dart';
import 'package:jwl_wms/features/putaway/bloc/putaway_bloc.dart';
import 'package:jwl_wms/features/gate/bloc/gate_bloc.dart';
import 'package:jwl_wms/features/pack/bloc/pack_bloc.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:jwl_wms/features/picked_orders/bloc/picked_orders_bloc.dart';
import 'package:jwl_wms/features/picked_orders/data/picked_orders_repo.dart';
import 'package:jwl_wms/features/picking/bloc/group_pick_bloc.dart';
import 'package:jwl_wms/features/picking/data/picking_repo.dart';
import 'package:jwl_wms/core/theme.dart';
import 'package:jwl_wms/features/receiving/bloc/receiving_bloc.dart';
import 'package:jwl_wms/features/task_run/bloc/task_run_bloc.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

class _Storage extends Mock implements FlutterSecureStorage {}

void main() {
  test('task run: wrong bin warns, right scans advance, short qty is reported, last line finishes', () async {
    final t = Task('T-1', TaskType.pick, 'C3', '11:00', lines: [TaskLine(1, 'P1', 'd', 'C3-B-01-A', 5), TaskLine(2, 'P2', 'd', 'C3-B-02-A', 3)]);
    final b = TaskRunBloc(t);
    Future<RunState> send(TaskRunEvent e) async {
      b.add(e);
      await Future<void>.delayed(Duration.zero);
      return b.state;
    }

    expect(b.state.qty, 5);
    expect((await send(const ItemScanned('C3-B-99-A'))).wrong, 'C3-B-99-A');
    final s = await send(const ItemScanned('c3-b-01-a')); // case-insensitive
    expect((s.step, s.wrong), (RunStep.item, null));
    expect((await send(const ItemScanned('P1'))).step, RunStep.qty);
    await send(const QtyChanged(4));
    final n = await send(const QtyConfirmed());
    expect(t.lines[0].problem, 'Short 1');
    expect((n.line, n.step, n.qty), (1, RunStep.bin, 3));
    expect((await send(const LineSkipped())).finished, isTrue);
    await b.close();
  });

  test('task run: confirming 0 records a full short and moves on (#12); over-pick is capped (#5)', () async {
    final t = Task('T-2', TaskType.pick, 'C3', '11:00', lines: [TaskLine(1, 'P1', 'd', 'B1', 2), TaskLine(2, 'P2', 'd', 'B2', 3)]);
    final b = TaskRunBloc(t);
    Future<RunState> send(TaskRunEvent e) async {
      b.add(e);
      await Future<void>.delayed(Duration.zero);
      return b.state;
    }

    await send(const ItemScanned('B1'));
    await send(const ItemScanned('P1'));
    expect((await send(const ItemScanned('P1'))).qty, 2); // extra scans stop at the asked qty
    expect((await send(const QtyChanged(9))).qty, 2);
    await send(const QtyChanged(0));
    final n = await send(const QtyConfirmed());
    expect((t.lines[0].problem, n.line), ('Short 2', 1));
    await b.close();
  });

  testWidgets('decimal qty: typed 12.5 KG is kept, above max is capped (#13)', (tester) async {
    num got = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DecimalQtyStepper(value: 3, max: 12.5, uom: 'KG', onChanged: (v) => got = v))));
    Future<void> type(String t) async {
      await tester.tap(find.text('3'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), t);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    await type('12.5');
    expect(got, 12.5);
    await type('40');
    expect(got, 12.5);
    expect(DecimalQtyStepper.show(2), '2');
    expect(DecimalQtyStepper.show(2.25), '2.25');
  });

  testWidgets('without sample data, team, alerts, hub and KPI screens show an empty state (#9)', (tester) async {
    for (final w in const <Widget>[TeamScreen(), NotificationsScreen(), HubScreen(), LiveMapScreen(), ApprovalsScreen(), AssignScreen(), DevicesScreen(), KpiScreen()]) {
      await tester.pumpWidget(ChangeNotifierProvider.value(value: MockRepo(), child: MaterialApp(theme: buildTheme(), home: w)));
      expect(find.text('Nothing here yet'), findsOneWidget, reason: '${w.runtimeType}');
      expect(find.textContaining('Priya'), findsNothing);
    }
  });

  // Every screen builds at phone size without throwing or overflowing.
  const routes = [
    '/home', '/tasks', '/team', '/me', '/scan', '/scan/result?code=P-00412', '/scan/result?code=JW-PT-1', '/scan/result?code=XYZ', '/new-work',
    '/task/DO-1042', '/task/DO-1042/review', '/task/DO-1042/done', '/task/DO-1042/report',
    '/m/picks', '/m/group-pick', '/m/picked', '/m/unpick', '/m/receiving', '/m/asn/ASN-5521', '/m/asn/ASN-5521/info', '/m/asn/ASN-5521/line/2', '/m/putaway', '/m/putaway/PA-2231',
    '/m/move?type=exbond', '/m/move?type=pallet', '/m/move', '/m/counts', '/m/count/sweep', '/m/count/hand', '/m/count/hand?row=S9&audit=1', '/m/audit', '/m/find', '/m/pack/DO-1042',
    '/m/pack/DO-1042/details', '/m/pack/DO-1042/checklist', '/m/gate', '/m/gate/entry', '/m/gate/reject', '/m/part', '/m/stock',
    '/call/incoming', '/call/in', '/thread/Priya', '/notifications', '/broadcast',
    '/hub/map', '/hub/approvals', '/hub/assign', '/hub/devices', '/hub/kpis',
    '/me/sync', '/me/settings', '/me/plant', '/me/device', '/me/notice', '/end-shift', '/set-pin',
  ];

  for (final (samples, role) in [for (final x in [true, false]) for (final r in Role.values) (x, r)]) {
    testWidgets('all screens build · ${role.name}${samples ? '' : ' · no sample data (#9)'}', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = _Storage();
      when(() => s.write(key: any(named: 'key'), value: any(named: 'value'))).thenAnswer((_) async {});
      final store = SessionStore(s)
        ..enrolment = const Enrolment(server: 'https://x.test/e', company: 'JWL', plant: 'Padegh', plantName: 'Padeghar')
        ..shift = Shift(user: 'JWL166', name: 'Ravi K.', started: DateTime.now(), pinHash: 'h', pinSalt: 's'); // a fixed past date made every route redirect to End shift
      await store.savePrefs('JWL166', const UserPrefs(onboarded: true, tipsSeen: true));
      final epicor = EpicorClient(store);
      final repo = MockRepo(samples: samples)..role = role;
      final session = SessionBloc(store, epicor);
      final router = buildRouter(session, repo);
      await tester.pumpWidget(MultiRepositoryProvider(
        providers: [RepositoryProvider.value(value: store), RepositoryProvider.value(value: epicor)],
        child: ChangeNotifierProvider.value(
          value: repo,
          child: MultiBlocProvider(providers: [BlocProvider.value(value: session), BlocProvider(create: (_) => HomeBloc(repo)),
            BlocProvider(create: (_) => CountBloc()),
            BlocProvider(create: (_) => AuditBloc()),
            BlocProvider(create: (_) => GroupPickBloc(repo, PickingRepo(epicor, store))),
            BlocProvider(create: (_) => PickedOrdersBloc(PickedOrdersRepo(epicor, store))),
            BlocProvider(create: (_) => ReceivingBloc(repo)),
            BlocProvider(create: (_) => PutAwayBloc(repo)),
            BlocProvider(create: (_) => MoveBloc()),
            BlocProvider(create: (_) => PackBloc()),
            BlocProvider(create: (_) => GateBloc()),
          ], child: MaterialApp.router(theme: buildTheme(), routerConfig: router)),
        ),
      ));
      final bad = <String>[];
      for (final r in routes) {
        if (!samples && r.startsWith('/task/')) continue; // sample task ids don't exist without samples
        router.go(r);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final e = tester.takeException();
        if (e != null) bad.add('$r: ${e.toString().split('\n').first}');
      }
      expect(bad, isEmpty);
      router.go('/home');
      await tester.pumpWidget(const SizedBox()); // dispose timers
    });
  }
}
