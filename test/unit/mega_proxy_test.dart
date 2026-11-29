import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yacm/core/mega_crypto.dart';
import 'package:yacm/ui/widgets/player/mega_proxy_server.dart';
import '../ci_probe.dart';

void main() {
  probeSuite('unit/mega_proxy_test.dart');
  tearDownAll(() => probeDone('unit/mega_proxy_test.dart'));
  test('proxy serves decrypted ranges of the MEGA stream', () async {
    final aesKey = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
    final nonce = Uint8List.fromList(List<int>.generate(8, (i) => i + 3));
    const size = 300000;
    final plaintext = Uint8List.fromList(
      List<int>.generate(size, (i) => i % 251),
    );

    // key32 in MEGA file-key layout: aesKey = halves XOR, nonce = [16:24).
    final key32 = Uint8List(32);
    key32.setRange(16, 24, nonce);
    for (var i = 0; i < 16; i++) {
      key32[i] = aesKey[i] ^ key32[i + 16];
    }
    expect(unmergeFileKey(key32), aesKey);

    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((request) async {
      final parts = request.uri.path.split('/');
      final range = parts.last.split('-');
      final start = int.parse(range[0]);
      final end = int.parse(range[1]);
      final slice = plaintext.sublist(start, end + 1);
      final cipher =
          aesCtrCrypt(aesKey, nonce, start, slice); // CTR == XOR keystream
      request.response.add(cipher);
      await request.response.close();
    });

    final proxy = MegaProxyServer(Dio());
    final client = HttpClient();
    await proxy.start();
    addTearDown(() async {
      client.close(force: true);
      await proxy.stop();
      await upstream.close(force: true);
    });
    final source = MegaStreamSource(
      id: 'item1',
      tempUrl: 'http://127.0.0.1:${upstream.port}/file',
      key32: key32,
      size: size,
      dio: proxy.dio,
    );
    final url = proxy.register(source);

    // Range request
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set(HttpHeaders.rangeHeader, 'bytes=100000-100020');
    final res = await req.close();
    expect(res.statusCode, 206);
    expect(
      res.headers.value(HttpHeaders.contentRangeHeader),
      'bytes 100000-100020/$size',
    );
    final body = await res
        .fold(
          BytesBuilder(copy: false),
          (builder, chunk) => builder..add(chunk),
        )
        .then((builder) => builder.toBytes());
    expect(body, plaintext.sublist(100000, 100021));

    // Full request
    final fullReq = await client.getUrl(Uri.parse(url));
    final fullRes = await fullReq.close();
    expect(fullRes.statusCode, 200);
    final full = await fullRes
        .fold(
          BytesBuilder(copy: false),
          (builder, chunk) => builder..add(chunk),
        )
        .then((builder) => builder.toBytes());
    expect(full, plaintext);

    // Unknown stream → 404
    proxy.unregister('item1');
    final missing = await client.getUrl(Uri.parse(url));
    final missingRes = await missing.close();
    expect(missingRes.statusCode, 404);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
