import 'package:flutter/material.dart';

import 'app.dart';
import 'core/epicor/epicor_client.dart';
import 'core/queue.dart';
import 'core/session_store.dart';
import 'features/gate/data/gate_repo.dart';
import 'features/pack/data/pack_repo.dart';
import 'features/picking/data/picking_repo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = SessionStore();
  await store.load();
  final epicor = EpicorClient(store);
  await epicor.init();
  final picking = PickingRepo(epicor, store);
  final pack = PackRepo(epicor, store), gate = GateRepo(epicor, store);
  final queue = OfflineQueue(QueueDb(), {'pick': picking.post, 'pack': pack.post, 'gate': gate.post});
  runApp(WmsApp(store: store, epicor: epicor, picking: picking, queue: queue, pack: pack, gate: gate));
}
