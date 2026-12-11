import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';

import 'epicor/friendly_error.dart';

part 'queue.g.dart';

/// One Epicor transaction waiting to post. Rows only leave the table when
/// Epicor confirms, so a crash, a dead battery or a Wi-Fi drop loses nothing.
class Jobs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => text()(); // e.g. 'pick'
  TextColumn get label => text()(); // shown on P02 Waiting to sync
  TextColumn get payload => text()(); // JSON for the handler
  TextColumn get status => text().withDefault(const Constant('pending'))(); // pending | failed
  TextColumn get error => text().nullable()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get created => dateTime().withDefault(currentDateAndTime)();
}

@DriftDatabase(tables: [Jobs])
class QueueDb extends _$QueueDb {
  QueueDb([QueryExecutor? e]) : super(e ?? driftDatabase(name: 'wms_queue'));
  @override
  int get schemaVersion => 1;
}

typedef JobHandler = Future<void> Function(Map<String, dynamic> payload);

/// Offline queue. [add] saves first, then tries to send; [flush] sends oldest
/// first and stops at the first network failure (order matters for stock).
/// A business error from Epicor marks that job `failed` with the plain message
/// so a person can fix it on P02, and the rest keep going.
class OfflineQueue extends ChangeNotifier {
  OfflineQueue(this.db, this.handlers, {this.user});
  final QueueDb db;
  final Map<String, JobHandler> handlers;

  /// The Epicor user signed in now. Each job remembers who made it and only
  /// posts under that user's login, so the Epicor audit trail stays right
  /// after a shift change (issue #8). Null in tests: no check.
  final String? Function()? user;
  static const _owner = '_user';

  static String? ownerOf(Job j) => (jsonDecode(j.payload) as Map)[_owner] as String?;
  bool _flushing = false;

  Stream<List<Job>> watch() => (db.select(db.jobs)..orderBy([(j) => OrderingTerm(expression: j.id)])).watch();
  Future<int> count() => db.jobs.count().getSingle();

  /// Jobs not yet in Epicor (pending or failed), for End shift.
  Stream<int> watchCount() => db.jobs.count().watchSingle();
  Future<List<Job>> jobsFor(String taskId) => (db.select(db.jobs)..where((j) => j.label.like('$taskId ·%'))).get();

  Future<void> add(String kind, String label, Map<String, dynamic> payload) async {
    final who = user?.call();
    await db.into(db.jobs).insert(JobsCompanion.insert(kind: kind, label: label, payload: jsonEncode({...payload, _owner: ?who})));
    notifyListeners();
    await flush();
  }

  /// Returns how many jobs are still waiting (pending or failed).
  Future<int> flush() async {
    if (_flushing) return count();
    _flushing = true;
    try {
      final jobs = await (db.select(db.jobs)..where((j) => j.status.equals('pending'))..orderBy([(j) => OrderingTerm(expression: j.id)])).get();
      final me = user?.call();
      for (final j in jobs) {
        final payload = jsonDecode(j.payload) as Map<String, dynamic>;
        final owner = payload.remove(_owner) as String?;
        if (user != null && owner != null && owner != me) continue; // waits for its own user
        try {
          await handlers[j.kind]!(payload);
          await (db.delete(db.jobs)..where((x) => x.id.equals(j.id))).go();
        } on EpicorError catch (e) {
          if (e.offline || e.signedOut) {
            await _bump(j, e.message, 'pending');
            break; // offline or signed out: keep order, try again once back (issue #3)
          }
          await _bump(j, e.message, 'failed');
        } catch (e) {
          await _bump(j, friendly(e), 'failed');
        }
      }
    } finally {
      _flushing = false;
      notifyListeners();
    }
    return count();
  }

  Future<void> retry(int id) async {
    await (db.update(db.jobs)..where((j) => j.id.equals(id))).write(const JobsCompanion(status: Value('pending')));
    await flush();
  }

  Future<void> _bump(Job j, String msg, String status) =>
      (db.update(db.jobs)..where((x) => x.id.equals(j.id))).write(JobsCompanion(status: Value(status), error: Value(msg), attempts: Value(j.attempts + 1)));
}
