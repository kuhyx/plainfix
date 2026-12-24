import 'package:idb_shim/idb_browser.dart';

import 'idb_store.dart';
import 'local_store.dart';

Future<LocalStore> openStore() async => IdbStore(idbFactoryBrowser);
