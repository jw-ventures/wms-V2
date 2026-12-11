import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/epicor/friendly_error.dart';
import 'package:jwl_wms/core/mock.dart';
import 'package:jwl_wms/core/queue.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:jwl_wms/features/picked_orders/bloc/picked_orders_bloc.dart';
import 'package:jwl_wms/features/picked_orders/data/picked_orders_repo.dart';
import 'package:jwl_wms/features/picking/bloc/group_pick_bloc.dart';
import 'package:jwl_wms/features/picking/data/picking_repo.dart';
import 'package:mocktail/mocktail.dart';

class _Epicor extends Mock implements EpicorClient {}

String _last(Invocation i) => (i.positionalArguments[0] as String).split('?').first.split('/').last;

SessionStore _store() => SessionStore()
  ..enrolment = const Enrolment(server: 'https://x.test/e', company: 'JWL', plant: 'P1')
  ..shift = Shift(user: 'U1', name: 'U', started: DateTime(2026), pinHash: 'h', pinSalt: 's');

const _qRow = {
  'MtlQueue_SysRowID': 'R1', 'MtlQueue_MtlQueueSeq': 7, 'MtlQueue_PartNum': 'P', 'MtlQueue_Quantity': 6, 'MtlQueue_FromBinNum': 'B1',
  'MtlQueue_FromWhse': 'W1', 'MtlQueue_ToWhse': 'W9', 'MtlQueue_OrderNum': 101, 'MtlQueue_OrderLine': 1, 'MtlQueue_OrderRelNum': 1, 'MtlQueue_FromPCID': '',
};

