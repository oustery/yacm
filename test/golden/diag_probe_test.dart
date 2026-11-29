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

String hexOf(List<int> bytes) {
  final parts = <String>[];
  for (final value in bytes) {
    parts.add(value.toRadixString(16).padLeft(2, '0'));
  }
  return parts.join();
}

void d(String label, Object? value) {
  print('DIAG $label = $value');
}

void main() {
  setUpAll(() {
    registerFallbackValue(RequestOptions(path: '/'));
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue(Uri.parse('https://x'));
  });

  test('diag crypto', () {
    final key = Uint8List.fromList(List<int>.generate(16, (int i) => i + 1));
    final attrs = encryptAttributes(key, <String, dynamic>{'n': 'фото.jpg'});
    d('attrs.b64', attrs);
    final blob = megaBase64Decode(attrs);
    d('attrs.blob', hexOf(blob));
    final zeroIv = List<int>.filled(16, 0);
    d('attrs.plain', hexOf(aesCbcDecrypt(key, zeroIv, blob)));
    d('attrs.map', decryptAttributes(key, attrs));
    final nistKey = Uint8List.fromList(<int>[
      0x2b, 0x7e, 0x15, 0x16, 0x28, 0xae, 0xd2, 0xa6,
      0xab, 0xf7, 0x15, 0x88, 0x09, 0xcf, 0x4f, 0x3c,
    ]);
    final nistIv = List<int>.generate(16, (int i) => i);
    final nistBlock = Uint8List.fromList(<int>[
      0x6b, 0xc1, 0xbe, 0xe2, 0x2e, 0x40, 0x9f, 0x96,
      0xe9, 0x3d, 0x7e, 0x11, 0x73, 0x93, 0x17, 0x2a,
    ]);
    final cbc = aesCbcEncrypt(nistKey, nistIv, nistBlock);
    d('nist.cbc16', hexOf(cbc.sublist(0, 16)));
    d('nist.ecb', hexOf(aesEcbEncrypt(nistKey, nistBlock)));
    final pw = utf8.encode('password');
    final salt = utf8.encode('salt');
    d('pbkdf2', hexOf(pbkdf2Sha512(pw, salt, 1, 64)));
    d('b64.dash', hexOf(megaBase64Decode('a_-b')));
    d('b64.plus', hexOf(megaBase64Decode('a/+b')));
    d('b64.yq', hexOf(megaBase64Decode('YQ')));
    d('b64.encode', megaBase64Encode(<int>[0xfb, 0xff, 0xbe, 0x02]));
  });

  test('diag provider', () async {
    final dio = _MockDio();
    final provider = MegaPublicProvider(dio);
    final folderKey = Uint8List.fromList(
      List<int>.generate(16, (int i) => i + 1),
    );
    final fileKey32 = Uint8List.fromList(
      List<int>.generate(32, (int i) => i * 7),
    );
    final folderKeyB64 = megaBase64Encode(folderKey);
    final folderKeyLink = 'https://mega.nz/folder/r00t#$folderKeyB64';

    Map<String, dynamic> node(
      String handle,
      String parent,
      int type,
      Uint8List key, {
      Map<String, dynamic>? attrs,
      int? size,
    }) {
      final owner = parent.isEmpty ? handle : 'r00t';
      final encKey = aesEcbEncrypt(folderKey, key);
      final entry = <String, dynamic>{
        'h': handle,
        'p': parent.isEmpty ? 'zzz' : parent,
        't': type,
        'k': '$owner:${megaBase64Encode(encKey)}',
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
        () => dio.postUri(
          any(),
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((Invocation invocation) async {
        capturedUri = invocation.positionalArguments.first as Uri;
        final data = invocation.namedArguments[#data] as List<dynamic>;
        capturedBody = data.first as Map<String, dynamic>;
        return Response<dynamic>(
          requestOptions: RequestOptions(path: 'x'),
          statusCode: 200,
          data: <dynamic>[result],
        );
      });
    }

    final fileKey = megaBase64Encode(<int>[0xfb, 0xff, 0xbe, 0x02]);
    final folderUrl = 'https://mega.nz/folder/Hh#$fileKey';
    final fileUrl = 'https://mega.nz/file/Hh#$fileKey';
    final legacyUrl = 'https://mega.nz/#F!Hh!$fileKey';
    d('parse.folder', MegaPublicProvider.parseLink(folderUrl));
    d('parse.file', MegaPublicProvider.parseLink(fileUrl));
    d('parse.legacy', MegaPublicProvider.parseLink(legacyUrl));
    d('parse.pw', MegaPublicProvider.parseLink('https://mega.nz/#P!abc'));
    d('parse.foreign', MegaPublicProvider.parseLink('https://example.com/x'));

    final rootNode = node('r00t', '', 1, folderKey);
    final fileNode = node(
      'f1',
      'r00t',
      0,
      fileKey32,
      attrs: <String, dynamic>{'n': 'видео.mp4'},
      size: 123456,
    );
    final listing = <String, dynamic>{
      'c': 0,
      'f': <dynamic>[rootNode, fileNode],
    };
    stubApi(<dynamic>[listing]);
    final root = await provider.listFolder(folderKeyLink);
    final rootListing = root.successOrNull;
    d('list.ok', root.isSuccess);
    d('list.error', root.failureOrNull?.message);
    d('list.total', rootListing?.total);
    d('list.uriN', capturedUri.queryParameters['n']);
    d('list.bodyA', capturedBody['a']);
    if (rootListing != null && rootListing.items.isNotEmpty) {
      d('list.names', rootListing.items.map((e) => e.name).toList());
      d('list.extra', rootListing.items.first.extra);
    }
    final missing = await provider.listFolder(folderKeyLink, path: '/Missing');
    d('missing.gone', missing.failureOrNull?.gone);
    d('missing.msg', missing.failureOrNull?.message);
    final meta = <String, dynamic>{
      's': 999,
      'at': encryptAttributes(
        unmergeFileKey(fileKey32),
        <String, dynamic>{'n': 'file.bin'},
      ),
    };
    stubApi(meta);
    final fileKeyB64 = megaBase64Encode(fileKey32);
    final fileLink = 'https://mega.nz/file/Hh#$fileKeyB64';
    final resolved = await provider.resolveItem(fileLink);
    d('resolve.ok', resolved.isSuccess);
    d('resolve.error', resolved.failureOrNull?.message);
    d('resolve.name', resolved.successOrNull?.name);
    d('resolve.size', resolved.successOrNull?.size);
    d('resolve.extra', resolved.successOrNull?.extra);
    d('resolve.bodyP', capturedBody['p']);
    d('resolve.bodyA', capturedBody['a']);
  });
}
