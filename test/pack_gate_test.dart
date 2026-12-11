import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/epicor/friendly_error.dart';
import 'package:jwl_wms/core/queue.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:jwl_wms/features/gate/bloc/gate_bloc.dart';
import 'package:jwl_wms/features/gate/data/gate_repo.dart';
import 'package:jwl_wms/features/pack/bloc/pack_bloc.dart';
import 'package:jwl_wms/features/pack/data/pack_repo.dart';
import 'package:mocktail/mocktail.dart';

class _Epicor extends Mock implements EpicorClient {}

SessionStore _store() => SessionStore()
  ..enrolment = const Enrolment(server: 'https://x.test/e', company: 'JWL', plant: 'P1')
  ..shift = Shift(user: 'U1', name: 'U', started: DateTime(2026));

String _last(Invocation i) => (i.positionalArguments[0] as String).split('?').first.replaceAll(RegExp(r'/$'), '').split('/').last.split('(').first;

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  late _Epicor e;
  late List<String> calls;
  setUp(() {
    e = _Epicor();
    calls = [];
    when(() => e.post(any(), any())).thenAnswer((i) async {
      calls.add('POST ${_last(i)}');
      return {};
    });
    when(() => e.patch(any(), any())).thenAnswer((i) async {
      calls.add('PATCH ${_last(i)}');
      return {};
    });
  });

  group('gate', () {
    final pass = GatePass(gateNo: 'G1', detail: const {'UD100_Character01': 'MH12', 'UD100_Key2': 'K2', 'UD100_Key3': 'K3', 'Calculated_MaxNum': '7'}, points: const ['PP1'], custOrVend: '2');

    test('new entry: head is an add with fresh keys, accept touches only CheckBox01', () {
      final j = GateRepo.job(pass, GateAction.accept, company: 'JWL', user: 'U1', point: 'PP1', invoice: 'INV9', now: DateTime(2026, 12, 3));
      final h = j['head'] as Map, r = j['row'] as Map;
      expect((h['RowMod'], h['Key2'], h['Key3'], h['Key4'], h['ShortChar02'], h['ShortChar04'], h['ShortChar08']), ('A', '26-27/7', 'G1', 'K2', 'PP1', 'INV9', 'U1'));
      expect((h['Key1'] as String).length, 36);
      expect(r.keys.where((k) => '$k'.contains('CheckBox')), ['CheckBox01']);
      expect((r['CheckBox01'], r['RowMod']), (true, 'U'));
    });

    test('finished entry (mode 2): reject patches every box, only the reason set', () {
      final done = GatePass(gateNo: 'G1', detail: pass.detail, custOrVend: '2', existing: const {'Calculated_VechEntryComp': 1, 'UD16_Key1': 'X1', 'UD16_Company': 'JWL'});
      final r = GateRepo.job(done, GateAction.reject, company: 'JWL', user: 'U1', reason: 14, remark: 'pests')['row'] as Map;
      expect(r.keys.where((k) => '$k'.contains('CheckBox')).length, 25);
      expect([for (final k in r.keys) if (r[k] == true) k], ['CheckBox14']);
      expect((r['Key1'], r['Character03'], r['Character04']), ('X1', 'pests', ''));
    });

    test('post: an existing UD16 row excuses a failed head, then UpdateExt runs', () async {
      when(() => e.post(any(that: endsWith('UD16s')), any())).thenThrow(const EpicorError('exists'));
      when(() => e.get(any())).thenAnswer((_) async => {'value': [{'UD16_Key1': 'X'}]});
      await GateRepo(e, _store()).post(GateRepo.job(pass, GateAction.accept, company: 'JWL', user: 'U1'));
      expect(calls, ['POST UpdateExt']);
    });

    test('post: UpdateExt row errors in the body fail the job instead of passing silently (#6)', () async {
      when(() => e.post(any(that: endsWith('UpdateExt')), any())).thenAnswer((_) async => {
            'parameters': {'errorsOccurred': true},
            'returnObj': {
              'BOUpdError': [
                {'ErrorText': 'Gate entry is closed'},
              ],
            },
          });
      await expectLater(GateRepo(e, _store()).post(GateRepo.job(pass, GateAction.accept, company: 'JWL', user: 'U1')),
          throwsA(isA<EpicorError>().having((x) => x.message, 'message', 'Gate entry is closed')));
    });

    test('post: a failed head with no UD16 row stops before UpdateExt', () async {
      when(() => e.post(any(that: endsWith('UD16s')), any())).thenThrow(const EpicorError('bad'));
      when(() => e.get(any())).thenAnswer((_) async => {'value': []});
      await expectLater(GateRepo(e, _store()).post(GateRepo.job(pass, GateAction.accept, company: 'JWL', user: 'U1')), throwsA(isA<EpicorError>()));
      expect(calls, isEmpty);
    });

    test('bloc: scan loads, reject needs a reason, then queues a gate job', () async {
      final sent = <Map<String, dynamic>>[];
      final q = OfflineQueue(QueueDb(NativeDatabase.memory()), {'gate': (p) async => sent.add(p)});
      when(() => e.get(any())).thenAnswer((i) async => switch (_last(i)) {
            'VSApp_VehicleRejGetDetails' => {'value': [{'UD100_Character01': 'MH12'}]},
            'VSApp_VehicleRejShiptoPurP' => {'value': [{'Calculated_CustOrVend': '1', 'Calculated_ShipTo': 'ST1'}]},
            _ => {'value': []},
          });
      final b = GateBloc(repo: GateRepo(e, _store()), queue: q, store: _store());
      b.add(const GatePassScanned('G1'));
      await _settle();
      expect((b.state.pass?.vehicleNo, b.state.point), ('MH12', 'ST1'));
      b.add(const GateSubmitted(GateAction.reject));
      await _settle();
      expect(b.state.error, 'Pick a reason.');
      b.add(const GateSubmitted(GateAction.reject, reason: 3));
      await _settle();
      expect((b.state.sent?.action, sent.single['action'], (sent.single['head'] as Map)['ShortChar01']), (GateAction.reject, 'reject', 'ST1'));
      await b.close();
      await q.db.close();
    });
  });

  group('pack', () {
    final line = {'ShipHead_PackNum': 5, 'OrderHed_OrderNum': 9, 'PickedOrders_OrderLine': 1, 'PickedOrders_OrderRelNum': 1, 'PickedOrders_PartNum': 'P', 'PickedOrders_Quantity': '10', 'PickedOrders_UOM': 'EA', 'Part_NetWeight': '0.5', 'Calculated_ProductQR': 'QR'};

    test('ship line body carries qty, weight and WMSAPP', () {
      final b = PackRepo.lineJob(line, 4, company: 'JWL', plant: 'P1')['body'] as Map;
      expect((b['OurInventoryShipQty'], b['TotalNetWeight'], b['VS_TranFrm_c'], b['RowMod'], b['PackNum']), ('4', '2.0', 'WMSAPP', 'A', 5));
    });

    test('complete: legal number then ReadyToInvoice; skipped when already numbered', () async {
      var legal = '';
      when(() => e.get(any())).thenAnswer((_) async => {'value': [{'ShipHead_LegalNumber': legal, 'ShipHead_ShipDate': '2026-12-03T00:00:00', 'ShipHead_Company': 'JWL'}]});
      final r = PackRepo(e, _store());
      await r.post(PackRepo.completeJob(5));
      expect(calls, ['POST AssignLegalNumber', 'PATCH CustShips']);
      verify(() => e.patch('/api/v1/Erp.BO.CustShipSvc/CustShips(JWL,5)', {'ReadyToInvoice': true}));
      calls.clear();
      legal = 'DO/26/001';
      await r.post(PackRepo.completeJob(5));
      expect(calls, ['PATCH CustShips']);
    });

    test('unpick: move only when CheckMtlMove has no row, then unpick and back on the pallet', () async {
      var moved = false;
      when(() => e.get(any())).thenAnswer((i) async => switch (_last(i)) {
            'VSApp_UnpickPostPCID' => {'value': [{'PkgControlHeader_PCID': 'PC1'}]},
            'VSApp_GetWarehouseCode' => {'value': [{'WhseBin_WarehouseCode': 'W1'}]},
            _ => {'value': moved ? [{'x': 1}] : []},
          });
      final r = PackRepo(e, _store());
      await r.post(PackRepo.unpickJob(line, 6, 'DROP-1'));
      expect(calls, ['POST PerformMaterialMovement', 'POST _UnpickTransaction', 'POST AddPartToPCIDAndRefreshDest']);
      calls.clear();
      moved = true; // a retry after the move posted
      await r.post(PackRepo.unpickJob(line, 6, 'DROP-1'));
      expect(calls, ['POST _UnpickTransaction', 'POST AddPartToPCIDAndRefreshDest']);
    });

    test('checklist: gate pass and PO looked up, merged into the CustShips patch', () async {
      when(() => e.get(any())).thenAnswer((i) async => _last(i) == 'VS_GRN_GE' ? {'value': [{'UD100_ShortChar05': 'SEAL1', 'UD100_Character02': 'Raju'}]} : {'value': [{'OrderHed_PONum': 'PO77'}]});
      await PackRepo(e, _store()).post(PackRepo.infoJob(5, {'VS_FirstTemp_c': '4'}, gatePass: 'GE1', orderNum: 9));
      final body = verify(() => e.patch(any(), captureAny())).captured.single as Map;
      expect((body['VS_FirstTemp_c'], body['VS_GatePassNum_c'], body['VS_SealNo_c'], body['Vs_Driver_c'], body['VS_InvoiceNum_c']), ('4', 'GE1', 'SEAL1', 'Raju', 'PO77'));
    });

    test('bloc: scan selects a line at full qty; complete waits for unsent lines; checklist validates', () async {
      var online = false;
      final q = OfflineQueue(QueueDb(NativeDatabase.memory()), {
        'pack': (p) async {
          if (!online) throw const EpicorError('no wifi', offline: true);
        },
      });
      when(() => e.get(any())).thenAnswer((i) async => switch (_last(i)) {
            'VSApp_PackDetails' => {'value': [{'ShipHead_PackNum': 5}]},
            'VSApp_PackLines' => {'value': [line]},
            'VSApp_PackDetailInfo' => {'value': online ? [{'ShipDtl_PartNum': 'P'}] : []},
            _ => {'value': []},
          });
      final b = PackBloc(repo: PackRepo(e, _store()), queue: q, store: _store());
      b.add(const PackOpened('5'));
      await _settle();
      b.add(const PackScanned('qr'));
      await _settle();
      expect((b.state.selected, b.state.ship[0]), (0, 10));
      b.add(const PackCompleted());
      await _settle();
      expect(b.state.error, contains('waiting to sync'));
      online = true;
      await q.flush();
      b.add(const PackCompleted());
      await _settle();
      expect((b.state.error, b.state.done?.what), (null, 'completed'));
      b.add(const ChecklistSubmitted({'VS_FirstTemp_c': '0.00', 'VS_LastTemp_c': '4', 'VS_DockNum_c': 'D1'}, gatePass: 'GE1'));
      await _settle();
      expect(b.state.error, contains('First temperature'));
      await b.close();
      await q.db.close();
    });
  });
}
