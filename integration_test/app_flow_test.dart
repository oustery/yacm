import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yacm/core/public_session.dart';
import 'package:yacm/data/local/links_store.dart';
import 'package:yacm/data/local/listing_cache.dart';
import 'package:yacm/data/local/secure_passwords.dart';
import 'package:yacm/ui/app.dart';
import 'package:yacm/ui/state/providers.dart';

/// Redirects every request to the local mock server.
class RewriteAdapter implements HttpClientAdapter {
  RewriteAdapter(this._rewrite);

  final Uri Function(Uri uri) _rewrite;
  final HttpClientAdapter _inner = HttpClientAdapter();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final rewritten = _rewrite(options.uri);
    final updated = options..path = rewritten.toString();
    return _inner.fetch(updated, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer mock;
  Directory? tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('yacm_it');
    mock = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    mock.listen((request) async {
      final body = jsonEncode(<String, dynamic>{
        'type': 'dir',
        'name': 'mock-share',
        '_embedded': <String, dynamic>{
          'items': <dynamic>[
            <String, dynamic>{
              'name': 'photo.jpg',
              'size': 1024,
              'mime_type': 'image/jpeg',
              'type': 'file',
              'path': '/photo.jpg',
              'public_key': 'PK',
              'file': 'http://127.0.0.1:${mock.port}/bytes',
            },
          ],
          'total': 1,
          'offset': 0,
        },
      });
      request.response.headers.contentType = ContentType.json;
      request.response.statusCode = 200;
      request.response.write(body);
      await request.response.close();
    });
  });

  tearDownAll(() async {
    await mock.close(force: true);
    try {
      await tempDir?.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('add public link -> open folder -> listing visible',
      (tester) async {
    await Hive.initFlutter('it');
    final linksBox = await Hive.openBox('it_links');
    final cacheBox = await Hive.openBox('it_cache');
    await linksBox.clear();
    await cacheBox.clear();

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          linksStoreProvider.overrideWithValue(LinksStore(linksBox)),
          listingCacheProvider.overrideWithValue(ListingCache(cacheBox)),
          securePasswordsProvider
              .overrideWithValue(SecurePasswords(useInMemory: true)),
          sessionProvider.overrideWith(
            (ref) => PublicSession(
              dio: Dio()
                ..httpClientAdapter = RewriteAdapter(
                  (uri) =>
                      Uri.parse('http://127.0.0.1:${mock.port}${uri.path}'),
                ),
            ),
          ),
        ],
        child: const YacmApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'https://disk.yandex.ru/d/mock123',
    );
    await tester.tap(find.text('Добавить'));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('disk.yandex.ru'));
    await tester.pumpAndSettle(const Duration(seconds: 3));

    expect(find.text('photo.jpg'), findsOneWidget);
  });
}
