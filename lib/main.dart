import 'package:flutter/material.dart';

import 'app.dart';
import 'core/epicor/attachment_repo.dart';
import 'core/epicor/epicor_client.dart';
import 'core/queue.dart';
import 'core/session_store.dart';
import 'features/count/data/count_repo.dart';
import 'features/gate/data/gate_repo.dart';
import 'features/move/data/move_repo.dart';
import 'features/pack/data/pack_repo.dart';
import 'features/picked_orders/data/picked_orders_repo.dart';
import 'features/picking/data/picking_repo.dart';
import 'features/putaway/data/putaway_repo.dart';
import 'features/receiving/data/receiving_repo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = SessionStore();
  await store.load();
  final epicor = EpicorClient(store);
  await epicor.init();
  final picking = PickingRepo(epicor, store);
  final receiving = ReceivingRepo(epicor, store, AttachmentRepo(epicor));
  final putaway = PutAwayRepo(epicor, store), move = MoveRepo(epicor, store);
  final pack = PackRepo(epicor, store), gate = GateRepo(epicor, store);
  // One handler per kind of queued Epicor post (see lib/core/queue.dart).
  final queue = OfflineQueue(QueueDb(), {
    'pick': picking.post, // M01 picks and M02 group picks
    'unpick': PickedOrdersRepo(epicor, store).unpick,
    'count': CountRepo(epicor, store).post,
    'grn': receiving.post,
    'putaway': putaway.post,
    'move': move.post,
    'pack': pack.post,
    'gate': gate.post,
  }, user: () => store.shift?.user);
  runApp(WmsApp(
      store: store, epicor: epicor, picking: picking, queue: queue, receiving: receiving, putaway: putaway, move: move, pack: pack, gate: gate));
}
