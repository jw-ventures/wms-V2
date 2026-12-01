import 'package:flutter/material.dart';

import 'app.dart';
import 'core/epicor/epicor_client.dart';
import 'core/session_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = SessionStore();
  await store.load();
  final epicor = EpicorClient(store);
  await epicor.init();
  runApp(WmsApp(store: store, epicor: epicor));
}
