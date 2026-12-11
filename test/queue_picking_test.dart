import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/epicor/friendly_error.dart';
import 'package:jwl_wms/core/queue.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:jwl_wms/features/picking/data/picking_repo.dart';
import 'package:mocktail/mocktail.dart';

class _Epicor extends Mock implements EpicorClient {}

void main() {
  test('queue: success removes, offline keeps order and stops, refusal marks failed and moves on', () async {
    var offline = true;
    final sent = <int>[];
    final q = OfflineQueue(QueueDb(NativeDatabase.memory()), {
      'x': (p) async {
        if (offline) throw const EpicorError('no wifi', offline: true);
        if (p['n'] == 2) throw const EpicorError('Bin is locked');
        sent.add(p['n'] as int);
      },
    });
    await q.add('x', 'T · 1', {'n': 1});
    await q.add('x', 'T · 2', {'n': 2});
    await q.add('x', 'T · 3', {'n': 3});
    expect(await q.count(), 3); // nothing lost while offline
    offline = false;
    expect(await q.flush(), 1); // 1 and 3 sent, 2 refused
    expect(sent, [1, 3]);
    final left = await q.jobsFor('T');
    expect((left.single.status, left.single.error), ('failed', 'Bin is locked'));
    await q.db.close();
  });

  test('queue: a signed-out job stays pending and stops the flush, it is not marked failed (#3)', () async {
    var signedOut = true;
    final sent = <int>[];
    final q = OfflineQueue(QueueDb(NativeDatabase.memory()), {
      'x': (p) async {
        if (signedOut) throw const EpicorError('ended', signedOut: true);
        sent.add(p['n'] as int);
      },
    });
    await q.add('x', 'T · 1', {'n': 1});
    await q.add('x', 'T · 2', {'n': 2});
    expect((await q.jobsFor('T')).map((j) => j.status), ['pending', 'pending']);
    signedOut = false;
    expect(await q.flush(), 0);
    expect(sent, [1, 2]);
    await q.db.close();
  });

  test('queue: a job only posts under the user who made it (#8)', () async {
    var who = 'A';
    final sent = <String>[];
    final q = OfflineQueue(QueueDb(NativeDatabase.memory()), {'x': (p) async => sent.add('${p['n']}:$who')}, user: () => who);
    await q.db.into(q.db.jobs).insert(JobsCompanion.insert(kind: 'x', label: 'T · 1', payload: '{"n":1,"_user":"B"}'));
    await q.add('x', 'T · 2', {'n': 2});
    expect(sent, ['2:A']); // B's job waits
    who = 'B';
    await q.flush();
    expect(sent, ['2:A', '1:B']);
    await q.db.close();
  });

  test('a write that timed out waiting for the answer is not treated as offline (#2)', () {
    DioException timeout(String method) => DioException(requestOptions: RequestOptions(path: '/x', method: method), type: DioExceptionType.receiveTimeout);
    final post = EpicorError.from(timeout('POST'));
    expect((post.offline, post.unsure), (false, true));
    final get = EpicorError.from(timeout('GET'));
    expect((get.offline, get.unsure), (true, false));
  });

  group('picking post (IssueReturn sequence)', () {
    late _Epicor e;
    late List<String> calls;
    late PickingRepo repo;
    const job = {'rowId': 'R1', 'seq': 7, 'empId': 'E9', 'qty': 4, 'asked': 6};

    setUp(() {
      e = _Epicor();
      calls = [];
      repo = PickingRepo(e, SessionStore());
      when(() => e.post(any(), any())).thenAnswer((i) async {
        final path = (i.positionalArguments[0] as String).split('/').last;
        calls.add(path);
        return switch (path) {
          'PreGetNewIssueReturn' => {'parameters': {'pcAction': ''}},
          'GetNewIssueReturn' => {'parameters': {'ds': {'IssueReturn': [{'TranQty': 6, 'PartNum': 'P'}]}}},
          'VerifyMtlQueueExists' => {'returnObj': true},
          'PrePerformMaterialMovement' => {'parameters': {'requiresUserInput': false, 'ds': {'IssueReturn': [{'TranQty': 4, 'PartNum': 'P', 'checked': 1}]}}},
          'MasterInventoryBinTests' => {'parameters': {}},
          _ => {},
        };
      });
    });

    test('runs the steps in order, posts the picked qty, locks before posting', () async {
      await repo.post(job);
      expect(calls, ['PreGetNewIssueReturn', 'GetNewIssueReturn', 'VerifyMtlQueueExists', 'PrePerformMaterialMovement', 'MasterInventoryBinTests', 'LockUnLockMtlQueForEmpID', 'PerformMaterialMovement']);
      final pre = verify(() => e.post(any(that: endsWith('PrePerformMaterialMovement')), captureAny())).captured.single as Map;
      expect(pre['ds']['IssueReturn'][0]['TranQty'], 4); // short pick: 4 of 6
    });

    test('a pre-check action stops before anything posts', () async {
      when(() => e.post(any(that: endsWith('PreGetNewIssueReturn')), any())).thenAnswer((_) async => {'parameters': {'pcAction': 'X', 'pcMessage': 'Not enough stock'}});
      await expectLater(repo.post(job), throwsA(isA<EpicorError>().having((x) => x.message, 'message', 'Not enough stock')));
      verifyNever(() => e.post(any(that: endsWith('PerformMaterialMovement')), any()));
    });

    test('a failed post unlocks the queue row', () async {
      when(() => e.post(any(that: endsWith('/PerformMaterialMovement')), any())).thenThrow(const EpicorError('Posting failed'));
      await expectLater(repo.post(job), throwsA(isA<EpicorError>()));
      final locks = verify(() => e.post(any(that: endsWith('LockUnLockMtlQueForEmpID')), captureAny())).captured.map((c) => (c as Map)['ipTranStatus']);
      expect(locks, ['USER-LOCK', 'USER-UNLOCK']);
    });
  });
}
