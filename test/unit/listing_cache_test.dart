import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yacm/core/link_classifier.dart';
import 'package:yacm/data/local/listing_cache.dart';
import 'package:yacm/domain/models/cloud_item.dart';
import 'package:yacm/data/providers/cloud_provider.dart';
import '../ci_probe.dart';

void main() {
  probeSuite('unit/listing_cache_test.dart');
  tearDownAll(() => probeDone('unit/listing_cache_test.dart'));
  late Directory tempDir;
  late Box<dynamic> box;
  late ListingCache cache;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('yacm_cache_test');
    Hive.init(tempDir.path);
    box = await Hive.openBox('cache_${DateTime.now().microsecondsSinceEpoch}');
    cache = ListingCache(box);
  });

  tearDown(() async {
    await box.deleteFromDisk();
    await tempDir.delete(recursive: true);
  });

  FolderListing listing(String name) => FolderListing(
        items: <CloudItem>[
          CloudItem(
            id: '1',
            name: name,
            provider: CloudProviderType.yandex,
          ),
        ],
        total: 1,
        offset: 0,
        linkPath: '/',
      );

  test('put/get round-trips the listing', () async {
    final key = ListingCache.listingKey('yandex', 'https://x', '/');
    await cache.put(key, listing('a.jpg'));
    final cached = cache.get(key);
    expect(cached, isNotNull);
    expect(cached!.items.first.name, 'a.jpg');
    expect(cached.total, 1);
  });

  test('invalidate removes the entry', () async {
    final key = ListingCache.listingKey('yandex', 'https://x', '/');
    await cache.put(key, listing('a.jpg'));
    await cache.invalidate(key);
    expect(cache.get(key), isNull);
  });

  test('expired entries are not returned', () async {
    final key = ListingCache.listingKey('yandex', 'https://x', '/');
    final expiring = ListingCache(box, ttl: Duration.zero);
    await expiring.put(key, listing('a.jpg'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(expiring.get(key), isNull);
  });

  test('gone registry expires with the same ttl', () async {
    final key = ListingCache.listingKey('mailru', 'https://x', '/');
    expect(cache.isGone(key), isFalse);
    await cache.markGone(key);
    expect(cache.isGone(key), isTrue);
    final expiring = ListingCache(box, ttl: Duration.zero);
    await expiring.markGone(key);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(expiring.isGone(key), isFalse);
  });
}
