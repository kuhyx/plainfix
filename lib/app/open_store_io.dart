import 'package:path_provider/path_provider.dart';

import 'file_store.dart';
import 'local_store.dart';

Future<LocalStore> openStore() async =>
    FileStore(await getApplicationSupportDirectory());
