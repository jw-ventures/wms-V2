import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/app.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/mock.dart';
import 'package:jwl_wms/core/session_cubit.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:jwl_wms/core/theme.dart';
import 'package:jwl_wms/features/task_run/task_run_cubit.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

class _Storage extends Mock implements FlutterSecureStorage {}

void main() {
  test('task run: wrong bin warns, right scans advance, short qty is reported, last line finishes', () {
    final t = Task('T-1', TaskType.pick, 'C3', '11:00', lines: [TaskLine(1, 'P1', 'd', 'C3-B-01-A', 5), TaskLine(2, 'P2', 'd', 'C3-B-02-A', 3)]);
    final c = TaskRunCubit(t);
    expect(c.state.qty, 5);
    c.scan('C3-B-99-A');
    expect(c.state.wrong, 'C3-B-99-A');
    c.scan('c3-b-01-a'); // case-insensitive
    expect((c.state.step, c.state.wrong), (RunStep.item, null));
    c.scan('P1');
    expect(c.state.step, RunStep.qty);
    c.setQty(4);
    c.confirmQty();
    expect(t.lines[0].problem, 'Short 1');
    expect((c.state.line, c.state.step, c.state.qty), (1, RunStep.bin, 3));
    c.skip();
    expect(c.state.finished, isTrue);
  });

  // Every screen builds at phone size without throwing or overflowing.
  const routes = [
    '/home', '/tasks', '/team', '/me', '/scan', '/scan/result?code=P-00412', '/scan/result?code=JW-PT-1', '/scan/result?code=XYZ', '/new-work',
    '/task/DO-1042', '/task/DO-1042/review', '/task/DO-1042/done', '/task/DO-1042/report',
    '/m/picks', '/m/group-pick', '/m/picked', '/m/unpick', '/m/receiving', '/m/asn/ASN-5521', '/m/asn/ASN-5521/info', '/m/putaway',
    '/m/move?type=exbond', '/m/counts', '/m/count/sweep', '/m/count/hand', '/m/audit', '/m/find', '/m/pack/DO-1042',
    '/m/pack/DO-1042/details', '/m/pack/DO-1042/checklist', '/m/gate', '/m/gate/entry', '/m/gate/reject', '/m/part', '/m/stock',
    '/call/incoming', '/call/in', '/thread/Priya', '/notifications', '/broadcast',
    '/hub/map', '/hub/approvals', '/hub/assign', '/hub/devices', '/hub/kpis',
    '/me/sync', '/me/settings', '/me/plant', '/me/device', '/me/notice', '/end-shift', '/set-pin',
  ];

  for (final role in Role.values) {
    testWidgets('all screens build · ${role.name}', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = _Storage();
      when(() => s.write(key: any(named: 'key'), value: any(named: 'value'))).thenAnswer((_) async {});
      final store = SessionStore(s)
        ..enrolment = const Enrolment(server: 'https://x.test/e', company: 'JWL', plant: 'Padegh', plantName: 'Padeghar')
        ..shift = Shift(user: 'JWL166', name: 'Ravi K.', started: DateTime(2026, 12, 1, 6), pinHash: 'h', pinSalt: 's');
      await store.savePrefs('JWL166', const UserPrefs(onboarded: true, tipsSeen: true));
      final epicor = EpicorClient(store);
      final repo = MockRepo()..role = role;
      final router = buildRouter(SessionCubit(store, epicor), repo);
      await tester.pumpWidget(MultiRepositoryProvider(
        providers: [RepositoryProvider.value(value: store), RepositoryProvider.value(value: epicor)],
        child: ChangeNotifierProvider.value(
          value: repo,
          child: BlocProvider(create: (_) => SessionCubit(store, epicor), child: MaterialApp.router(theme: buildTheme(), routerConfig: router)),
        ),
      ));
      final bad = <String>[];
      for (final r in routes) {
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
