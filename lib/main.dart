import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

import 'data/local/links_store.dart';
import 'data/local/listing_cache.dart';
import 'data/local/secure_passwords.dart';
import 'ui/app.dart';
import 'ui/state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  final linksBox = await Hive.openBox('yacm_links');
  final cacheBox = await Hive.openBox('yacm_cache');
  FlutterForegroundTask.initCommunicationPort();
  runApp(
    ProviderScope(
      overrides: <Override>[
        linksStoreProvider.overrideWithValue(LinksStore(linksBox)),
        listingCacheProvider.overrideWithValue(ListingCache(cacheBox)),
        securePasswordsProvider.overrideWithValue(SecurePasswords()),
      ],
      child: const YacmApp(),
    ),
  );
}
