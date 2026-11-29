// TEMPORARY CI diagnostic: prints real runtime values so failing expectations
// can be corrected from facts. Removed before merge.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yacm/core/mega_crypto.dart';
import 'package:yacm/data/providers/mega_public_provider.dart';

class _MockDio extends Mock implements Dio {}

String hexOf(List<int> bytes) =>
    bytes.map((int v) => v.toRadixString(16).padLeft(2, '0')).join();

void main() {
  setUpAll(() {
    registerFallbackValue(RequestOptions(path: '/'));
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue(Uri.parse('https://x'));
  });

  test('diag: crypto values', () {
    final key = Uint8List.fromList(List<int>.generate(16, (int i) => i + 1));
    final attrs = encryptAttributes(key, <String, dynamic>{'n': 'фото.jpg'});
    print('DIAG attrs.b64 = $attrs');
    final blob = megaBase64Decode(attrs);
    print('DIAG attrs.blob = ${hexOf(blob)}');
    final plain = aesCbcDecrypt(key, List<int>.filled(16, 0), blob);
    print('DIAG attrs.plain = ${hexOf(plain)}');
    print('DIAG attrs.map = ${decryptAttributes(key, attrs)}');

    const nistKey = <int>[
      0x2b, 0x7e, 0x15, 0x16, 0x28, 0xae, 0xd2, 0xa6, //
      0xab, 0xf7, 0x15, 0x88, 0x09, 0xcf, 0x4f, 0x3c,
    ];
    final nistIv = List<int>.generate(16, (int i) => i);
    final nistBlock = Uint8List.fromList(<int>[
      0x6b, 0xc1, 0xbe, 0xe2, 0x2e, 0x40, 0x9f, 0x96, //
      0xe9, 0x3d, 0x7e, 0x11, 0x73, 0x93, 0x17, 0x2a,
    ]);
    final cbc = aesCbcEncrypt(nistKey, nistIv, nistBlock);
    print('DIAG nist.cbc.first16 = ${hexOf(cbc.sublist(0, 16))}');
    final ecb = aesEcbEncrypt(nistKey, nistBlock);
    print('DIAG nist.ecb = ${hexOf(ecb)}');

    final pbkdf = pbkdf2Sha512(utf8.encode('password'), utf8.encode('salt'),
        1, 64);
    print('DIAG pbkdf2(pw,salt,1,64) = ${hexOf(pbkdf)}');

    print('DIAG b64 a_-b = ${hexOf(megaBase64Decode('a_-b'))}');
    print('DIAG b64 a/+b = ${hexOf(megaBase64Decode('a/+b'))}');
    print('DIAG b64 YQ = ${hexOf(megaBase64Decode('YQ'))}');
    final canonical = <int>[0xfb, 0xff, 0xbe, 0x02];
    print('DIAG b64 encode canonical = ${megaBase64Encode(canonical)}');
  });

  test('diag: provider values', () async {
    final dio = _MockDio();
    final provider = MegaPublicProvider(dio);
    final folderKey =
        Uint8List.fromList(List<int>.generate(16, (int i) => i + 1));
    final fileKey32 =
        Uint8List.fromList(List<int>.generate(32, (int i) => i * 7));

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

    var capturedUri = Uri.parse('https://x');
    var capturedBody = <String, dynamic>{};
    void stubApi(dynamic result) {
      when(
        () => dio.postUri(any(),
            data: any(named: 'data'), options: any(named: 'options')),
      ).thenAnswer((Invocation invocation) async {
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

    final canonicalKey = megaBase64Encode(<int>[0xfb, 0xff, 0xbe, 0x02]);
    print('DIAG link.canonicalKey = $canonicalKey');
    final folderLink = 'https://mega.nz/folder/r00t#$canonicalKey';
    for (final String url in <String>[
      folderLink,
      'https://mega.nz/file/Hh#$canonicalKey',
      'https://mega.nz/#F!Hh!$canonicalKey',
      'https://mega.nz/#P!abc',
      'https://example.com/x',
    ]) {
      final info = MegaPublicProvider.parseLink(url);
      print('DIAG parseLink($url) = ${info?.isFolder}/'
          '${info?.handle}/${info?.requiresPassword}');
    }

    final folderKeyLink =
        'https://mega.nz/folder/r00t#${megaBase64Encode(folderKey)}';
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
        ],
      },
    ]);
    final root = await provider.listFolder(folderKeyLink);
    print('DIAG listFolder.ok = ${root.isSuccess} '
        'names=${root.successOrNull?.items.map((e) => e.name).toList()} '
        'total=${root.successOrNull?.total} '
        'extra=${root.successOrNull?.items.first.extra} '
        'error=${root.failureOrNull?.message}');
    print('DIAG uri.n = ${capturedUri.queryParameters['n']} '
        'body.a = ${capturedBody['a']}');

    final nested =
        await provider.listFolder(folderKeyLink, path: '/Missing');
    print('DIAG listFolder(missing).gone = ${nested.failureOrNull?.gone} '
        'msg=${nested.failureOrNull?.message}');

    stubApi(<String, dynamic>{
      's': 999,
      'at': encryptAttributes(
        unmergeFileKey(fileKey32),
        <String, dynamic>{'n': 'file.bin'},
      ),
    });
    final reserved = await provider.resolveItem(
      'https://mega.nz/file/Hh#${megaBase64Encode(fileKey32)}',
    );
    print('DIAG resolveItem.ok = ${reserved.isSuccess} '
        'name=${reserved.successOrNull?.name} '
        'size=${reserved.successOrNull?.size} '
        'extra=${reserved.successOrNull?.extra} '
        'error=${reserved.failureOrNull?.message}');
    print('DIAG resolve body.p = ${capturedBody['p']} '
        'body.a = ${capturedBody['a']}');
  });
}
