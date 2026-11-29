import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yacm/core/link_classifier.dart';
import 'package:yacm/data/local/links_store.dart';
import 'package:yacm/data/local/listing_cache.dart';
import 'package:yacm/data/local/secure_passwords.dart';
import 'package:yacm/ui/screens/links_screen.dart';
import 'package:yacm/ui/state/providers.dart';
import '../ci_probe.dart';

late Box<dynamic> linksBox;
late Box<dynamic> cacheBox;

/// In-memory Hive boxes: disk-backed boxes never complete their writes inside
/// the fake-async zone of [testWidgets] and hang the suite.
Future<Box<dynamic>> _memoryBox(String prefix) {
  final name = '$prefix${DateTime.now().microsecondsSinceEpoch}';
  return Hive.openBox<dynamic>(name, bytes: Uint8List(0));
}

Future<Widget> harness({
  void Function(BuildContext, SavedLink)? onOpenLink,
}) async {
  return ProviderScope(
    overrides: <Override>[
      linksStoreProvider.overrideWithValue(LinksStore(linksBox)),
      listingCacheProvider.overrideWithValue(ListingCache(cacheBox)),
      securePasswordsProvider
          .overrideWithValue(SecurePasswords(useInMemory: true)),
    ],
    child: MaterialApp(
      home: LinksScreen(onOpenLink: onOpenLink),
    ),
  );
}

void main() {
  probeSuite('widget/links_screen_test.dart');
  tearDownAll(() => probeDone('widget/links_screen_test.dart'));
  setUp(() async {
    linksBox = await _memoryBox('wl_');
    cacheBox = await _memoryBox('wc_');
  });

  tearDown(() async {
    await linksBox.close();
    await cacheBox.close();
  });

  testWidgets('empty state then add link via dialog', (tester) async {
    await tester.pumpWidget(await harness());
    await tester.pumpAndSettle();
    expect(find.text('Пока нет сохранённых ссылок'), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'https://disk.yandex.ru/d/abc123',
    );
    await tester.enterText(find.byType(TextField).at(1), 'Мой архив');
    await tester.tap(find.text('Добавить'));
    await tester.pumpAndSettle();

    expect(find.text('Мой архив'), findsOneWidget);
    expect(find.text('https://disk.yandex.ru/d/abc123'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('invalid url shows validation error', (tester) async {
    await tester.pumpWidget(await harness());
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'https://vk.com/feed');
    await tester.tap(find.text('Добавить'));
    await tester.pump();
    expect(find.textContaining('Не похоже'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('remove link via menu', (tester) async {
    final store = LinksStore(linksBox);
    await store.add(
      SavedLink(
        url: 'https://cloud.mail.ru/public/Ab/Cd',
        title: 'Папка',
        provider: CloudProviderType.mailru,
        createdAt: DateTime.now(),
      ),
    );
    await tester.pumpWidget(await harness());
    await tester.pumpAndSettle();
    expect(find.text('Папка'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить').last);
    await tester.pumpAndSettle();

    expect(find.text('Папка'), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('open link triggers callback', (tester) async {
    final store = LinksStore(linksBox);
    await store.add(
      SavedLink(
        url: 'https://mega.nz/folder/Ab#Cd',
        title: 'MEGA',
        provider: CloudProviderType.mega,
        createdAt: DateTime.now(),
      ),
    );
    SavedLink? opened;
    await tester.pumpWidget(
      await harness(onOpenLink: (BuildContext context, SavedLink link) {
        opened = link;
      }),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('MEGA'));
    await tester.pumpAndSettle();
    expect(opened, isNotNull);
    expect(opened!.url, 'https://mega.nz/folder/Ab#Cd');
  }, timeout: const Timeout(Duration(seconds: 30)));
}
