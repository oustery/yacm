import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yacm/data/providers/yandex_public_provider.dart';
import '../ci_probe.dart';

class _MockDio extends Mock implements Dio {}

Response<dynamic> _json(Map<String, dynamic> json, [int status = 200]) =>
    Response<dynamic>(
      requestOptions: RequestOptions(path: 'x'),
      statusCode: status,
      data: json,
    );

void main() {
  probeSuite('unit/yandex_parser_test.dart');
  tearDownAll(() => probeDone('unit/yandex_parser_test.dart'));
  setUpAll(() {
    registerFallbackValue(RequestOptions(path: '/'));
    registerFallbackValue(<String, dynamic>{});
  });

  late _MockDio dio;
  late YandexPublicProvider provider;

  setUp(() {
    dio = _MockDio();
    provider = YandexPublicProvider(dio);
  });

  test('listFolder parses _embedded.items and pagination', () async {
    when(
      () => dio.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer(
      (_) async => _json(<String, dynamic>{
        'type': 'dir',
        'name': 'root',
        '_embedded': <String, dynamic>{
          'items': <dynamic>[
            <String, dynamic>{
              'name': 'a.jpg',
              'size': 1234,
              'mime_type': 'image/jpeg',
              'file': 'https://downloader/file',
              'preview': 'https://downloader/preview',
              'type': 'file',
              'path': '/a.jpg',
              'md5': 'deadbeef',
              'public_key': 'PK',
            },
            <String, dynamic>{'name': 'dir', 'type': 'dir', 'path': '/dir'},
          ],
          'total': 2,
          'offset': 100,
          'limit': 100,
          'path': '/',
        },
      }),
    );
    final result = await provider.listFolder(
      'https://disk.yandex.ru/d/abc',
      offset: 100,
      limit: 100,
    );
    final listing = result.when(success: (v) => v, failure: (_) => null);
    expect(listing, isNotNull);
    expect(listing!.items.length, 2);
    final file = listing.items.first;
    expect(file.name, 'a.jpg');
    expect(file.size, 1234);
    expect(file.isFolder, isFalse);
    expect(file.isImage, isTrue);
    expect(file.streamUrl, 'https://downloader/file');
    expect(file.thumbUrl, 'https://downloader/preview');
    expect(file.hash, 'deadbeef');
    expect(listing.items.last.isFolder, isTrue);
    expect(listing.total, 2);

    final captured = verify(() => dio.get(any(),
            queryParameters: captureAny(named: 'queryParameters')))
        .captured
        .single as Map<String, dynamic>;
    expect(captured['public_key'], 'https://disk.yandex.ru/d/abc');
    expect(captured['offset'], 100);
    expect(captured['limit'], 100);
    expect(captured.containsKey('path'), isFalse);
  });

  test('subfolder requests pass path parameter', () async {
    when(
      () => dio.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer(
      (_) async => _json(<String, dynamic>{
        'type': 'dir',
        '_embedded': <String, dynamic>{'items': <dynamic>[], 'total': 0},
      }),
    );
    await provider.listFolder(
      'https://disk.yandex.ru/d/abc',
      path: '/sub',
    );
    final captured = verify(() => dio.get(any(),
            queryParameters: captureAny(named: 'queryParameters')))
        .captured
        .single as Map<String, dynamic>;
    expect(captured['path'], '/sub');
  });

  test('getStreamUrl prefers item.file, falls back to download endpoint',
      () async {
    when(
      () => dio.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer(
      (_) async => _json(<String, dynamic>{
        'type': 'dir',
        '_embedded': <String, dynamic>{
          'items': <dynamic>[
            <String, dynamic>{
              'name': 'a.jpg',
              'type': 'file',
              'path': '/a.jpg',
              'file': 'https://downloader/file',
              'public_key': 'PK',
            },
            <String, dynamic>{
              'name': 'b.jpg',
              'type': 'file',
              'path': '/b.jpg',
              'public_key': 'PK',
            },
          ],
          'total': 2,
        },
      }),
    );
    final item = await provider.listFolder('https://disk.yandex.ru/d/abc');
    final direct = await provider.getStreamUrl(
      item.when(
        success: (v) => v.items.first,
        failure: (_) => throw StateError('unexpected'),
      ),
    );
    expect(direct.when(success: (v) => v, failure: (_) => null),
        'https://downloader/file');

    when(
      () => dio.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer(
      (_) async => _json(<String, dynamic>{
        'href': 'https://downloader/disk/xyz',
        'method': 'GET',
        'templated': false,
      }),
    );
    final result = await provider.getStreamUrl(
      item.when(
        success: (v) => v.items.last,
        failure: (_) => throw StateError('unexpected'),
      ),
    );
    expect(result.when(success: (v) => v, failure: (_) => null),
        'https://downloader/disk/xyz');
  });

  test('404/410 produce gone failures', () async {
    when(
      () => dio.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer((_) async => _json(<String, dynamic>{}, 404));
    final result = await provider.listFolder('https://disk.yandex.ru/d/dead');
    result.when(
      success: (_) => fail('expected failure'),
      failure: (failure) {
        expect(failure.gone, isTrue);
        expect(failure.statusCode, 404);
      },
    );
  });

  test('403 without password asks for password', () async {
    when(
      () => dio.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer((_) async => _json(<String, dynamic>{}, 403));
    final result = await provider.listFolder('https://disk.yandex.ru/d/pin');
    result.when(
      success: (_) => fail('expected failure'),
      failure: (failure) => expect(failure.needsPassword, isTrue),
    );
  });

  test('password-protected shares are rejected with a clear error', () async {
    final result = await provider.listFolder(
      'https://disk.yandex.ru/d/pin',
      password: '1234',
    );
    expect(result.when(success: (_) => false, failure: (f) => true), isTrue);
    expect(
      result.when(success: (_) => '', failure: (f) => f.message),
      contains('браузерная сессия'),
    );
  });
}