void main() {
  late _Epicor e;
  late List<String> calls;
  setUp(() {
    e = _Epicor();
    calls = [];
  });

  group('M01 pre-post checks', () {
    late PickingRepo repo;
    setUp(() {
      repo = PickingRepo(e, _store());
      when(() => e.post(any(), any())).thenAnswer((i) async {
        calls.add(_last(i));
        return switch (_last(i)) {
          'GetNewIssueReturn' => {'parameters': {'ds': {'IssueReturn': [{'TranQty': 6}]}}},
          'VerifyMtlQueueExists' => {'returnObj': true},
          _ => {'parameters': {}},
        };
      });
    });

    test('looks up the bin warehouse and on-hand before posting', () async {
      when(() => e.get(any())).thenAnswer((i) async {
        calls.add(_last(i));
        return (i.positionalArguments[0] as String).contains('GetWarehouseCode') ? {'value': [{'WhseBin_WarehouseCode': 'W1'}]} : {'value': [{'PartBin_OnhandQty': '10'}]};
      });
      await repo.post({'rowId': 'R1', 'seq': 7, 'empId': 'E', 'qty': 6, 'asked': 6, 'whse': 'W1', 'bin': 'B1', 'pcid': ''});
      expect(calls.take(3), ['VSApp_GetWarehouseCode(JWL)', '', 'PreGetNewIssueReturn']); // VS_CheckWhsQtyAvail(JWL)/?..
      expect(calls.last, 'PerformMaterialMovement');
    });

    test('negative on-hand stops before anything posts', () async {
      when(() => e.get(any())).thenAnswer((i) async =>
          (i.positionalArguments[0] as String).contains('GetWarehouseCode') ? {'value': [{'WhseBin_WarehouseCode': 'W1'}]} : {'value': [{'PartBin_OnhandQty': '-2'}]});
      await expectLater(repo.post({'rowId': 'R1', 'whse': 'W1', 'bin': 'B1'}), throwsA(isA<EpicorError>()));
      verifyNever(() => e.post(any(), any()));
    });
  });

  group('M02 group pick', () {
    test('groups by customer, then posts a line into its order tote', () async {
      final store = _store();
      final repo = PickingRepo(e, store);
      when(() => e.get(any())).thenAnswer((i) async {
        final p = i.positionalArguments[0] as String;
        if (p.contains('PickingTasks')) {
          return {'value': [{'OrderHed_OrderNum': 101, 'Customer_CustNum': 5, 'Customer_Name': 'Acme', 'MtlQueue_FromWhse': 'W1', 'MtlQueue_ToWhse': 'W9'}]};
        }
        if (p.contains('PickingDetails')) return {'value': [_qRow, {..._qRow, 'MtlQueue_OrderNum': 999}]};
        return {'value': [{'WhseBin_WarehouseCode': 'WT'}]};
      });
      when(() => e.post(any(), any())).thenAnswer((i) async => (i.positionalArguments[0] as String).endsWith('VerifyMtlQueueExists') ? {'returnObj': true} : {});
      final tasks = MockRepo(samples: true);
      final b = GroupPickBloc(tasks, repo);
      b.add(const GroupPicksLoaded());
      await Future<void>.delayed(Duration.zero);
      final t = tasks.ofType(TaskType.groupPick).single as GroupTask;
      expect((t.custNum, t.lines.length, t.lines.single.desc), (5, 1, 'For SO-101'));

      b.add(ToteScanned(t, 'SO-101', 't-01'));
      await Future<void>.delayed(Duration.zero);
      expect(b.state.totes[t.id], {'SO-101': 'T-01'});

      t.lines.single.done = 4;
      await repo.post(PickingRepo.job(t, t.lines.single));
      final body = verify(() => e.post(any(that: endsWith('/PerformMaterialMovement')), captureAny())).captured.single as Map;
      final rec = body['ds']['IssueReturn'][0] as Map;
      expect((body['plNegQtyAction'], rec['TranQty'], rec['ToBinNum'], rec['ToWarehouseCode'], rec['MtlQueueRowId']), (true, 4, 'T-01', 'WT', 'R1'));
      await b.close();
    });
  });

  group('M03/M16 shipment', () {
    late PickedOrdersRepo repo;
    setUp(() {
      repo = PickedOrdersRepo(e, _store());
      when(() => e.get(any())).thenAnswer((_) async => {
            'returnObj': {
              'PickedOrders': [
                {'SysRowID': 'A', 'OrderNum': 1, 'OrderLine': 1},
                {'SysRowID': 'B', 'OrderNum': 2, 'OrderLine': 1},
              ],
              'MtlQueue': [],
            }
          });
    });

    test('GetRows → OnChange per line → PrePickedOrders → ProcessPickedOrder returns PackNum', () async {
      when(() => e.post(any(), any())).thenAnswer((i) async {
        calls.add(_last(i));
        return _last(i) == 'ProcessPickedOrder' ? {'returnObj': {'ShipHeadList': [{'PackNum': 77}]}} : {'parameters': {}};
      });
      expect(await repo.createShipment({'A'}), 77);
      expect(calls, ['OnChangePickeOrdersIsSelected', 'PrePickedOrders', 'ProcessPickedOrder']);
      final ds = verify(() => e.post(any(that: endsWith('ProcessPickedOrder')), captureAny())).captured.single['ds'] as Map;
      expect([for (final r in ds['PickedOrders'] as List) (r['IsSelected'], r['RowMod'])], [(true, 'U'), (false, '')]);
    });

    test('bloc: an Epicor warning asks first; go ahead makes the shipment', () async {
      when(() => e.post(any(), any())).thenAnswer((i) async => switch (_last(i)) {
            'PrePickedOrders' => {'parameters': {'vMessage': 'Credit hold'}},
            'ProcessPickedOrder' => {'returnObj': {'ShipHeadList': [{'PackNum': 9}]}},
            _ => {'parameters': {}},
          });
      final b = PickedOrdersBloc(repo);
      b.add(const ShipmentRequested({'A'}));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect((b.state.warning, b.state.packNum), ('Credit hold', null));
      verifyNever(() => e.post(any(that: endsWith('ProcessPickedOrder')), any()));
      b.add(const ShipmentRequested({'A'}, goAhead: true));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(b.state.packNum, 9);
      await b.close();
    });
  });

  group('M04 unpick', () {
    final row = {'SysRowID': 'A', 'OrderNum': 1, 'OrderLine': 2, 'OrderRelNum': 1, 'PartNum': 'P', 'LotNum': 'L', 'Quantity': 6, 'UOM': 'EA', 'WarehouseCode': 'SHIP', 'BinNum': 'DOCK', 'PCID': 'PC1'};

    test('repo runs the v1 sequence after the pallet and bin checks', () async {
      final repo = PickedOrdersRepo(e, _store());
      when(() => e.get(any())).thenAnswer((i) async {
        calls.add(_last(i));
        return {'value': [{'WhseBin_WarehouseCode': 'W1', 'PkgControlHeader_PCID': 'PC1'}]};
      });
      when(() => e.post(any(), any())).thenAnswer((i) async {
        calls.add(_last(i));
        return switch (_last(i)) {
          'GetNewIssueReturn' => {'parameters': {'ds': {'IssueReturn': [{'Company': 'JWL', 'SysRowID': 'S'}]}}},
          'PreUnpickTransaction' => {'parameters': {'ds': {'UnpickTransaction': [{'OrderNum': 1, 'UnpickQty': 6, 'SysRowID': 'U'}]}}},
          'PrePerformMaterialMovement' => {'parameters': {'ds': {'IssueReturn': [{'TranQty': 6, 'ToBinNum': 'x'}]}}},
          _ => {},
        };
      });
      await repo.unpick(PickedOrdersRepo.unpickJob(row, 'c1-a-01'));
      expect(calls.map((c) => c.split('(').first), [
        'VSApp_UnpickPostPCID', 'VSApp_GetWarehouseCode', 'GetNewIssueReturn', 'PreUnpickTransaction', 'PrePerformMaterialMovement', 'PerformMaterialMovement', '_UnpickTransaction',
      ]);
      final last = verify(() => e.post(any(that: endsWith('_UnpickTransaction')), captureAny())).captured.single['ds']['UnpickTransaction'][0] as Map;
      expect((last['ToBin'], last['ToWhse'], last['SysRowID']), ('C1-A-01', 'W1', 'U'));
    });

    test('bloc queues the unpick; a refusal keeps the line and says why', () async {
      final q = OfflineQueue(QueueDb(NativeDatabase.memory()), {'unpick': (_) async => throw const EpicorError('Bin is locked')});
      final b = PickedOrdersBloc(PickedOrdersRepo(e, _store()), queue: q);
      b.add(UnpickRequested(row, 'C1'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((b.state.unpicked?.key, b.state.unpicked?.refused), ('SO-1/2', 'Bin is locked'));
      await b.close();
      await q.db.close();
    });
  });
}
