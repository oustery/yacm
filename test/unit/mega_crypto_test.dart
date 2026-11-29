import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yacm/core/mega_crypto.dart';
import '../ci_probe.dart';

Uint8List hex(String value) => Uint8List.fromList(
      List<int>.generate(
        value.length ~/ 2,
        (i) => int.parse(value.substring(i * 2, i * 2 + 2), radix: 16),
      ),
    );

void main() {
  probeSuite('unit/mega_crypto_test.dart');
  tearDownAll(() => probeDone('unit/mega_crypto_test.dart'));
  const aesKey = <int>[
    0x2b,
    0x7e,
    0x15,
    0x16,
    0x28,
    0xae,
    0xd2,
    0xa6,
    0xab,
    0xf7,
    0x15,
    0x88,
    0x09,
    0xcf,
    0x4f,
    0x3c,
  ];
  final block = hex('6bc1bee22e409f96e93d7e117393172a');

  test('AES-128-ECB matches NIST SP800-38A F.1.1', () {
    final encrypted = aesEcbEncrypt(aesKey, block);
    expect(
      megaBase64Encode(encrypted),
      megaBase64Encode(hex('3ad77bb40d7a3660a89ecaf32466ef97')),
    );
    expect(aesEcbDecrypt(aesKey, encrypted), block);
  });

  test('AES-128-CBC matches NIST SP800-38A F.2.1 (zero-padded impl)', () {
    final iv = hex('000102030405060708090a0b0c0d0e0f');
    final encrypted = aesCbcEncrypt(aesKey, iv, block);
    expect(
      megaBase64Encode(encrypted.sublist(0, 16)),
      megaBase64Encode(hex('7649abac8119b246cee98e9b12e9197d')),
    );
    expect(aesCbcDecrypt(aesKey, iv, encrypted), block);
  });

  test('AES-128-CTR: counter = byteOffset/16, nonce prefix', () {
    final nonce = <int>[1, 2, 3, 4, 5, 6, 7, 8];
    final keystreamBlock =
        aesCtrCrypt(aesKey, nonce, 0, List<int>.filled(16, 0));
    final expected = aesEcbEncrypt(
      aesKey,
      <int>[...nonce, 0, 0, 0, 0, 0, 0, 0, 0],
    );
    expect(keystreamBlock, expected);
    // Continuous keystream: offset 16 uses counter 1.
    final at16 = aesCtrCrypt(aesKey, nonce, 16, List<int>.filled(16, 0));
    final expected16 = aesEcbEncrypt(
      aesKey,
      <int>[...nonce, 0, 0, 0, 0, 0, 0, 0, 1],
    );
    expect(at16, expected16);
    final data = List<int>.generate(50, (i) => i);
    final encrypted = aesCtrCrypt(aesKey, nonce, 32, data);
    expect(aesCtrCrypt(aesKey, nonce, 32, encrypted), data);
  });

  test('base64url MEGA alphabet', () {
    final bytes = Uint8List.fromList(<int>[0xfb, 0xff, 0xbe, 0x02]);
    final encoded = megaBase64Encode(bytes);
    expect(encoded, isNot(contains('+')));
    expect(encoded, isNot(contains('/')));
    expect(encoded, isNot(contains('=')));
    expect(megaBase64Decode(encoded), bytes);
    // decode tolerates missing padding and standard base64 chars
    expect(megaBase64Decode('a_-b'), megaBase64Decode('a/+b'));
    expect(megaBase64Decode('YQ'), Uint8List.fromList(<int>[0x61]));
  });

  test('unmergeFileKey XORs halves', () {
    final merged = Uint8List.fromList(<int>[
      ...List<int>.filled(16, 0x11),
      ...List<int>.filled(16, 0x22),
    ]);
    expect(
        unmergeFileKey(merged), Uint8List.fromList(List<int>.filled(16, 0x33)));
    expect(() => unmergeFileKey(Uint8List(16)), throwsArgumentError);
  });

  test('attributes round-trip with MEGA marker', () {
    final key = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
    final encrypted =
        encryptAttributes(key, <String, dynamic>{'n': 'фото.jpg'});
    final decrypted = decryptAttributes(key, encrypted);
    // ignore: avoid_print
    print('DIAG attrs.b64=$encrypted');
    // ignore: avoid_print
    print('DIAG attrs.map=$decrypted');
    expect(decrypted['n'], 'фото.jpg');
    // wrong key → garbage that does not start with MEGA
    final wrong = Uint8List.fromList(List<int>.generate(16, (i) => 200 - i));
    expect(decryptAttributes(wrong, encrypted), isEmpty);
  });

  test('PBKDF2-HMAC-SHA512 properties', () {
    final a = pbkdf2Sha512(utf8.encode('пароль'), utf8.encode('salt'), 10, 64);
    final b = pbkdf2Sha512(utf8.encode('пароль'), utf8.encode('salt'), 10, 64);
    final c = pbkdf2Sha512(utf8.encode('пароль'), utf8.encode('salt2'), 10, 64);
    final d = pbkdf2Sha512(utf8.encode('пароль2'), utf8.encode('salt'), 10, 64);
    expect(a.length, 64);
    expect(a, b);
    expect(a, isNot(c));
    expect(a, isNot(d));
    // Known RFC-style vector: PBKDF2-HMAC-SHA512("password","salt",1,64)
    final known =
        pbkdf2Sha512(utf8.encode('password'), utf8.encode('salt'), 1, 64);
    expect(
      megaBase64Encode(known),
      megaBase64Encode(hex(
        '867f70cf1ade02cff3752599a3a53dc4af34c7a669815ae5d513554e1c8cf252'
        'c02d470a285a0501bad999bfe943c08f050235d7d68b1da55e63f73b60a57fce',
      )),
    );
  });

  test('password-protected link: full round-trip', () async {
    final handle = <int>[1, 2, 3, 4, 5, 6];
    final folderKey = Uint8List.fromList(
      List<int>.generate(16, (i) => i * 3),
    );
    final blob = await encryptMegaPasswordLink(
      isFolder: true,
      handle: handle,
      password: 'пароль123',
      key: folderKey,
    );
    final decrypted = await decryptMegaPasswordLink(
      megaBase64Decode(blob),
      'пароль123',
    );
    expect(decrypted.isFolder, isTrue);
    expect(decrypted.handle, handle);
    expect(decrypted.key, folderKey);

    await expectLater(
      decryptMegaPasswordLink(megaBase64Decode(blob), 'другой'),
      throwsA(isA<MegaPasswordException>()),
    );
    await expectLater(
      decryptMegaPasswordLink(Uint8List(10), 'пароль123'),
      throwsA(isA<MegaPasswordException>()),
    );
  });

  test('MEGA chunk lattice (128K..1M)', () {
    expect(megaChunkFloor(0), 0);
    expect(megaChunkCeil(0), 131072);
    expect(megaChunkFloor(131072), 131072);
    expect(megaChunkCeil(131072), 393216);
    expect(megaChunkFloor(3670015), 2752512);
    expect(megaChunkFloor(3670016), 3670016);
    expect(megaChunkCeil(3670016), 4718592);
    expect(megaChunkFloor(5000000), 4718592);
    expect(megaChunkCeil(5000000), 5767168);
    expect(megaChunkCeil(0, 100000), 100000);
    expect(megaChunkSizeForStart(0), 131072);
    expect(megaChunkSizeForStart(131072), 262144);
    expect(megaChunkSizeForStart(3670016), 1048576);
  });
}
