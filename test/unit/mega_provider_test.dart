import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yacm/core/mega_crypto.dart';
import 'package:yacm/domain/models/cloud_item.dart';
import 'package:yacm/data/providers/mega_public_provider.dart';
import '../ci_probe.dart';

class _MockDio extends Mock implements Dio {}

void main() {
  probeSuite('unit/mega_provider_test.dart');
  tearDownAll(() => probeDone('unit/mega_provider_test.dart'));
  setUpAll(() {
    registerFallbackValue(RequestOptions(path: '/'));
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue(Uri.parse('https://x'));
  });

  late _MockDio dio;
  late MegaPublicProvider provider;
  late Uint8List folderKey;
  late Uri capturedUri;
  late Map<String, dynamic> capturedBody;

  void stubApi(dynamic result) {
    when(
      () => dio.postUri(any(),
          data: any(named: 'data'), options: any(named: 'options')),
    ).thenAnswer((invocation) async {
      capturedUri = invocation.positionalArguments.first as Uri;
      capturedBody = (invocation.namedArguments[#data] as List).first
          as Map<String, dynamic>;
      return Response<dynamic>(
        requestOptions: RequestOptions(path: 'x'),
        statusCode: 200,
        data: <dynamic>[result],
      );
    });
  }

  Map<String, dynamic> node({
    required String handle,
    required String parent,
    required int type,
    required Uint8List key,
    Map<String, dynamic>? attrs,
    int? size,
  }) {
    final owner = parent.isEmpty ? handle : 'r00t';
    final entry = <String, dynamic>{
      'h': handle,
      'p': parent.isEmpty ? 'zzz' : parent,
      't': type,
      'k': '$owner:${megaBase64Encode(aesEcbEncrypt(folderKey, key))}',
    };
    if (size != null) {
      entry['s'] = size;
    }
    if (attrs != null) {
      entry['a'] = encryptAttributes(megaAesKey(key), attrs);
    }
    return entry;
  }

  setUp(() {
    dio = _MockDio();
    provider = MegaPublicProvider(dio);
    folderKey = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
    capturedUri = Uri.parse('https://x');
    capturedBody = <String, dynamic>{};
  });

  test('parseLink supports new, legacy and password forms', () {
    final key = megaBase64Encode(<int>[0xfb, 0xff, 0xbe, 0x02]);
    final folderUrl = 'https://mega.nz/folder/Hh#$key';
    final folder = MegaPublicProvider.parseLink(folderUrl)!;
    expect(folder.isFolder, isTrue);
    expect(folder.handle, 'Hh');
    expect(folder.key32, megaBase64Decode(key));

    final file = MegaPublicProvider.parseLink('https://mega.nz/file/Hh#$key')!;
    expect(file.isFolder, isFalse);

    final legacy = MegaPublicProvider.parseLink('https://mega.nz/#F!Hh!$key')!;
    expect(legacy.isFolder, isTrue);
    expect(legacy.handle, 'Hh');

    expect(
      MegaPublicProvider.parseLink('https://mega.nz/#P!abc')!.requiresPassword,
      isTrue,
    );
    expect(MegaPublicProvider.parseLink('https://example.com/x'), isNull);
  });

  test('listFolder decrypts keys, attributes and navigates subfolders',
      () async {
    final fileKey32 = Uint8List.fromList(List<int>.generate(32, (i) => i * 7));
    final subKey = Uint8List.fromList(List<int>.generate(16, (i) => 5 * i));
    final innerKey32 = Uint8List.fromList(List<int>.generate(32, (i) => i));
    stubApi(<dynamic>[
      <String, dynamic>{
        'c': 0,
        'f': <dynamic>[
          node(handle: 'r00t', parent: '', type: 1, key: folderKey),
          node(
            handle: 'f1',
            parent: 'r00t',
            type: 0,
            key: fileKey32,
            size: 123456,
            attrs: <String, dynamic>{'n': 'видео.mp4'},
          ),
          node(
            handle: 'sub',
            parent: 'r00t',
            type: 1,
            key: subKey,
            attrs: <String, dynamic>{'n': 'Sub'},
          ),
          node(
            handle: 'inner',
            parent: 'sub',
            type: 0,
            key: innerKey32,
            size: 7,
            attrs: <String, dynamic>{'n': 'inner.bin'},
          ),
        ],
      },
    ]);
    final link = 'https://mega.nz/folder/r00t#${megaBase64Encode(folderKey)}';
    final root = await provider.listFolder(link);
    // ignore: avoid_print
    print('DIAG list.ok=${root.isSuccess} msg=${root.failureOrNull?.message}');
    final listing = root.successOrNull!;
    expect(listing.items.map((CloudItem e) => e.name),
        <String>['видео.mp4', 'Sub']);
    expect(listing.items.first.size, 123456);
    expect(listing.items.first.extra['key32'], megaBase64Encode(fileKey32));
    expect(listing.items.first.extra['folderHandle'], 'r00t');
    expect(capturedUri.queryParameters['n'], 'r00t');
    expect(capturedBody['a'], 'f');

    final nested = await provider.listFolder(link, path: '/Sub');
    expect(
      nested.successOrNull!.items.map((CloudItem e) => e.name),
      <String>['inner.bin'],
    );

    final unknown = await provider.listFolder(link, path: '/Missing');
    expect(unknown.failureOrNull!.gone, isTrue);
  });

  test('pagination slices items', () async {
    final nodes = <dynamic>[
      node(handle: 'r00t', parent: '', type: 1, key: folderKey),
    ];
    for (var i = 0; i < 3; i++) {
      nodes.add(node(
        handle: 'f$i',
        parent: 'r00t',
        type: 0,
        key: Uint8List.fromList(List<int>.generate(32, (j) => j + i)),
        size: i,
        attrs: <String, dynamic>{'n': 'file$i.bin'},
      ));
    }
    stubApi(<dynamic>[
      <String, dynamic>{'c': 0, 'f': nodes}
    ]);
    final result = await provider.listFolder(
      'https://mega.nz/folder/r00t#${megaBase64Encode(folderKey)}',
      offset: 1,
      limit: 1,
    );
    expect(result.successOrNull!.items.map((CloudItem e) => e.name),
        <String>['file1.bin']);
    expect(result.successOrNull!.total, 3);
  });

  test('resolveItem decrypts file meta from a:g', () async {
    final fileKey32 = Uint8List.fromList(List<int>.generate(32, (i) => i * 3));
    stubApi(<String, dynamic>{
      's': 999,
      'at': encryptAttributes(
        unmergeFileKey(fileKey32),
        <String, dynamic>{'n': 'file.bin'},
      ),
    });
    final result = await provider.resolveItem(
      'https://mega.nz/file/Hh#${megaBase64Encode(fileKey32)}',
    );
    final resMsg = result.failureOrNull?.message;
    // ignore: avoid_print
    print('DIAG res.ok=${result.isSuccess} msg=$resMsg');
    final item = result.successOrNull!;
    expect(item.name, 'file.bin');
    expect(item.size, 999);
    expect(capturedBody['a'], 'g');
    expect(capturedBody['p'], 'Hh');
  });

  test('getStreamUrl returns the temporary g URL', () async {
    final fileKey32 = Uint8List.fromList(List<int>.generate(32, (i) => i * 3));
    stubApi(<String, dynamic>{
      's': 999,
      'at': encryptAttributes(
        unmergeFileKey(fileKey32),
        <String, dynamic>{'n': 'file.bin'},
      ),
    });
    final resolved = await provider.resolveItem(
      'https://mega.nz/file/Hh#${megaBase64Encode(fileKey32)}',
    );
    stubApi(<String, dynamic>{'g': 'https://tempurl/1', 's': 5});
    final stream = await provider.getStreamUrl(resolved.successOrNull!);
    expect(stream.successOrNull, 'https://tempurl/1');
    expect(capturedBody['a'], 'g');
    expect(capturedBody['g'], 1);
    expect(capturedUri.queryParameters.containsKey('n'), isFalse);
  });

  test('password-protected folder link decrypts locally', () async {
    final handle = <int>[1, 2, 3, 4, 5, 6];
    final blob = await encryptMegaPasswordLink(
      isFolder: true,
      handle: handle,
      password: 'пароль',
      key: folderKey,
    );
    stubApi(<dynamic>[
      <String, dynamic>{
        'c': 0,
        'f': <dynamic>[
          node(handle: 'r00t', parent: '', type: 1, key: folderKey),
        ],
      },
    ]);
    final link = 'https://mega.nz/#P!$blob';
    final result = await provider.listFolder(link, password: 'пароль');
    expect(result.isSuccess, isTrue);
    expect(capturedUri.queryParameters['n'], megaBase64Encode(handle));

    final wrong = await provider.listFolder(link, password: 'неверно');
    expect(wrong.failureOrNull!.needsPassword, isTrue);
    expect(wrong.failureOrNull!.message, contains('пароль'));
  });

  test('missing password asks for it; API errors map to failures', () async {
    final result = await provider.listFolder('https://mega.nz/#P!abc');
    expect(result.failureOrNull!.needsPassword, isTrue);
    stubApi(-9);
    final gone = await provider.listFolder(
      'https://mega.nz/folder/r00t#${megaBase64Encode(folderKey)}',
    );
    expect(gone.failureOrNull!.gone, isTrue);
  });
}
