import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:pointycastle/export.dart';

/// Base64url helpers using the MEGA alphabet: '+' → '-', '/' → '_', '='
/// stripped on encode; decode tolerates missing padding.
Uint8List megaBase64Decode(String input) {
  final normalized = input.replaceAll('-', '+').replaceAll('_', '/');
  final padding = (4 - normalized.length % 4) % 4;
  return Uint8List.fromList(
    base64.decode(normalized + ('=' * padding)),
  );
}

String megaBase64Encode(List<int> bytes) {
  final encoded = base64.encode(bytes);
  return encoded.replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}

/// MEGA file keys are 32 bytes: bytes [0..16) XOR bytes [16..32) give the
/// AES-128 key, [16..24) is the CTR nonce, [24..32) is the MAC.
Uint8List unmergeFileKey(Uint8List merged) {
  if (merged.length != 32) {
    throw ArgumentError.value(merged.length, 'merged', 'expected 32 bytes');
  }
  final key = Uint8List(16);
  for (var i = 0; i < 16; i++) {
    key[i] = merged[i] ^ merged[i + 16];
  }
  return key;
}

/// 16-byte AES key of a node: file keys (32 bytes) are unmerged, folder keys
/// (16 bytes) are used as-is.
Uint8List megaAesKey(Uint8List key32) =>
    key32.length == 32 ? unmergeFileKey(key32) : key32;

/// pointycastle's [BlockCipher.process] handles a single block only, so
/// multi-block payloads (32-byte MEGA keys, attribute blobs) are processed
/// block by block here.
Uint8List _ecbProcess(BlockCipher cipher, Uint8List data) {
  final out = Uint8List(data.length);
  final blockSize = cipher.blockSize;
  for (var offset = 0; offset < data.length; offset += blockSize) {
    cipher.processBlock(data, offset, out, offset);
  }
  return out;
}

/// AES-128-ECB, no padding, in 16-byte blocks (MEGA key field decryption).
Uint8List aesEcbDecrypt(List<int> key, List<int> data) {
  if (data.isEmpty || data.length % 16 != 0) {
    throw ArgumentError('data must be a non-empty multiple of 16 bytes');
  }
  final cipher = BlockCipher('AES')
    ..init(false, KeyParameter(Uint8List.fromList(key)));
  return _ecbProcess(cipher, Uint8List.fromList(data));
}

Uint8List aesEcbEncrypt(List<int> key, List<int> data) {
  if (data.isEmpty || data.length % 16 != 0) {
    throw ArgumentError('data must be a non-empty multiple of 16 bytes');
  }
  final cipher = BlockCipher('AES')
    ..init(true, KeyParameter(Uint8List.fromList(key)));
  return _ecbProcess(cipher, Uint8List.fromList(data));
}

Uint8List _cbcProcess(BlockCipher cipher, Uint8List data) {
  final out = Uint8List(data.length);
  final blockSize = cipher.blockSize;
  for (var offset = 0; offset < data.length; offset += blockSize) {
    cipher.processBlock(data, offset, out, offset);
  }
  return out;
}

/// AES-128-CBC without padding (MEGA attributes use zero padding).
Uint8List aesCbcDecrypt(List<int> key, List<int> iv, List<int> data) {
  if (data.isEmpty || data.length % 16 != 0) {
    throw ArgumentError('data must be a non-empty multiple of 16 bytes');
  }
  final cipher = BlockCipher('AES/CBC')
    ..init(
      false,
      ParametersWithIV(
          KeyParameter(Uint8List.fromList(key)), Uint8List.fromList(iv)),
    );
  return _cbcProcess(cipher, Uint8List.fromList(data));
}

Uint8List aesCbcEncrypt(List<int> key, List<int> iv, List<int> data) {
  final remainder = data.length % 16;
  final padded = remainder == 0
      ? Uint8List.fromList(data)
      : (Uint8List(data.length + (16 - remainder))
        ..setRange(0, data.length, data));
  final cipher = BlockCipher('AES/CBC')
    ..init(
      true,
      ParametersWithIV(
          KeyParameter(Uint8List.fromList(key)), Uint8List.fromList(iv)),
    );
  return _cbcProcess(cipher, padded);
}

