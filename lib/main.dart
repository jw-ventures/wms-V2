import 'package:flutter/material.dart';

import 'app.dart';
import 'core/epicor/epicor_client.dart';
import 'core/queue.dart';
import 'core/session_store.dart';
import 'features/count/data/count_repo.dart';
import 'features/picked_orders/data/picked_orders_repo.dart';
import 'features/picking/data/picking_repo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = SessionStore();
  await store.load();
  final epicor = EpicorClient(store);
  await epicor.init();
  final picking = PickingRepo(epicor, store);
  final queue = OfflineQueue(QueueDb(), {
    'pick': picking.post, // M01 picks and M02 group picks
    'unpick': PickedOrdersRepo(epicor, store).unpick,
    'count': CountRepo(epicor, store).post,
  });
  runApp(WmsApp(store: store, epicor: epicor, picking: picking, queue: queue));
}
