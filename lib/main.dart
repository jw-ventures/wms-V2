import 'package:flutter/material.dart';

import 'app.dart';
import 'core/epicor/epicor_client.dart';
import 'core/queue.dart';
import 'core/session_store.dart';
import 'features/move/data/move_repo.dart';
import 'features/picking/data/picking_repo.dart';
import 'features/putaway/data/putaway_repo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = SessionStore();
  await store.load();
  final epicor = EpicorClient(store);
  await epicor.init();
  final picking = PickingRepo(epicor, store);
  final putaway = PutAwayRepo(epicor, store), move = MoveRepo(epicor, store);
  final queue = OfflineQueue(QueueDb(), {'pick': picking.post, 'putaway': putaway.post, 'move': move.post});
  runApp(WmsApp(store: store, epicor: epicor, picking: picking, queue: queue, putaway: putaway, move: move));
}
