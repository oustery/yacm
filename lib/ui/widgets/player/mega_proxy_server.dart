import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/mega_crypto.dart';
import '../../../core/public_session.dart';
import '../../../core/range_stream.dart';
import '../../../data/providers/cloud_provider.dart';

/// A registered MEGA stream: temporary `g` URL + file key, decrypted locally
/// on the fly.
class MegaStreamSource {
  MegaStreamSource({
    required this.id,
    required this.tempUrl,
    required this.key32,
    required this.size,
    required this.dio,
  });

  final String id;
  final String tempUrl;
  final Uint8List key32;
  final int size;
  final Dio dio;

  Uint8List get aesKey => megaAesKey(key32);

  Uint8List get nonce {
    if (key32.length >= 24) {
      return Uint8List.fromList(key32.sublist(16, 24));
    }
    return Uint8List.fromList(key32.sublist(0, 8));
  }

  /// Fetches and decrypts the byte range `[start, endExclusive)` in MEGA
  /// chunks (128K..1M lattice), restarting CTR per fetched piece.
  Stream<List<int>> decryptedRange(int start, int endExclusive) async* {
    if (start < 0 || endExclusive > size || endExclusive < start) {
      throw CloudException('Некорректный диапазон $start..$endExclusive',
          statusCode: 416);
    }
    var position = start - start % 16;
    final skip = start - position;
    var first = true;
    while (position < endExclusive) {
      final chunkEnd = megaChunkCeil(position, endExclusive);
      final data = await _fetchRange(position, chunkEnd - 1);
      final decrypted = aesCtrCrypt(aesKey, nonce, position, data);
      if (first && skip > 0) {
        first = false;
        yield Uint8List.sublistView(decrypted, skip);
      } else {
        first = false;
        yield decrypted;
      }
      position = chunkEnd;
    }
  }

  /// MEGA expresses ranges as a URL suffix `{tempUrl}/{start}-{endInclusive}`.
  Future<Uint8List> _fetchRange(int start, int endInclusive) async {
    final response = await dio.get(
      '$tempUrl/$start-$endInclusive',
      options: Options(
        responseType: ResponseType.bytes,
        headers: <String, dynamic>{
          'User-Agent': PublicSession.mobileUserAgent,
          'Referer': 'https://mega.nz/',
        },
      ),
    );
    final status = response.statusCode;
    if (status == 509) {
      throw const CloudException('Исчерпан лимит трафика MEGA',
          statusCode: 509);
    }
    if (status != 200 && status != 206) {
      throw CloudException('MEGA вернула HTTP $status', statusCode: status);
    }
    final data = response.data;
    if (data is! List<int>) {
      throw const CloudException('Некорректные данные от MEGA');
    }
    return Uint8List.fromList(data);
  }
}

/// Local HTTP proxy on 127.0.0.1 serving decrypted MEGA bytes to
/// video_player / VLC / image loaders, translating Range requests.
class MegaProxyServer {
  MegaProxyServer(this._dio) : _sources = <String, MegaStreamSource>{};

  final Dio _dio;
  final Map<String, MegaStreamSource> _sources;
  HttpServer? _server;
  int? _port;

  bool get isRunning => _server != null;

  /// Dio used for upstream MEGA range requests (also passed to sources).
  Dio get dio => _dio;

  Future<int> start() async {
    final existing = _port;
    if (existing != null) {
      return existing;
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    _port = server.port;
    server.listen(_handle, onError: (Object _) {}, cancelOnError: false);
    return _port!;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _port = null;
    _sources.clear();
  }

  String register(MegaStreamSource source) {
    _sources[source.id] = source;
    return urlFor(source.id);
  }

  void unregister(String id) => _sources.remove(id);

  String urlFor(String id) => 'http://127.0.0.1:${_port ?? 0}/stream/$id';

  Future<void> _handle(HttpRequest request) async {
    try {
      final id = request.uri.path.startsWith('/stream/')
          ? request.uri.path.substring('/stream/'.length)
          : '';
      final source = _sources[id];
      if (source == null) {
        _plain(request, HttpStatus.notFound, 'no such stream');
        return;
      }
      final parsed = parseRangeHeader(
        request.headers.value(HttpHeaders.rangeHeader),
        source.size,
      );
      final start = parsed?.$1 ?? 0;
      final end = parsed?.$2 ?? source.size - 1;
      request.response.statusCode =
          parsed == null ? HttpStatus.ok : HttpStatus.partialContent;
      request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      request.response.headers.contentType = ContentType.binary;
      if (parsed != null) {
        request.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/${source.size}',
        );
      }
      request.response.contentLength = end - start + 1;
      if (request.method == 'HEAD') {
        await request.response.flush();
        await request.response.close();
        return;
      }
      await for (final chunk in source.decryptedRange(start, end + 1)) {
        request.response.add(chunk);
      }
      await request.response.close();
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.badGateway;
        await request.response.close();
      } catch (_) {
        // response already closed by the aborted player request
      }
    }
  }

  void _plain(HttpRequest request, int status, String message) {
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType.text;
    request.response.write(message);
    request.response.close();
  }
}
