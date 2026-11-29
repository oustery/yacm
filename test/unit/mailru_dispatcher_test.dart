import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yacm/data/providers/mailru_public_provider.dart';
import '../ci_probe.dart';

class _MockDio extends Mock implements Dio {}

Response<dynamic> _json(Map<String, dynamic> json, [int status = 200]) =>
    Response<dynamic>(
      requestOptions: RequestOptions(path: 'x'),
      statusCode: status,
      data: json,
    );

void main() {
  probeSuite('unit/mailru_dispatcher_test.dart');
  tearDownAll(() => probeDone('unit/mailru_dispatcher_test.dart'));
  setUpAll(() {
    registerFallbackValue(RequestOptions(path: '/'));
    registerFallbackValue(<String, dynamic>{});
  });

  late _MockDio dio;
  late MailruPublicProvider provider;

  setUp(() {
    dio = _MockDio();
    provider = MailruPublicProvider(dio);
  });

  test('extractWeblink handles urls', () {
    expect(
      MailruPublicProvider.extractWeblink(
        'https://cloud.mail.ru/public/AbCd/EfGh.jpg',
      ),
      'AbCd/EfGh.jpg',
    );
    expect(
      MailruPublicProvider.extractWeblink(
        'cloud.mail.ru/public/AbCd/Sub/deep.bin',
      ),
      'AbCd/Sub/deep.bin',
    );
    expect(MailruPublicProvider.extractWeblink('https://vk.com/x'), isNull);
  });

  test('listFolder parses weblink folder api', () async {
    when(
      () => dio.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer(
      (_) async => _json(<String, dynamic>{
        'status': 200,
        'body': <String, dynamic>{
          'name': 'folder',
          'weblink': 'AbCd/EfGh',
          'count': <String, dynamic>{'files': 1, 'folders': 1},
          'list': <dynamic>[
            <String, dynamic>{
              'name': 'a.jpg',
              'size': 42,
              'type': 'file',
              'hash': 'md5x',
              'weblink': 'AbCd/EfGh/a.jpg',
            },
            <String, dynamic>{
              'name': 'sub',
              'type': 'folder',
              'weblink': 'AbCd/EfGh/sub',
            },
          ],
        },
      }),
    );
    final result = await provider.listFolder(
      'https://cloud.mail.ru/public/AbCd/EfGh',
      offset: 0,
    );
    final listing = result.when(success: (v) => v, failure: (_) => null);
    expect(listing, isNotNull);
    expect(listing!.total, 2);
    expect(listing.items.first.name, 'a.jpg');
    expect(listing.items.first.size, 42);
    expect(listing.items.first.isFolder, isFalse);
    expect(listing.items.last.isFolder, isTrue);
    final captured = verify(() => dio.get(any(),
            queryParameters: captureAny(named: 'queryParameters')))
        .captured
        .single as Map<String, dynamic>;
    expect(captured['weblink'], 'AbCd/EfGh');
    expect(captured['limit'], 100);
  });

  test('nested folders are appended to weblink', () async {
    when(
      () => dio.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer(
      (_) async => _json(<String, dynamic>{
        'status': 200,
        'body': <String, dynamic>{
          'list': <dynamic>[],
          'count': <String, dynamic>{}
        },
      }),
    );
    await provider.listFolder(
      'https://cloud.mail.ru/public/AbCd/EfGh',
      path: '/sub',
    );
    final captured = verify(() => dio.get(any(),
            queryParameters: captureAny(named: 'queryParameters')))
        .captured
        .single as Map<String, dynamic>;
    expect(captured['weblink'], 'AbCd/EfGh/sub');
    expect(captured['pin'], isNull);
  });

  test('password goes as pin parameter', () async {
    when(
      () => dio.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer(
      (_) async => _json(<String, dynamic>{
        'status': 200,
        'body': <String, dynamic>{
          'list': <dynamic>[],
          'count': <String, dynamic>{}
        },
      }),
    );
    await provider.listFolder(
      'https://cloud.mail.ru/public/AbCd/EfGh',
      password: 'секрет',
    );
    final captured = verify(() => dio.get(any(),
            queryParameters: captureAny(named: 'queryParameters')))
        .captured
        .single as Map<String, dynamic>;
    expect(captured['pin'], 'секрет');
  });

  test('getStreamUrl: dispatcher shard + X-Requested-With + Location',
      () async {
    when(
      () => dio.get(any(), queryParameters: any(named: 'queryParameters')),
    ).thenAnswer(
      (_) async => _json(<String, dynamic>{
        'status': 200,
        'body': <String, dynamic>{
          'name': 'a.jpg',
          'size': 42,
          'weblink': 'AbCd/EfGh/a.jpg',
          'type': 'file',
        },
      }),
    );
    when(
      () => dio.get(
        'https://cloud.mail.ru/api/v2/dispatcher',
        queryParameters: any(named: 'queryParameters'),
      ),
    ).thenAnswer(
      (_) async => _json(<String, dynamic>{
        'status': 200,
        'body': <String, dynamic>{
          'weblink_get': <dynamic>[
            <String, dynamic>{
              'url': 'https://shard.cloud.mail.ru/public/1/g/no'
            },
          ],
        },
      }),
    );
    when(
      () => dio.get(any(), options: any(named: 'options')),
    ).thenAnswer(
      (_) async => Response<dynamic>(
        requestOptions: RequestOptions(
            path: 'https://shard.cloud.mail.ru/public/1/g/no/AbCd/EfGh/a.jpg'),
        statusCode: 301,
        headers: Headers.fromMap(<String, List<String>>{
          'location': <String>[
            'https://cloclo.datacloudmail.ru/public/get/SIG/no/a.jpg'
          ],
        }),
      ),
    );
    final result = await provider.getStreamUrl(
      await provider
          .resolveItem('https://cloud.mail.ru/public/AbCd/EfGh/a.jpg')
          .then((r) =>
              r.when(success: (v) => v, failure: (_) => throw StateError('x'))),
    );
    expect(
      result.when(success: (v) => v, failure: (_) => null),
      'https://cloclo.datacloudmail.ru/public/get/SIG/no/a.jpg',
    );
    final captured =
        verify(() => dio.get(any(), options: captureAny(named: 'options')))
            .captured
            .single as Map<String, dynamic>;
    final headers = captured['headers'] as Map<String, dynamic>;
    expect(headers['X-Requested-With'], 'XMLHttpRequest');
    expect(captured['followRedirects'], isFalse);
  });

  test('404 marks gone, 403 asks for password', () async {
    when(() => dio.get(any(), queryParameters: any(named: 'queryParameters')))
        .thenAnswer((_) async => _json(<String, dynamic>{
              'status': 404,
              'body': <String, dynamic>{},
            }));
    final gone = await provider.listFolder('https://cloud.mail.ru/public/X/Y');
    expect(
      gone.when(success: (_) => false, failure: (f) => f.gone),
      isTrue,
    );
    when(() => dio.get(any(), queryParameters: any(named: 'queryParameters')))
        .thenAnswer((_) async => _json(<String, dynamic>{
              'status': 403,
              'body': <String, dynamic>{},
            }));
    final locked =
        await provider.listFolder('https://cloud.mail.ru/public/X/Y');
    expect(
      locked.when(success: (_) => false, failure: (f) => f.needsPassword),
      isTrue,
    );
  });
}
