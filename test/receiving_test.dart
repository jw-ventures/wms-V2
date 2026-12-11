import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/core/epicor/attachment_repo.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/epicor/friendly_error.dart';
import 'package:jwl_wms/core/mock.dart';
import 'package:jwl_wms/core/queue.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:jwl_wms/features/receiving/bloc/receiving_bloc.dart';
import 'package:jwl_wms/features/receiving/data/receiving_repo.dart';
import 'package:mocktail/mocktail.dart';

class _Epicor extends Mock implements EpicorClient {}

class _Storage extends Mock implements FlutterSecureStorage {}

void main() {
  late _Epicor e;
  late List<String> calls;
  late ReceivingRepo repo;
  final store = SessionStore(_Storage())
    ..enrolment = const Enrolment(server: 'https://x.test/e', company: 'JWL', plant: 'P1')
    ..shift = Shift(user: 'U1', name: 'U', started: DateTime(2026));
  final asn = Asn(id: 'PS1', company: 'JWL', plant: 'P1', vendorNum: 7, poNum: 55, head: {'VS_FirstTemp_c': '4', 'VS_LastTemp_c': '5'});
  final line = AsnLine(poNum: 55, poLine: 1, poRel: 1, part: 'P', uom: 'KG', orderQty: 10, lot: 'L1');
  const input = ReceiveInput(qty: 4, bin: 'B1', pcid: 'PC1');

  String last(Invocation i) => (i.positionalArguments[0] as String).split('/').last.split('?').first;

  setUp(() {
    e = _Epicor();
    calls = [];
    repo = ReceivingRepo(e, store, AttachmentRepo(e));
    when(() => e.signedIn).thenReturn(true);
    when(() => e.get(any())).thenAnswer((i) async {
      calls.add('GET ${last(i)}');
      return switch (last(i)) {
        'VSApp_GetWarehouseCodeForGRN(JWL)' => {'value': [{'WhseBin_WarehouseCode': 'W1'}]},
        'VSApp_ReceivedQtyonPOLines(JWL)' => {'value': [{'Calculated_ReceivedQty': '6'}]},
        'VSApp_ASNDetails(JWL)' => {'value': [{'PODetail_OrderQty': '10', 'Calculated_ReceiptQty': '10'}]},
        _ => {'value': []},
      };
    });
    when(() => e.post(any(), any())).thenAnswer((i) async {
      calls.add('POST ${last(i)}');
      return switch (last(i)) {
        'RcvDtls' => {'Company': 'JWL', 'VendorNum': 7, 'PurPoint': '', 'PackSlip': 'PS1', 'PackLine': 3, 'POIUM': 'KG', 'POPUM': 'BAG'},
        'GetDtlVenQtyInfo' => {'parameters': {'ds': {'RcvDtl': [{'OurQty': 80, 'VendorQty': 4, 'IUM': 'KG', 'PUM': 'BAG'}]}}},
        'FileExists' => {'returnObj': calls.where((c) => c.endsWith('FileExists')).length < 2},
        'UploadFile' => {'returnObj': r'\\srv\RcvHead\x.jpg'},
        _ => {},
      };
    });
    when(() => e.patch(any(), any())).thenAnswer((i) async {
      calls.add('PATCH ${last(i)}');
      return null;
    });
  });

  test('line post: warehouse from bin, received qty, create, then convert supplier qty and patch', () async {
    await repo.post(ReceivingRepo.lineJob(asn, line, input));
    expect(calls, ['GET VSApp_GetWarehouseCodeForGRN(JWL)', 'GET GetByID', 'GET VSApp_ReceivedQtyonPOLines(JWL)', 'POST RcvDtls', 'POST GetDtlVenQtyInfo', 'PATCH RcvDtls(JWL,7,\'\',PS1,3)']);
    final body = verify(() => e.post(any(that: endsWith('/RcvDtls')), captureAny())).captured.single as Map;
    expect((body['WareHouseCode'], body['BinNum'], body['PCID'], body['LotNum'], body['ReceivedComplete'], body['VS_TranFrm_c']), ('W1', 'B1', 'PC1', 'L1', true, 'WMSAPP'));
    final patch = verify(() => e.patch(any(), captureAny())).captured.single as Map;
    expect((patch['OurQty'], patch['VendorQty']), ('80', '4'));
  });

  test('line retry: a pallet already on the receipt for this PO line is not received twice (#2)', () async {
    when(() => e.get(any(that: contains('GetByID')))).thenAnswer((_) async => {
          'returnObj': {
            'RcvDtl': [
              {'PCID': 'PC1', 'PONum': 55, 'POLine': 1, 'PORelNum': 1},
            ],
          },
        });
    await repo.post(ReceivingRepo.lineJob(asn, line, input));
    expect(calls.where((c) => c.startsWith('POST')), isEmpty);
  });

  test('chosen warehouse that does not hold the bin is refused before anything posts', () async {
    await expectLater(repo.post(ReceivingRepo.lineJob(asn, line, const ReceiveInput(qty: 4, bin: 'B1', pcid: 'PC1', warehouse: 'W9'))), throwsA(isA<EpicorError>()));
    verifyNever(() => e.post(any(), any()));
  });

  test('complete: header patch, all lines received → legal number, then received flag', () async {
    await repo.post(ReceivingRepo.completeJob(asn, 'U1'));
    expect(calls, ["PATCH Receipts(JWL,7,'',PS1)", 'GET VSApp_ASNDetails(JWL)', 'POST AssignLegalNumber', "PATCH Receipts(JWL,7,'',PS1)"]);
    final flag = verify(() => e.patch(any(), captureAny())).captured.last as Map;
    expect(flag, {'SaveForInvoicing': true, 'ReceivePerson': 'U1', 'Received': true});
  });

  test('complete with a short line stops after saving the checklist', () async {
    when(() => e.get(any())).thenAnswer((_) async => {'value': [{'PODetail_OrderQty': '10', 'Calculated_ReceiptQty': '6'}]});
    await expectLater(repo.post(ReceivingRepo.completeJob(asn, 'U1')), throwsA(isA<EpicorError>()));
    verifyNever(() => e.post(any(that: endsWith('AssignLegalNumber')), any()));
  });

  test('photo: FileExists until free, UploadFile, then UpdateMaster with the RcvHeadAttch row', () async {
    final f = File('${Directory.systemTemp.path}/grn_test.jpg')..writeAsBytesSync(Uint8List.fromList([1, 2, 3]));
    await repo.post(ReceivingRepo.photoJob(asn, 'SealNumber', 'Seal Number', f.path));
    expect(calls, ['POST FileExists', 'POST FileExists', 'POST UploadFile', 'POST UpdateMaster']);
    final up = verify(() => e.post(any(that: endsWith('UploadFile')), captureAny())).captured.single as Map;
    expect(up['fileName'], matches(r'^PS1-SealNumber-02-\d{8}\.jpg$'));
    final um = verify(() => e.post(any(that: endsWith('UpdateMaster')), captureAny())).captured.single as Map;
    expect(um['ds']['RcvHeadAttch'][0]['FileName'], r'\\srv\RcvHead\x.jpg');
  });

  test('bloc: a received line goes through the queue and updates the ASN', () async {
    final q = OfflineQueue(QueueDb(NativeDatabase.memory()), {'grn': repo.post});
    final b = ReceivingBloc(MockRepo(samples: true), repo: repo, queue: q);
    b.state.asns
      ..clear()
      ..add(asn..lines.add(line));
    b.add(const LineReceived('PS1', 1, input));
    final s = await b.stream.firstWhere((s) => s.result != null);
    expect((s.result!.refused, s.result!.queued, line.receivedQty, s.lastBin), (null, false, 4.0, 'B1'));
    expect(calls, contains('POST RcvDtls'));
    await b.close();
    await q.db.close();
  });

  test('bloc: missing pallet is refused without touching Epicor', () async {
    final b = ReceivingBloc(MockRepo(samples: true));
    final id = b.state.asns.first.id;
    b.add(LineReceived(id, 1, const ReceiveInput(qty: 1, bin: 'B', pcid: '')));
    final s = await b.stream.firstWhere((s) => s.result != null);
    expect(s.result!.refused, contains('pallet'));
    await b.close();
  });
}