/// AES-128-CTR transform of [data] for the MEGA stream at absolute
/// [byteOffset]: [nonce] (8 bytes, MEGA: key32[16:24]) followed by a 64-bit
/// big-endian counter = byteOffset / 16. Every 16-byte block of the file uses
/// counter = blockIndex, so chunks decrypt independently.
Uint8List aesCtrCrypt(
    List<int> key, List<int> nonce, int byteOffset, List<int> data) {
  final iv = Uint8List(16);
  iv.setRange(0, 8, Uint8List.fromList(nonce));
  final counter = byteOffset ~/ 16;
  for (var i = 0; i < 8; i++) {
    iv[15 - i] = (counter >> (8 * i)) & 0xFF;
  }
  final cipher = StreamCipher('AES/CTR')
    ..init(true, ParametersWithIV(KeyParameter(Uint8List.fromList(key)), iv));
  return cipher.process(Uint8List.fromList(data));
}

/// Decrypts a MEGA attribute blob: AES-128-CBC with a zero IV, plaintext is
/// the literal "MEGA" marker + JSON, zero-padded; cut at the first NUL byte.
Map<String, dynamic> decryptAttributes(List<int> itemKey, String attrBase64) {
  final blob = megaBase64Decode(attrBase64);
  if (blob.isEmpty) {
    return <String, dynamic>{};
  }
  final data = aesCbcDecrypt(
    itemKey,
    List<int>.filled(16, 0),
    blob,
  );
  final nul = data.indexOf(0);
  final usable = nul >= 0 ? data.sublist(0, nul) : data;
  final text = utf8.decode(usable, allowMalformed: true);
  if (!text.startsWith('MEGA')) {
    return <String, dynamic>{};
  }
  try {
    final decoded = jsonDecode(text.substring(4));
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  } on FormatException {
    return <String, dynamic>{};
  }
}

/// Encrypts attributes the way MEGA does (used by tests to build fixtures and
/// by [decryptAttributes] round-trip checks).
String encryptAttributes(List<int> itemKey, Map<String, dynamic> attrs) {
  final plaintext = utf8.encode('MEGA${jsonEncode(attrs)}');
  final remainder = plaintext.length % 16;
  final padded = remainder == 0
      ? plaintext
      : (plaintext.toList()..addAll(List<int>.filled(16 - remainder, 0)));
  return megaBase64Encode(
    aesCbcEncrypt(itemKey, List<int>.filled(16, 0), padded),
  );
}

/// PBKDF2-HMAC-SHA512 (used by MEGA password-protected links).
Uint8List pbkdf2Sha512(
    List<int> password, List<int> salt, int iterations, int length) {
  final derivator = PBKDF2KeyDerivator(HMac(SHA512Digest(), 128))
    ..init(Pbkdf2Parameters(Uint8List.fromList(salt), iterations, length));
  return derivator.process(Uint8List.fromList(password));
}

/// HMAC-SHA256 via the `cryptography` package.
Future<Uint8List> hmacSha256(List<int> key, List<int> data) async {
  final mac = await Hmac.sha256().calculateMac(
    data,
    secretKey: SecretKey(Uint8List.fromList(key)),
  );
  return Uint8List.fromList(mac.bytes);
}

class MegaPasswordException implements Exception {
  MegaPasswordException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Decrypted payload of a MEGA `#P!` password-protected link.
class MegaPasswordLink {
  const MegaPasswordLink({
    required this.isFolder,
    required this.handle,
    required this.salt,
    required this.key,
  });

