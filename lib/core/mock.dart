import 'package:flutter/foundation.dart';

import '../features/picking/picking_repo.dart';
import 'epicor/friendly_error.dart';
import 'queue.dart';

/// In-memory sample data for every screen that has no backend yet
/// (tasks, team, alerts, calls, devices). Swap each list for a real repo
/// call when the backend exists; screens only read through [MockRepo].
// ponytail: one mutable repo + ChangeNotifier; per-feature repos when real APIs land.

enum Role { worker, supervisor, manager, gate }

enum TaskType {
  pick('Pick'),
  groupPick('Group pick'),
  putAway('Put away'),
  receive('Receive'),
  count('Count'),
  move('Move'),
  pack('Pack'),
  unpick('Unpick');

  const TaskType(this.label);
  final String label;
}

class TaskLine {
  TaskLine(this.no, this.part, this.desc, this.bin, this.asked, {this.lot = '', this.uom = 'EA'});
  final int no;
  final String part, desc, bin, lot, uom;
  final int asked;
  int done = 0;
  bool skipped = false;
  String? problem;
  // Epicor material-queue keys (null for sample data)
  String? rowId;
  int seq = 0;
}

class Task {
  Task(this.id, this.type, this.zone, this.due, {this.urgent = false, this.customer = '', this.mine = true, required this.lines});
  final String id, zone, due, customer;
  final TaskType type;
  final bool urgent, mine;
  final List<TaskLine> lines;
  bool posted = false, queued = false;
  // Epicor keys for real picks
  int custNum = 0, orderNum = 0;
  String empId = '';

  int get units => lines.fold(0, (s, l) => s + l.asked);
  String get title => '${type.label} · $id';
}

class Person {
  const Person(this.name, this.initials, this.role, this.zone, this.status, {this.supervisor = false});
  final String name, initials, role, zone, status; // status in words: Free, Busy, On break, Offline
  final bool supervisor;
}

class Alert {
  const Alert(this.kind, this.title, this.body, this.time, {this.urgent = false});
  final String kind, title, body, time; // kind: task, broadcast, call, approval, sync
  final bool urgent;
}

class Device {
  const Device(this.id, this.model, this.user, this.zone, this.battery, this.wifi, this.lastSeen, {this.flag});
  final String id, model, user, zone, lastSeen;
  final int battery, wifi; // %, bars 0-4
  final String? flag; // Outside site, Low battery, Idle
}

class Vehicle {
  const Vehicle(this.number, this.kind, this.party, this.time, this.status);
  final String number, kind, party, time, status; // kind: Coming in / Collecting
}

class Approval {
  const Approval(this.task, this.who, this.what, this.part, this.qty, this.time);
  final String task, who, what, part, time;
  final int qty;
}

class MockRepo extends ChangeNotifier {
  Role role = Role.worker;
  bool online = true;

  void setRole(Role r) {
    role = r;
    notifyListeners();
  }

  void setOnline(bool v) {
    online = v;
    if (v) {
      for (final t in tasks.where((t) => t.queued)) {
        t.queued = false;
        t.posted = true;
      }
    }
    notifyListeners();
  }

  final tasks = <Task>[
    Task('DO-1042', TaskType.pick, 'C3', '11:30', urgent: true, customer: 'Acme Motors', lines: [
      TaskLine(1, 'JW-PT-88201', 'Hex bolt M8×30, zinc', 'C3-B-30-A', 12, lot: 'L-2601'),
      TaskLine(2, 'JW-PT-88207', 'Washer M8, steel', 'C3-B-31-A', 6, lot: 'L-2603'),
      TaskLine(3, 'JW-PT-88213', 'Hex bolt M10×40, zinc', 'C3-B-32-B', 12, lot: 'L-2611'),
      TaskLine(4, 'JW-PT-88220', 'Nut M10, nylon', 'C3-C-04-A', 10, lot: 'L-2614'),
      TaskLine(5, 'JW-PT-88231', 'Bracket 40 mm', 'C3-C-06-B', 20, lot: 'L-2620'),
    ]),
    Task('PA-2231', TaskType.putAway, 'C2', 'Next', lines: [
      TaskLine(1, 'P-00412', 'Pallet · JW-PT-88213 ×48', 'C2-A-11-C', 1, uom: 'PLT'),
      TaskLine(2, 'P-00413', 'Pallet · JW-PT-88220 ×60', 'C2-A-12-C', 1, uom: 'PLT'),
    ]),
    Task('CC-118', TaskType.count, 'C3', '13:00', lines: [
      TaskLine(1, 'JW-PT-88201', 'Hex bolt M8×30, zinc', 'C3-B-30-A', 0),
      TaskLine(2, 'JW-PT-88207', 'Washer M8, steel', 'C3-B-31-A', 0),
    ]),
    Task('ASN-5521', TaskType.receive, 'DK2', '12:30', customer: 'Nova Pumps', lines: [
      TaskLine(1, 'JW-PT-90011', 'Pump seal kit', 'DK2', 40),
      TaskLine(2, 'JW-PT-90014', 'Impeller 120 mm', 'DK2', 12),
      TaskLine(3, 'JW-PT-90020', 'Gasket set', 'DK2', 60),
    ]),
    Task('GP-77', TaskType.groupPick, 'C1', '14:00', lines: [
      TaskLine(1, 'JW-PT-88201', 'For DO-1050 · tote T-01', 'C1-A-02-A', 4),
      TaskLine(2, 'JW-PT-88201', 'For DO-1051 · tote T-02', 'C1-A-02-A', 6),
      TaskLine(3, 'JW-PT-88244', 'For DO-1050 · tote T-01', 'C1-B-07-B', 2),
    ]),
    Task('ASN-5530', TaskType.receive, 'DK1', '15:00', customer: 'Acme Motors', lines: [TaskLine(1, 'JW-PT-90031', 'Filter cartridge', 'DK1', 100)]),
    Task('DO-1039', TaskType.pick, 'C1', '10:00', mine: false, customer: 'Acme Motors', lines: [TaskLine(1, 'JW-PT-88252', 'Spring clip', 'C1-A-01-A', 8)])..posted = true,
  ];

