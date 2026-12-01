import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/epicor/epicor_crypto.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:mocktail/mocktail.dart';

class _Storage extends Mock implements FlutterSecureStorage {}

void main() {
  test('setup QR: accepts https JSON with company and plant, rejects the rest', () {
    final ok = Enrolment.tryParse(jsonEncode({'server': 'https://erp-application.jwllogic.com/e11pilot2100/', 'company': 'JWL', 'plant': 'Padegh'}));
    expect(ok?.server, 'https://erp-application.jwllogic.com/e11pilot2100');
    expect(ok?.host, 'erp-application.jwllogic.com');
    expect(Enrolment.tryParse(jsonEncode({'server': 'http://x', 'company': 'JWL', 'plant': 'P'})), isNull); // not https
    expect(Enrolment.tryParse(jsonEncode({'server': 'https://x', 'company': 'JWL', 'plant': ''})), isNull);
    expect(Enrolment.tryParse('C3-B-32-B'), isNull); // a bin label, not a setup code
  });

  test('PIN is stored salted and hashed, and only the right PIN unlocks', () async {
    final s = _Storage();
    when(() => s.write(key: any(named: 'key'), value: any(named: 'value'))).thenAnswer((_) async {});
    final store = SessionStore(s);
    await store.startShift(Shift(user: 'JWL166', name: 'Ravi', started: DateTime(2026)));
    await store.setPin('1234');
    expect(store.shift!.pinHash, isNot(contains('1234')));
    expect(store.checkPin('1234'), isTrue);
    expect(store.checkPin('4321'), isFalse);
  });

  test('role from Epicor security groups: highest wins, none = worker', () {
    EpicorUser u(List<String> g) => EpicorUser('U', 'U', 'JWL', const [], groups: g);
    expect(u(['MFG', 'WMS_GATE']).role, 'gate');
    expect(u(['WMS_SUP', 'WMS_MGR']).role, 'manager');
    expect(u(['MFG']).role, 'worker');
  });

  test('Epicor password encryption gives one 1024-bit RSA block, random each time', () {
    final a = EpicorCrypto.encrypt('Secret#1'), b = EpicorCrypto.encrypt('Secret#1');
    expect(base64.decode(a).length, 128);
    expect(a, isNot(b)); // OAEP is randomised
  });
}
