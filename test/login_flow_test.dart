import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/app.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/mock.dart';
import 'package:jwl_wms/features/auth/bloc/session_bloc.dart';
import 'package:jwl_wms/features/home/bloc/home_bloc.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

class _Storage extends Mock implements FlutterSecureStorage {}

class _Epicor extends Mock implements EpicorClient {}

void main() {
  testWidgets('after enrolment, a good login leaves the login screen (first time → onboarding)', (tester) async {
    final s = _Storage();
    when(() => s.write(key: any(named: 'key'), value: any(named: 'value'))).thenAnswer((_) async {});
    final store = SessionStore(s)..enrolment = const Enrolment(server: 'https://x.test/e', company: 'JWL', plant: 'Padegh');
    final e = _Epicor();
    when(() => e.signedIn).thenReturn(true);
    when(() => e.signIn(any(), any(), any())).thenAnswer((_) async {});
    when(() => e.me(any())).thenAnswer((_) async => const EpicorUser('JWL166', 'Ravi K.', 'JWL', [Company('JWL', 'JWL', 'Padegh')]));
    when(() => e.plants(any())).thenAnswer((_) async => const [Plant('JWL', 'Padegh', 'Padeghar')]);
    when(() => e.roleGroups()).thenAnswer((_) async => const {});
    when(() => e.get(any())).thenAnswer((_) async => {'JWL_WMS_Version_c': ''}); // no version gate
    final session = SessionBloc(store, e);
    final repo = MockRepo(samples: true);
    final router = buildRouter(session, repo);
    await tester.pumpWidget(MultiRepositoryProvider(
      providers: [RepositoryProvider<SessionStore>.value(value: store), RepositoryProvider<EpicorClient>.value(value: e)],
      child: ChangeNotifierProvider.value(value: repo, child: MultiBlocProvider(providers: [BlocProvider.value(value: session), BlocProvider(create: (_) => HomeBloc(repo))], child: MaterialApp.router(routerConfig: router))),
    ));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/login');

    await tester.enterText(find.byType(TextField).at(0), 'jwl166');
    await tester.enterText(find.byType(TextField).at(1), 'secret');
    await tester.tap(find.text('Log in').last);
    await tester.pumpAndSettle();

    expect(router.routeInformationProvider.value.uri.path, '/onboarding');
    expect(store.shift?.user, 'JWL166');

    // Onboarding → set PIN → home, the rest of a first login.
    tester.view.physicalSize = const Size(412, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('I understand and accept'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/set-pin');
    for (var round = 0; round < 2; round++) {
      for (final d in ['1', '2', '3', '4']) {
        await tester.tap(find.text(d).last);
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }
    expect(store.prefs('JWL166').onboarded, isTrue);
    expect(router.routeInformationProvider.value.uri.path, '/home');
  });
}
