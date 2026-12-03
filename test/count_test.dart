import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwl_wms/core/epicor/epicor_client.dart';
import 'package:jwl_wms/core/epicor/friendly_error.dart';
import 'package:jwl_wms/core/queue.dart';
import 'package:jwl_wms/core/session_store.dart';
import 'package:jwl_wms/features/count/bloc/count_bloc.dart';
import 'package:jwl_wms/features/count/data/count_repo.dart';
import 'package:mocktail/mocktail.dart';

class _Epicor extends Mock implements EpicorClient {}

Map<String, dynamic> _line(String key, String bin, String part, {String lot = 'L1', String batch = 'B1', num sys = 10, num cnt = 0, String pallet = ''}) => {
      'UD14_Company': 'JWL', 'UD15_Key1': key, 'UD15_Key2': key.substring(1), 'UD15_Key3': 'WO1', 'UD15_ShortChar01': part, 'UD15_ShortChar04': 'C3',
      'UD15_ShortChar05': bin, 'UD15_ShortChar06': lot, 'UD15_ShortChar09': batch, 'UD15_ShortChar08': pallet, 'UD15_Number01': sys, 'UD15_Number02': cnt, 'UD15_CheckBox01': false,
    };

void main() {
  late _Epicor e;
  late CountRepo repo;
  late List<String> gets;
  late List<(String, Map)> posts;
  final store = SessionStore()
    ..enrolment = const Enrolment(server: 'https://x.test/e', company: 'JWL', plant: 'Padegh', plantName: 'Padeghar')
    ..shift = Shift(user: 'JWL166', name: 'Ravi K.', started: DateTime(2026, 12, 1, 6), pinHash: 'h', pinSalt: 's');

  setUp(() {
    e = _Epicor();
    repo = CountRepo(e, store);
    gets = [];
    posts = [];
    when(() => e.get(any())).thenAnswer((i) async {
      final url = i.positionalArguments[0] as String;
      gets.add(url);
      if (url.contains('VSApp_CycleCountTasks_New') || url.contains('VSApp_AuditorTask')) return {'value': [{'UD14_Company': 'JWL', 'UD14_Key1': 'WO1', 'UD14_ShortChar01': 'C3'}]};
      if (url.contains('VSApp_CycleCountDetailsV2') || url.contains('VSApp_AuditorAllRecords')) {
        return {'value': [_line('K1', 'A-1', 'P1', cnt: 10), _line('K2', 'A-1', 'P2', cnt: 8), _line('K3', 'B-2', 'P3', pallet: 'PAL9')]};
      }
      if (url.contains('VS_AppWarhseCycle')) return {'value': [{'WhseBin_BinNum': 'A-1'}]};
      if (url.contains('VS_APP_GetNewCycleCountPrep')) return {'value': [{'PartLot_Company': 'JWL', 'Customer_CustID': 'ACME', 'Part_IUM': 'EA', 'Part_PartDescription': 'Bolt', 'PartLot_Batch': 'B7', 'PartLot_MfgDt': '2026-01-05T00:00:00', 'PartLot_ExpirationDate': null}]};
      return {'value': []};
    });
    when(() => e.post(any(), any())).thenAnswer((i) async {
      posts.add((i.positionalArguments[0] as String, i.positionalArguments[1] as Map));
      return {'parameters': {'errorsOccurred': false}};
    });
  });

  Map row(int i) => (posts[i].$2['ds'] as Map).values.first.first as Map;

  group('repo', () {
    test('lists use the v1 BAQs with company, user and plant', () async {
      final t = await repo.tasks();
      expect((t.single.id, t.single.whs), ('WO1', 'C3'));
      await repo.rows('WO1', audit: true);
      expect(gets, [
        '/api/v1/BaqSvc/VSApp_CycleCountTasks_New(JWL)?pr_UserID=JWL166&pr_Plant=Padegh',
        '/api/v1/BaqSvc/VSApp_AuditorAllRecords(JWL)?pr_WorkOrderNo=WO1&pr_Plant=Padegh&pr_UserID=JWL166',
      ]);
    });

    test('count posts one UD15 update with the counted qty', () async {
      final l = (await repo.rows('WO1')).first;
      await repo.post(repo.countJob(l, 7));
      expect(posts.single.$1, '/api/v1/Ice.BO.UD15Svc/UpdateExt');
      expect(row(0), containsPair('Number02', '7'));
      expect(row(0), allOf(containsPair('Key1', 'K1'), containsPair('Key3', 'WO1'), containsPair('CheckBox01', true), containsPair('Character05', 'JWL166'), containsPair('RowMod', 'U')));
    });

    test('a new part checks the bin, fetches part data, then inserts', () async {
      const r = CountRow(key1: 'N1', key2: '4', wo: 'WO1', company: 'JWL', whs: 'C3', bin: 'A-1', part: 'P9', lot: 'L9', batch: 'B9', isNew: true);
      await repo.post(repo.countJob(r, 3));
      expect(gets.map((g) => g.split('(').first.split('/').last), ['VS_AppWarhseCycle', 'VS_APP_GetNewCycleCountPrep']);
      expect(gets.last, contains('PartNumQ=P9&LOTNumQ=L9&BatchNumQ=B9'));
      expect(row(0), allOf(containsPair('RowMod', 'A'), containsPair('Number02', 3), containsPair('ShortChar02', 'ACME'), containsPair('ShortChar11', '05-01-2026'), containsPair('ShortChar12', 'Not Found')));
    });

    test('a new part in a bin outside the warehouse is refused before posting', () async {
      const r = CountRow(key1: 'N1', key2: '4', wo: 'WO1', company: 'JWL', whs: 'C3', bin: 'Z-9', part: 'P9', isNew: true);
      await expectLater(repo.post(repo.countJob(r, 1)), throwsA(isA<EpicorError>().having((x) => x.message, 'message', contains('Z-9'))));
      expect(posts, isEmpty);
    });

    test('audit and finish post the v1 flags', () async {
      final l = (await repo.rows('WO1', audit: true)).first;
      await repo.post(repo.auditJob(l, 9));
      await repo.post(CountRepo.finishJob(const CountTask('WO1', 'JWL', 'C3'), audit: true));
      expect(row(0), allOf(containsPair('Number03', '9'), containsPair('CheckBox02', true), containsPair('Character06', 'JWL166')));
      expect(posts[1].$1, '/api/v1/Ice.BO.UD14Svc/UpdateExt');
      expect(row(1), allOf(containsPair('Key1', 'WO1'), containsPair('CheckBox02', true), containsPair('CheckBox03', true)));
    });

    test('UpdateExt row errors in the body become a plain refusal', () async {
      when(() => e.post(any(), any())).thenAnswer((_) async => {
            'returnObj': {'BOUpdError': [{'ErrorText': 'Record is locked'}]},
            'parameters': {'errorsOccurred': true},
          });
      await expectLater(repo.post(CountRepo.finishJob(const CountTask('WO1', 'JWL', 'C3'), audit: false)), throwsA(isA<EpicorError>().having((x) => x.message, 'message', 'Record is locked')));
    });
  });

  group('bloc', () {
    late OfflineQueue q;
    setUp(() => q = OfflineQueue(QueueDb(NativeDatabase.memory()), {'count': repo.post}));
    tearDown(() => q.db.close());

    Future<CountState> send(CountBloc b, CountEvent ev) async {
      b.add(ev);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return b.state;
    }

    test('one task opens itself; scans count +1, unknown parts become new lines; save queues them', () async {
      final b = CountBloc(repo: repo, queue: q);
      var s = await send(b, const CountTasksRequested());
      expect((s.task?.id, s.bins.join(',')), ('WO1', 'A-1,B-2'));
      await send(b, const CountScanned('A-1', 'P1~L1~B1'));
      s = await send(b, const CountScanned('A-1', 'P1~L1~B1'));
      expect(s.counts['K1'], 2);
      s = await send(b, const CountScanned('A-1', 'P9~L9~B9'));
      final added = s.rows.last;
      expect((added.isNew, added.part, added.key2, s.counts[added.key1]), (true, 'P9', '4', 1));
      expect((await send(b, const CountScanned('A-1', 'JUNK'))).error, contains("isn't on this count"));

      s = await send(b, const BinSaved('A-1'));
      expect(posts.map((p) => row(posts.indexOf(p))['RowMod']), ['U', 'A']);
      expect(await q.count(), 0);
      expect((s.binDone('A-1'), s.counts.length, s.error), (false, 0, null)); // K2 not counted yet
      expect(s.row('K1')!.done, isTrue);
      await b.close();
    });

    test('an Epicor refusal shows in words and stays on the queue', () async {
      when(() => e.post(any(), any())).thenThrow(const EpicorError('Bin is frozen'));
      final b = CountBloc(repo: repo, queue: q);
      await send(b, const CountTasksRequested());
      await send(b, const CountSet('K3', 4));
      final s = await send(b, const BinSaved('B-2'));
      expect(s.error, 'Bin is frozen');
      expect((await q.jobsFor('WO1')).single.status, 'failed');
      await b.close();
    });

    test('auditor: verifying a line hides it; finish sends the audit flag', () async {
      final b = AuditBloc(repo: repo, queue: q);
      var s = await send(b, const CountTasksRequested());
      expect(s.diffs.map((r) => r.key1), ['K2', 'K3']); // K1 matches
      s = await send(b, const AuditSaved('K2', 8));
      expect(s.diffs.map((r) => r.key1), ['K3']);
      s = await send(b, const CountFinished());
      expect((s.task, s.tasks.length), (null, 0));
      expect(row(1), containsPair('CheckBox03', true));
      await b.close();
    });

    test('sample mode needs no Epicor', () async {
      final b = CountBloc();
      expect(b.state.task?.id, 'CC-118');
      final s = await send(b, CountSet(b.state.rows.first.key1, 3));
      expect(s.counts.values.single, 3);
      await b.close();
    });
  });
}