  final bool isFolder;
  final Uint8List handle;
  final Uint8List salt;
  final Uint8List key;
}

/// Parses and decrypts a MEGA password-protected link blob
/// (`#P!<base64url>` layout: algorithm(1) | type(1) | handle(6) | salt(32) |
/// encKey(16|32) | HMAC-SHA256(32)). The password never leaves the device:
/// the key is derived locally with PBKDF2-HMAC-SHA512(password, salt, 100000,
/// 64) and verified via HMAC-SHA256 before use.
Future<MegaPasswordLink> decryptMegaPasswordLink(
  Uint8List blob,
  String password,
) async {
  if (blob.length < 88) {
    throw MegaPasswordException('P! blob too short');
  }
  final algorithm = blob[0];
  final type = blob[1];
  final keyLength = type == 1 ? 32 : 16;
  final expectedLength = 40 + keyLength + 32;
  if (blob.length != expectedLength) {
    throw MegaPasswordException('P! blob size mismatch');
  }
  final handle = Uint8List.fromList(blob.sublist(2, 8));
  final salt = Uint8List.fromList(blob.sublist(8, 40));
  final encryptedKey = Uint8List.fromList(blob.sublist(40, 40 + keyLength));
  final mac = Uint8List.fromList(blob.sublist(40 + keyLength, expectedLength));

  final derived = pbkdf2Sha512(utf8.encode(password), salt, 100000, 64);
  Uint8List macKey;
  Uint8List xorKey;
  if (algorithm == 2) {
    macKey = Uint8List.fromList(derived.sublist(32, 64));
    xorKey = Uint8List.fromList(derived.sublist(0, keyLength));
  } else if (algorithm == 1) {
    // Legacy webclient variant: data and key roles are swapped.
    macKey = Uint8List.fromList(derived.sublist(0, 32));
    xorKey = Uint8List.fromList(derived.sublist(32, 32 + keyLength));
  } else {
    throw MegaPasswordException('unsupported P! algorithm $algorithm');
  }

  final expectedMac = await hmacSha256(
    macKey,
    blob.sublist(0, 40 + keyLength),
  );
  for (var i = 0; i < 32; i++) {
    if (mac[i] != expectedMac[i]) {
      throw MegaPasswordException('wrong password');
    }
  }

  final key = Uint8List(keyLength);
  for (var i = 0; i < keyLength; i++) {
    key[i] = encryptedKey[i] ^ xorKey[i];
  }
  return MegaPasswordLink(
    isFolder: type != 1,
    handle: handle,
    salt: salt,
    key: key,
  );
}

/// Builds a `#P!` blob (used by tests to generate fixtures).
Future<String> encryptMegaPasswordLink({
  required bool isFolder,
  required List<int> handle,
  required String password,
  required List<int> key,
}) async {
  final salt = pbkdf2Sha512(utf8.encode(password), utf8.encode('salt'), 1,
      32); // deterministic salt for tests
  final derived = pbkdf2Sha512(utf8.encode(password), salt, 100000, 64);
  final keyLength = key.length;
  final encryptedKey = Uint8List(keyLength);
  for (var i = 0; i < keyLength; i++) {
    encryptedKey[i] = key[i] ^ derived[i];
  }
  final head = <int>[
    2,
    isFolder ? 0 : 1,
    ...handle,
    ...salt,
    ...encryptedKey,
  ];
  final mac = await hmacSha256(
    Uint8List.fromList(derived.sublist(32, 64)),
    head,
  );
  return megaBase64Encode(<int>[...head, ...mac]);
}

const int megaSegSize = 131072; // 128 KiB

/// Start of the MEGA chunk containing [position] (ChunkedHash::chunkfloor).
int megaChunkFloor(int position) {
  var cp = 0;
  for (var i = 1; i <= 8; i++) {
    final np = cp + i * megaSegSize;
    if (position >= cp && position < np) {
      return cp;
    }
    cp = np;
  }
  return ((position - cp) & -(8 * megaSegSize)) + cp;
}

/// End (exclusive) of the MEGA chunk containing [position]
/// (ChunkedHash::chunkceil), clamped to [limit] when given.
int megaChunkCeil(int position, [int? limit]) {
  var cp = 0;
  for (var i = 1; i <= 8; i++) {
    final np = cp + i * megaSegSize;
    if (position >= cp && position < np) {
      return limit != null && np > limit ? limit : np;
    }
    cp = np;
  }
  final next =
      cp + 8 * megaSegSize * (((position - cp) ~/ (8 * megaSegSize)) + 1);
  return limit != null && next > limit ? limit : next;
}

/// Size of the MEGA chunk starting exactly at [chunkStart].
int megaChunkSizeForStart(int chunkStart) {
  var cp = 0;
  for (var i = 1; i <= 8; i++) {
    if (chunkStart == cp) {
      return i * megaSegSize;
    }
    cp += i * megaSegSize;
  }
  return 8 * megaSegSize;
}