  List<Task> get open => tasks.where((t) => !t.posted && !t.queued && t.mine).toList();
  List<Task> get done => tasks.where((t) => t.posted || t.queued).toList();
  List<Task> ofType(TaskType t) => tasks.where((x) => x.type == t && !x.posted).toList();
  Task? get nextUp => open.firstOrNull;
  int get pending => tasks.where((t) => t.queued).length;
  int get linesToday => done.fold(0, (s, t) => s + t.lines.length);

  Task byId(String id) => tasks.firstWhere((t) => t.id == id);

  // ---- real data (set in main when Epicor is available)
  PickingRepo? picking;
  OfflineQueue? queue;
  String? error; // last refresh failure, shown on Home/Tasks

  /// Replaces sample picks with the user's real Epicor picks.
  Future<void> refresh() async {
    if (picking == null) return;
    try {
      final real = await picking!.tasks();
      tasks.removeWhere((t) => t.type == TaskType.pick);
      tasks.insertAll(0, real);
      error = null;
    } catch (e) {
      error = friendly(e);
    }
    notifyListeners();
  }

  /// Posts a finished task. Real picks go through the offline queue (saved
  /// first, then sent); returns Epicor's message if a line was refused.
  /// Sample tasks just flip state.
  Future<String?> post(Task t) async {
    final real = t.lines.any((l) => l.rowId != null);
    if (!real || queue == null) {
      online ? t.posted = true : t.queued = true;
      notifyListeners();
      return null;
    }
    for (final l in t.lines.where((l) => !l.skipped && l.done > 0)) {
      await queue!.add('pick', '${t.id} · line ${l.no} · ${l.part}', PickingRepo.job(t, l));
    }
    final left = await queue!.jobsFor(t.id);
    final failed = left.where((j) => j.status == 'failed').toList();
    t.queued = left.isNotEmpty;
    t.posted = left.isEmpty;
    notifyListeners();
    return failed.isEmpty ? null : failed.first.error;
  }

  static const team = [
    Person('Priya S.', 'PS', 'Supervisor', 'C1–C3', 'Free', supervisor: true),
    Person('Ravi K.', 'RK', 'Picker', 'C3', 'Busy'),
    Person('Imran A.', 'IA', 'Receiver', 'DK2', 'Busy'),
    Person('Meena J.', 'MJ', 'Put-away', 'C2', 'Free'),
    Person('Arjun P.', 'AP', 'Auditor', 'C3', 'On break'),
    Person('Sunil D.', 'SD', 'Gate', 'Gate 1', 'Offline'),
  ];

  static const alerts = [
    Alert('task', 'Urgent pick DO-1042', 'Acme Motors · due 11:30 · Zone C3', '2 min', urgent: true),
    Alert('broadcast', 'Shift notice', 'Dock 2 closed after 14:00 for cleaning.', '20 min'),
    Alert('call', 'Missed call', 'Priya S. tried to call you.', '35 min'),
    Alert('approval', 'Short pick approved', 'DO-1037 line 3 · 2 short', '1 h'),
    Alert('sync', 'Synced', '3 items posted to Epicor.', '1 h'),
  ];

  static const devices = [
    Device('JWL-4F2A', 'Zebra TC52', 'Ravi K.', 'C3', 78, 4, 'now'),
    Device('JWL-91C0', 'Zebra TC52', 'Imran A.', 'DK2', 14, 3, 'now', flag: 'Low battery'),
    Device('JWL-77B3', 'Samsung A15', '—', 'Yard', 55, 1, '12 min', flag: 'Outside site'),
    Device('JWL-0D19', 'Zebra MC33', 'Arjun P.', 'C3', 62, 2, '41 min', flag: 'Idle'),
    Device('JWL-3E88', 'Samsung Tab A9', 'Priya S.', 'Office', 90, 4, 'now'),
  ];

  static const vehicles = [
    Vehicle('[Vehicle no. 1]', 'Coming in', 'Nova Pumps · ASN-5521', '12:10', 'At gate'),
    Vehicle('[Vehicle no. 2]', 'Collecting', 'Acme Motors · DO-1042', '12:40', 'Expected'),
    Vehicle('[Vehicle no. 3]', 'Coming in', 'Acme Motors · ASN-5530', '14:30', 'Expected'),
    Vehicle('[Vehicle no. 4]', 'Collecting', 'Nova Pumps · DO-1036', '09:15', 'Left'),
  ];

  static const approvals = [
    Approval('DO-1042', 'Ravi K.', 'Short pick', 'JW-PT-88231', 2, '2 min'),
    Approval('ASN-5521', 'Imran A.', 'Damaged on arrival', 'JW-PT-90014', 3, '9 min'),
  ];
}
