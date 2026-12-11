import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/epicor/friendly_error.dart';
import 'package:jwl_wms/core/mock.dart';
import 'package:jwl_wms/core/queue.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:jwl_wms/features/move/bloc/move_bloc.dart';
import 'package:jwl_wms/features/move/data/move_repo.dart';
import 'package:jwl_wms/features/putaway/bloc/putaway_bloc.dart';
import 'package:jwl_wms/features/putaway/data/putaway_repo.dart';
import 'package:mocktail/mocktail.dart';

class _Epicor extends Mock implements EpicorClient {}

void main() {
  late _Epicor e;
  late List<String> calls;
  late SessionStore store;
  // Default Epicor answers; a test overrides one by path.
  final gets = <String, Object>{};
  final posts = <String, Object>{};

  String name(String path) => path.split('?').first.split('/').last.split('(').first;

  setUp(() {
    e = _Epicor();
    calls = [];
    gets
      ..clear()
      ..addAll({
        'VSApp_GetWarehouseCode': {'value': [{'WhseBin_WarehouseCode': 'FG'}]},
        'VS_CheckWhsQtyAvail': {'value': [{'PartBin_OnhandQty': '48'}]},
        'VSApp_CheckExBOE': {'value': [{'UD21_Character03': 'BOE-1'}]},
        'VSApp_GetPCIDTranDetails': {'value': [{'PartTran_Company': 'JWL', 'PartTran_SysDate': '2026-12-03', 'PartTran_SysTime': 1, 'PartTran_TranNum': 9, 'RowIdent': 'R'}]},
      });
    posts
      ..clear()
      ..addAll({
        'MasterInventoryBinTests': {'parameters': {'ds': {'InvTrans': ['checked']}}},
        'PreCommitTransfer': {'parameters': {'requiresUserInput': false, 'ds': {'InvTrans': ['pre']}}},
        'CommitTransferAndUpdateHistory': {'parameters': {'ds': {'TransferHistory': [{'History': 'ok'}]}}},
        'GetNewPCIDDestination': {'parameters': {'ds': {'PCIDBuildSplitMergeDest': [{'Company': 'JWL', 'SysRowID': 'D'}]}}},
        'GetNewPCIDSource': {'parameters': {'ds': {'PCIDBuildSplitMergeSource': [{'Company': 'JWL', 'SysRowID': 'S'}]}}},
        'GetNewPCIDPart': {'parameters': {'ds': {'PCIDBuildSplitMergeSourcePart': [{'Company': 'JWL'}]}}},
        'OnChangeDestPCID': {'parameters': {'destDS': {'PCIDBuildSplitMergeDest': [{'Company': 'JWL', 'PCID': 'P-2'}]}}},
        'GetPkgControlHdrByID2': {'returnObj': {'PkgControlHeaderMerged': [{'WarehouseCode': 'FG', 'BinNum': 'B-9'}]}},
        'OnChangeSourcePCID': {'parameters': {'sourceDS': {'PCIDBuildSplitMergeSource': [{'Company': 'JWL', 'WarehouseCode': 'FG', 'BinNum': 'B-1'}], 'PCIDBuildSplitMergeSourceItem': [{'ItemPartNum': 'X', 'ItemLotNum': 'L', 'PCIDItemSeq': 3, 'ItemQuantity': 10}]}}},
        'NegativeInventoryTest': {'parameters': {'negativeQuantityAction': '', 'message': ''}},
        for (final k in ['OnChangeSourcePartNum', 'OnChangeSourcePartBinNum', 'OnChangeSourcePartLotNum', 'OnChangeSourceQty'])
          k: {'parameters': {'sourcePartDS': {'PCIDBuildSplitMergeSourcePart': [{'Company': 'JWL', 'PartNum': 'X', 'WarehouseCode': 'FG', 'BinNum': 'B-1', 'SourceQuantity': 5}]}}},
      });
    when(() => e.get(any())).thenAnswer((i) async {
      final n = name(i.positionalArguments[0] as String);
      calls.add(n);
      return gets[n] ?? {'value': []};
    });
    when(() => e.post(any(), any())).thenAnswer((i) async {
      final n = name(i.positionalArguments[0] as String);
      calls.add(n);
      return posts[n] ?? {};
    });
    when(() => e.patch(any(), any())).thenAnswer((i) async {
      calls.add('PATCH ${name(i.positionalArguments[0] as String)}');
      return {};
    });
    store = SessionStore()..enrolment = const Enrolment(server: 'https://x.test/e', company: 'JWL', plant: 'P1');
  });

  group('move repo', () {
    test('location move: warehouse for the bin, then the 3-step transfer carrying each step\'s ds', () async {
      await MoveRepo(e, store).post(MoveRepo.locationJob(const Pallet('P-1', 'RM', 'A-1', 'Raw', []), 'B-2'));
      expect(calls, ['VSApp_GetWarehouseCode', 'MasterInventoryBinTests', 'PreCommitTransfer', 'CommitTransferAndUpdateHistory']);
      final first = verify(() => e.post(any(that: endsWith('MasterInventoryBinTests')), captureAny())).captured.single as Map;
      final rows = first['ds']['InvTrans'] as List;
      expect((rows[1]['ToBinNum'], rows[1]['ToWarehouseCode'], rows[1]['RowMod'], rows[0]['PCID']), ('B-2', 'FG', 'U', 'P-1'));
      final commit = verify(() => e.post(any(that: endsWith('CommitTransferAndUpdateHistory')), captureAny())).captured.single as Map;
      expect(commit['ds']['InvTrans'], ['pre']);
    });

    test('a bin-test message stops before anything commits', () async {
      posts['MasterInventoryBinTests'] = {'parameters': {'pcToPCBinMessage': 'Bin is full'}};
      await expectLater(MoveRepo(e, store).post(MoveRepo.locationJob(const Pallet('P-1', 'RM', 'A-1', '', []), 'B-2')), throwsA(isA<EpicorError>().having((x) => x.message, 'm', 'Bin is full')));
      expect(calls.contains('PreCommitTransfer'), isFalse);
    });

    test('product → pallet runs the v1 validation chain, then adds the part', () async {
      await MoveRepo(e, store).post(MoveRepo.productJob(const StockLine('X', 'd', 'L', 'EA', 'FG', 'B-1', 9), 5, 'P-2'));
      expect(calls, [
        'GetNewPCIDSource', 'GetNewPCIDPart', 'OnChangeSourcePartNum', 'OnChangeSourcePartBinNum', 'OnChangeSourcePartLotNum', 'OnChangeSourceQty',
        'NegativeInventoryTest', 'GetNewPCIDDestination', 'OnChangeDestPCID', 'GetPkgControlHdrByID2', 'AddPartToPCIDAndRefreshDest',
      ]);
      final add = verify(() => e.post(any(that: endsWith('AddPartToPCIDAndRefreshDest')), captureAny())).captured.single as Map;
      expect((add['destPCID'], add['destDS']['PCIDBuildSplitMergeDest'][0]['BinNum'], add['destDS']['PCIDBuildSplitMergeDestItem'][0]['MoveQuantity']), ('P-2', 'B-9', 5));
    });

    test('product → pallet: a negative-stock message stops the move', () async {
      posts['NegativeInventoryTest'] = {'parameters': {'message': 'Not enough in B-1'}};
      await expectLater(MoveRepo(e, store).post(MoveRepo.productJob(const StockLine('X', 'd', 'L', 'EA', 'FG', 'B-1', 9), 5, 'P-2')), throwsA(isA<EpicorError>()));
      expect(calls.contains('AddPartToPCIDAndRefreshDest'), isFalse);
    });

    test('pallet → pallet moves one item with its Epicor item seq', () async {
      const src = Pallet('P-1', 'FG', 'B-1', '', [PalletItem('X', 'd', 'L', 'EA', 10)]);
      await MoveRepo(e, store).post(MoveRepo.palletJob(src, src.items.first, 4, 'P-2'));
      expect(calls, ['GetNewPCIDDestination', 'OnChangeDestPCID', 'GetPkgControlHdrByID2', 'GetNewPCIDSource', 'OnChangeSourcePCID', 'NegativeInventoryTest', 'MoveFromSourcePCIDToDestPCIDAndRefresh']);
      final mv = verify(() => e.post(any(that: endsWith('MoveFromSourcePCIDToDestPCIDAndRefresh')), captureAny())).captured.single as Map;
      final item = mv['sourceDS']['PCIDBuildSplitMergeSourceItem'][0];
      expect((item['PCIDItemSeq'], item['MoveQuantity'], mv['destDS']['PCIDBuildSplitMergeDest'][0]['PCID']), (3, 4, 'P-2'));
    });

    const boe = Boe('JWL', ['K1', 'DOC-1', '', ''], 'BOE-1', 50, false);
    const pallet = BondedPallet('P-7', 'X', 'd', 'BND', 'BND-1', 20, 'V');

    test('ex-bond: check BOE, transfer, stamp the part transaction', () async {
      gets['VS_CheckWhsQtyAvail'] = {'value': []}; // pallet not in the target bin yet
      await MoveRepo(e, store).post(MoveRepo.exBondJob(boe, pallet, 'FG-1'));
      expect(calls, ['VSApp_CheckExBOE', 'VSApp_GetWarehouseCode', 'VS_CheckWhsQtyAvail', 'CommitTransfer', 'VSApp_GetPCIDTranDetails', 'PATCH VSApp_UpdatePartTran']);
      final patch = verify(() => e.patch(any(), captureAny())).captured.single as Map;
      expect((patch['PartTran_VS_ExBondBOE_c'], patch['PartTran_TranNum']), ('DOC-1', 9));
    });

    test('ex-bond retry: pallet already in the target bin is not moved again, only stamped (#2)', () async {
      await MoveRepo(e, store).post(MoveRepo.exBondJob(boe, pallet, 'FG-1'));
      expect(calls, ['VSApp_CheckExBOE', 'VSApp_GetWarehouseCode', 'VS_CheckWhsQtyAvail', 'VSApp_GetPCIDTranDetails', 'PATCH VSApp_UpdatePartTran']);
    });

    test('ex-bond: a document from another BOE is refused before moving', () async {
      gets['VSApp_CheckExBOE'] = {'value': [{'UD21_Character03': 'BOE-OTHER'}]};
      await expectLater(MoveRepo(e, store).post(MoveRepo.exBondJob(boe, pallet, 'FG-1')), throwsA(isA<EpicorError>()));
      expect(calls, ['VSApp_CheckExBOE']);
    });

    test('BOE qty update writes UD21 Number20', () async {
      await MoveRepo(e, store).post(MoveRepo.boeJob(boe, 30));
      final body = verify(() => e.post(any(that: endsWith('UD21Svc/UpdateExt')), captureAny())).captured.single as Map;
      expect((body['ds']['UD21'][0]['Key2'], body['ds']['UD21'][0]['Number20']), ('DOC-1', 30));
    });
  });

  group('put-away repo', () {
    const p = PutAwayPallet('P-1', '48 units', 'C2-A-11-C', fromWhse: 'DK', fromBin: 'DK2', toWhse: 'FG', changeAllowed: true);

    test('looks up the warehouse when allowed, checks on hand, then transfers', () async {
      await PutAwayRepo(e, store).post(PutAwayRepo.job(p, 'C2-A-12-C'));
      expect(calls, ['VSApp_GetWarehouseCode', 'VS_CheckWhsQtyAvail', 'MasterInventoryBinTests', 'PreCommitTransfer', 'CommitTransferAndUpdateHistory']);
    });

    test('negative on hand stops the transfer', () async {
      gets['VS_CheckWhsQtyAvail'] = {'value': [{'PartBin_OnhandQty': '-2'}]};
      await expectLater(PutAwayRepo(e, store).post(PutAwayRepo.job(p, 'C2-A-12-C')), throwsA(isA<EpicorError>()));
      expect(calls.contains('MasterInventoryBinTests'), isFalse);
    });
  });

  group('blocs', () {
    Future<S> run<S>(dynamic b, List<Object> events) async {
      for (final ev in events) {
        b.add(ev);
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return b.state as S;
    }

    test('put-away sample: scan pallet, scan bin → done, mock line marked', () async {
      final mock = MockRepo(samples: true);
      final b = PutAwayBloc(mock);
      final s = await run<PutAwayState>(b, [const PutAwayGrnOpened('PA-2231'), const PutAwayScanned('p-00412'), const PutAwayScanned('C2-A-11-C')]);
      expect(s.done, {'P-00412'});
      expect((s.pallet, s.note), (null, 'Put away P-00412 to C2-A-11-C.'));
      expect(mock.byId('PA-2231').lines.first.done, 1);
      expect((await run<PutAwayState>(b, [const PutAwayScanned('X-1')])).error, contains("isn't on PA-2231"));
      await b.close();
    });

    test('put-away real: a refused job shows Epicor\'s message and the pallet stays open', () async {
      final q = OfflineQueue(QueueDb(NativeDatabase.memory()), {'putaway': (_) async => throw const EpicorError('Bin is locked')});
      final b = PutAwayBloc(MockRepo(samples: true), repo: PutAwayRepo(e, store), queue: q);
      when(() => e.get(any(that: contains('VSApp_PutawayDetails')))).thenAnswer((_) async => {'value': [{'MtlQueue_PCID': 'P-1', 'MtlQueue_ToBinNum': 'B-1'}]});
      final s = await run<PutAwayState>(b, [const PutAwayGrnOpened('GRN-1'), const PutAwayScanned('P-1'), const PutAwayScanned('B-2')]);
      expect(s.done, isEmpty);
      expect((s.error, s.pallet), ('Bin is locked', 'P-1'));
      await b.close();
      await q.db.close();
    });

    test('move sample location: pallet then bin posts and resets', () async {
      final b = MoveBloc();
      final s = await run<MoveState>(b, [const MoveTabChanged(MoveTab.location), const MoveScanned('P-9'), const MoveScanned('B-2')]);
      expect((s.pallet, s.note), (null, 'Moved P-9 to B-2.'));
      await b.close();
    });

    test('move real: offline location move is saved, not lost', () async {
      final q = OfflineQueue(QueueDb(NativeDatabase.memory()), {'move': (_) async => throw const EpicorError('no wifi', offline: true)});
      final b = MoveBloc(repo: MoveRepo(e, store), queue: q);
      when(() => e.get(any(that: contains('VSApp_PCIDDetails')))).thenAnswer((_) async => {'value': [{'PkgControlHeader_BinNum': 'A-1', 'PkgControlItem_ItemPartNum': 'X'}]});
      final s = await run<MoveState>(b, [const MoveScanned('P-1'), const MoveScanned('B-2')]);
      expect(s.note, 'Saved: P-1 → B-2.');
      expect((await q.jobsFor('Move')).single.status, 'pending');
      await b.close();
      await q.db.close();
    });

    test('pallet → pallet: same pallet refused; ex-bond over the BOE qty refused', () async {
      final b = MoveBloc();
      var s = await run<MoveState>(b, [const MoveModeChanged(false), const MoveScanned('P-1'), const MoveScanned('P-1')]);
      expect(s.error, 'Source and destination pallet cannot be the same.');
      s = await run<MoveState>(b, [const MoveTabChanged(MoveTab.exbond), BoeChosen(MoveSamples.boes.first.copyLeft(20)), const BondedToggled('P-00590'), const MoveScanned('B-1')]);
      expect(s.error, contains('more than the 20 left'));
      s = await run<MoveState>(b, [const BondedToggled('P-00590'), const BondedToggled('P-00591'), const ExBondInPlace()]);
      expect((s.error, s.note, s.boe?.remaining), (null, 'Cleared 1 pallet on EXB-0091.', 8));
      await b.close();
    });
  });
}

extension on Boe {
  Boe copyLeft(num left) => Boe(company, keys, boe, left, this.any);
}
