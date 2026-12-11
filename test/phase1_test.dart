import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/epicor/epicor_crypto.dart';
import 'package:jwl_wms/core/media.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:jwl_wms/features/auth/bloc/session_bloc.dart';
import 'package:jwl_wms/features/enrol/bloc/enrol_bloc.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:mocktail/mocktail.dart';

class _Storage extends Mock implements FlutterSecureStorage {}

class _Epicor extends Mock implements EpicorClient {}

List<int> sha256(String v) => SHA256Digest().process(Uint8List.fromList(utf8.encode(v)));

void main() {
  test('setup QR: accepts https JSON with company and plant, rejects the rest', () {
    final ok = Enrolment.tryParse(jsonEncode({'server': 'https://erp-application.jwllogic.com/e11pilot2100/', 'company': 'JWL', 'plant': 'Padegh'}));
    expect(ok?.server, 'https://erp-application.jwllogic.com/e11pilot2100');
    expect(ok?.host, 'erp-application.jwllogic.com');
    expect(Enrolment.tryParse(jsonEncode({'server': 'http://x', 'company': 'JWL', 'plant': 'P'})), isNull); // not https
    expect(Enrolment.tryParse(jsonEncode({'server': 'https://x', 'company': 'JWL', 'plant': ''})), isNull);
    expect(Enrolment.tryParse('C3-B-32-B'), isNull); // a bin label, not a setup code
  });

  test('setup QR for an unknown server is refused; a known one is accepted (#7)', () async {
    final bloc = EnrolBloc(SessionStore(_Storage()), _Epicor());
    bloc.add(QrScanned(jsonEncode({'server': 'https://evil.example/e11live2100', 'company': 'JWL', 'plant': 'P'})));
    expect((await bloc.stream.first).error, contains('evil.example'));
    bloc.add(QrScanned(jsonEncode({'server': '${epicorServers['Live']}/', 'company': 'JWL', 'plant': 'P'})));
    expect((await bloc.stream.first).pending?.server, epicorServers['Live']);
    await bloc.close();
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

  test('5 wrong PINs end the shift and wipe the saved password (#1)', () async {
    final s = _Storage();
    when(() => s.write(key: any(named: 'key'), value: any(named: 'value'))).thenAnswer((_) async {});
    when(() => s.delete(key: any(named: 'key'))).thenAnswer((_) async {});
    final store = SessionStore(s)..enrolment = const Enrolment(server: 'https://x.test/e', company: 'JWL', plant: 'P1');
    await store.startShift(Shift(user: 'JWL166', name: 'Ravi', started: DateTime.now()));
    await store.setPin('1234');
    store.locked = true;
    final epicor = _Epicor();
    when(epicor.signOut).thenReturn(null);
    final bloc = SessionBloc(store, epicor);
    for (var i = 1; i < SessionStore.maxPinTries; i++) {
      bloc.add(const UnlockRequested('0000'));
      await bloc.stream.firstWhere((st) => st.wrongPins == i);
    }
    expect(store.shift, isNotNull); // still in shift after 4 misses
    bloc.add(const UnlockRequested('0000'));
    await bloc.stream.firstWhere((st) => !st.inShift);
    expect(store.shift, isNull);
    verify(() => s.delete(key: 'shift_pw')).called(1);
    await bloc.close();
  });

  test('a PIN set by the old SHA-256 hash still unlocks; new PINs use PBKDF2 (#1)', () async {
    final s = _Storage();
    when(() => s.write(key: any(named: 'key'), value: any(named: 'value'))).thenAnswer((_) async {});
    final store = SessionStore(s);
    await store.startShift(Shift(user: 'U', name: 'U', started: DateTime(2026), pinSalt: 'salt', pinHash: base64.encode(sha256('salt:1234'))));
    expect(store.checkPin('1234'), isTrue);
    await store.setPin('5678');
    expect(store.shift!.pinHash, startsWith('pbkdf2-sha256'));
    expect(store.checkPin('5678'), isTrue);
  });

  test('a camera photo is moved out of the cache into the app folder (#11)', () async {
    final tmp = await Directory.systemTemp.createTemp('proof');
    final cached = await File('${tmp.path}/cache_123.jpg').writeAsBytes([1, 2, 3]);
    final kept = await keepProof(cached.path, Directory('${tmp.path}/docs'));
    expect(kept, contains('/docs/proof/'));
    expect(await File(kept).readAsBytes(), [1, 2, 3]);
    expect(cached.existsSync(), isFalse);
    await tmp.delete(recursive: true);
  });

  test('role from Epicor security groups via the team-edited map: highest wins, none = worker', () {
    const map = {'G_GATE': 'gate', 'G_SUP': 'supervisor', 'G_MGR': 'manager'};
    EpicorUser u(List<String> g) => EpicorUser('U', 'U', 'JWL', const [], groups: g);
    expect(u(['MFG', 'G_GATE']).roleFrom(map), 'gate');
    expect(u(['G_SUP', 'G_MGR']).roleFrom(map), 'manager');
    expect(u(['MFG']).roleFrom(map), 'worker');
    expect(u(['G_SUP']).roleFrom(const {}), 'worker'); // nothing set up in Epicor yet
  });

  test('shift is 9 hours from the chosen start and knows when it is over', () {
    final s = Shift(user: 'U', name: 'U', started: DateTime(2026, 12, 3, 6));
    expect(s.ends, DateTime(2026, 12, 3, 15));
    expect(Shift(user: 'U', name: 'U', started: DateTime.now().subtract(const Duration(hours: 9, minutes: 1))).over, isTrue);
    expect(Shift(user: 'U', name: 'U', started: DateTime.now()).over, isFalse);
  });

  test('Epicor password encryption gives one 1024-bit RSA block, random each time', () {
    final a = EpicorCrypto.encrypt('Secret#1'), b = EpicorCrypto.encrypt('Secret#1');
    expect(base64.decode(a).length, 128);
    expect(a, isNot(b)); // OAEP is randomised
  });
}
