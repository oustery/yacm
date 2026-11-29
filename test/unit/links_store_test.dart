import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yacm/core/link_classifier.dart';
import 'package:yacm/data/local/links_store.dart';
import '../ci_probe.dart';

void main() {
  probeSuite('unit/links_store_test.dart');
  tearDownAll(() => probeDone('unit/links_store_test.dart'));
  late Directory tempDir;
  late LinksStore store;
  late Box<dynamic> box;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('yacm_links_test');
    Hive.init(tempDir.path);
    box = await Hive.openBox(
      'links_${DateTime.now().microsecondsSinceEpoch}',
    );
    store = LinksStore(box);
  });

  tearDown(() async {
    await box.deleteFromDisk();
    await tempDir.delete(recursive: true);
  });

  SavedLink link(String url, {String title = 'Тест'}) => SavedLink(
        url: url,
        title: title,
        provider: CloudProviderType.yandex,
        createdAt: DateTime(2024, 1, 2),
      );

  test('add, find, rename, remove', () async {
    await store.add(link('https://disk.yandex.ru/d/abc'));
    expect(store.all().length, 1);
    final found = store.find('https://disk.yandex.ru/d/abc');
    expect(found, isNotNull);
    expect(found!.title, 'Тест');
    expect(found.provider, CloudProviderType.yandex);

    await store.rename('https://disk.yandex.ru/d/abc', 'Новое имя');
    expect(store.find('https://disk.yandex.ru/d/abc')!.title, 'Новое имя');

    await store.remove('https://disk.yandex.ru/d/abc');
    expect(store.all(), isEmpty);
    expect(store.find('https://disk.yandex.ru/d/abc'), isNull);
  });

  test('sorted by createdAt desc', () async {
    await store.add(link('https://a', title: 'старее'));
    await store.add(
      SavedLink(
        url: 'https://b',
        title: 'новее',
        provider: CloudProviderType.mailru,
        createdAt: DateTime(2024, 2, 2),
      ),
    );
    final all = store.all();
    expect(all.first.url, 'https://b');
    expect(all.last.url, 'https://a');
  });
}
