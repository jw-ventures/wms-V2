import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/epicor/friendly_error.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:jwl_wms/features/auth/bloc/login_bloc.dart';
import 'package:jwl_wms/features/lookup/bloc/lookup_bloc.dart';
import 'package:jwl_wms/features/lookup/data/lookup_repo.dart';
import 'package:mocktail/mocktail.dart';

class _Epicor extends Mock implements EpicorClient {}

class _Storage extends Mock implements FlutterSecureStorage {}

const _offline = EpicorError("Can't reach Epicor. Check the Wi-Fi and try again.", offline: true);

Map<String, dynamic> _rows(List<Map<String, dynamic>> v) => {'value': v};
const _bolt = {'PartBin_PartNum': 'P1', 'Part_PartDescription': 'Bolt', 'PartBin_BinNum': 'C3-B-01', 'PartBin_OnhandQty': '12', 'PartBin_DimCode': 'EA', 'PartBin_PCID': 'PC9', 'PartLot_Batch': 'B1'};

void main() {
  late _Epicor e;
  late LookupRepo repo;
  late List<String> paths;
  final store = SessionStore()..enrolment = const Enrolment(server: 'https://x.test/e', company: 'JWL', plant: 'Padegh');

  setUp(() {
    e = _Epicor();
    paths = [];
    when(() => e.signedIn).thenReturn(true);
    when(() => e.get(any())).thenAnswer((i) async {
      paths.add(i.positionalArguments.first as String);
      return _rows(const []);
    });
    repo = LookupRepo(e, store);
  });

  void answer(String part, Object data) => when(() => e.get(any(that: contains(part)))).thenAnswer((i) async {
        paths.add(i.positionalArguments.first as String);
        return data;
      });

  group('LookupRepo', () {
    test('PartInfo by pallet, bin and product label use v1 params, company and plant', () async {
      for (final k in LookupKind.values) {
        await repo.partInfo(k, 'A B');
      }
      expect(paths, [
        '/api/v1/BaqSvc/VSApp_PartInfo(JWL)?pr_PCID=A%20B&pr_Plant=Padegh',
        '/api/v1/BaqSvc/VSApp_PartInfo(JWL)?pr_BinNum=A%20B&pr_Plant=Padegh',
        '/api/v1/BaqSvc/VSApp_PartInfo(JWL)?pr_ProductQR=A%20B&pr_Plant=Padegh',
      ]);
    });

    test('a scan that is a bin resolves as bin, not part', () async {
      answer('pr_BinNum', _rows([_bolt]));
      answer('pr_ProductQR', _rows([_bolt]));
      final r = await repo.resolve('C3-B-01');
      expect((r!.kind, r.total, r.uom), (LookupKind.bin, 12.0, 'EA'));
      expect(paths.where((p) => p.contains('PCIDInfo')), isEmpty);
    });

    test('a product label also asks VSApp_PCIDInfo for its pallet', () async {
      answer('pr_ProductQR', _rows([_bolt]));
      answer('PCIDInfo', _rows([{'PkgControlHeader_PCID': 'PC9', 'PkgControlHeader_PkgControlStatus': 'ACTIVE', 'PkgControlHeader_BinNum': 'C3'}]));
      final r = await repo.resolve('QR1');
      expect((r!.kind, r.pallet!.pcid, r.pallet!.status), (LookupKind.part, 'PC9', 'ACTIVE'));
      expect(paths.last, '/api/v1/BaqSvc/VSApp_PCIDInfo(JWL)?pr_ProductQR=QR1&pr_Plant=Padegh');
    });

    test('nothing anywhere resolves to null', () async => expect(await repo.resolve('NOPE'), isNull));

    test('stock status: v1 paths, empty filters left out', () async {
      answer('warehse', _rows([{'Warehse_WarehouseCode': 'W1', 'Warehse_Description': 'Main'}]));
      answer('Cust_App', _rows([{'Customer_Name': 'ACME LTD'}]));
      answer('Part_App', _rows([{'Part_PartNum': 'P1', 'Part_PartDescription': 'Bolt'}]));
      answer('NEW_App', _rows([{...{'Customer1_Name': 'ACME LTD', 'Calculated_Batch': 'B7'}, 'PartBin_PartNum': 'P1', 'PartBin_OnhandQty': 5}]));
      expect(await repo.warehouses(), [('W1', 'Main')]);
      expect(await repo.customers(), ['ACME LTD']);
      expect(await repo.parts('ACME LTD'), [('P1', 'Bolt')]);
      final rows = await repo.stock(customer: 'ACME LTD', warehouse: 'W1');
      expect((rows.single.qty, rows.single.batch, rows.single.customer), (5.0, 'B7', 'ACME LTD'));
      expect(paths, [
        '/api/v1/BaqSvc/VS_StockStatus_warehse_App',
        '/api/v1/BaqSvc/VS_StockStatus_Cust_App',
        '/api/v1/BaqSvc/VS_StockStatus_Part_App(JWL)/?VS_CustName=ACME%20LTD',
        '/api/v1/BaqSvc/VS_StockStatus_NEW_App(JWL)/?VS_CustName=ACME%20LTD&VS_Warehouse=W1',
      ]);
    });

    test('not signed in to Epicor gives sample rows and calls nothing', () async {
      when(() => e.signedIn).thenReturn(false);
      expect((await repo.resolve('P-00412'))!.kind, LookupKind.pallet);
      expect(await repo.stock(), isNotEmpty);
      verifyNever(() => e.get(any()));
    });
  });

  group('LookupBloc', () {
    test('scan: found, then not found, then offline', () async {
      final b = LookupBloc(repo);
      answer('pr_PCID=PAL', _rows([_bolt]));
      b.add(const CodeLookedUp(' pal '));
      var s = await b.stream.firstWhere((s) => s.searched);
      expect((s.result!.kind, s.result!.code, s.notFound), (LookupKind.pallet, 'PAL', false));

      b.add(const CodeLookedUp('ZZZ', LookupKind.bin));
      s = await b.stream.firstWhere((s) => s.searched);
      expect((s.notFound, s.error), (true, null));

      when(() => e.get(any())).thenThrow(_offline);
      b.add(const CodeLookedUp('ZZZ'));
      s = await b.stream.firstWhere((s) => s.searched);
      expect((s.error, s.notFound), (_offline.message, false));
      await b.close();
    });
  });

  group('StockBloc', () {
    test('opens with lists, customer loads parts, search shows rows; offline shows the plain error', () async {
      answer('warehse', _rows([{'Warehse_WarehouseCode': 'W1'}]));
      answer('Cust_App', _rows([{'Customer_Name': 'ACME'}]));
      answer('Part_App', _rows([{'Part_PartNum': 'P1'}]));
      answer('NEW_App', _rows([_bolt]));
      final b = StockBloc(repo)..add(const StockOpened());
      var s = await b.stream.firstWhere((s) => !s.busy);
      expect((s.warehouses.single.$1, s.customers.single), ('W1', 'ACME'));

      b.add(const StockCustomerPicked('ACME'));
      s = await b.stream.firstWhere((s) => !s.busy);
      expect(s.parts.single.$1, 'P1');

      b.add(const StockSearched(part: 'P1'));
      s = await b.stream.firstWhere((s) => !s.busy);
      expect((s.searched, s.rows.single.bin), (true, 'C3-B-01'));

      when(() => e.get(any())).thenThrow(_offline);
      b.add(const StockSearched(part: 'P1'));
      s = await b.stream.firstWhere((s) => !s.busy);
      expect((s.error, s.rows.length), (_offline.message, 1)); // last rows kept
      await b.close();
    });
  });

  group('app version check', () {
    test('needsUpdate compares number by number', () {
      expect(needsUpdate('1.04.2026', '0.1.0'), isTrue);
      expect(needsUpdate('0.1.0', '0.1.0'), isFalse);
      expect(needsUpdate('0.1', '0.1.0'), isFalse);
      expect(needsUpdate('0.0.9', '0.1.0'), isFalse);
      expect(needsUpdate('0.1.10', '0.1.9'), isTrue);
    });

    test('appVersion matches pubspec.yaml', () {
      final v = RegExp(r'^version:\s*([\d.]+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);
      expect(appVersion, v);
    });

    for (final (server, blocked) in [('9.0.0', true), ('', false)]) {
      test('login with Epicor asking for "$server" → ${blocked ? 'blocked' : 'allowed'}', () async {
        final s = _Storage();
        when(() => s.write(key: any(named: 'key'), value: any(named: 'value'))).thenAnswer((_) async {});
        final st = SessionStore(s)..enrolment = store.enrolment;
        when(() => e.signIn(any(), any(), any())).thenAnswer((_) async {});
        when(() => e.signOut()).thenReturn(null);
        answer("CompanySvc/Companies('JWL')", {'JWL_WMS_Version_c': server});
        when(() => e.me(any())).thenAnswer((_) async => const EpicorUser('U', 'U', 'JWL', [Company('JWL', 'JWL', 'Padegh')]));
        when(() => e.plants(any())).thenAnswer((_) async => const [Plant('JWL', 'Padegh', 'P')]);
        when(() => e.roleGroups()).thenAnswer((_) async => const {});
        final b = LoginBloc(st, e)..add(const LoginSubmitted('u', 'pw'));
        final r = await b.stream.firstWhere((x) => !x.busy);
        expect(r.error?.contains('out of date') ?? false, blocked);
        expect(r.done, !blocked);
        if (blocked) verify(() => e.signOut()).called(1);
        await b.close();
      });
    }
  });
}
