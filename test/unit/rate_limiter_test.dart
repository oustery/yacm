import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yacm/core/public_session.dart';
import '../ci_probe.dart';

/// Replays a scripted list of responses and records every request that really
/// reaches the transport layer. This lets the real [RateLimitInterceptor] run
/// instead of mocking [Dio] itself (a mocked Dio never runs interceptors).
class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.plan);

  final List<ResponseBody Function()> plan;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final index = requests.length - 1;
    final step = index < plan.length ? index : plan.length - 1;
    return plan[step]();
  }

  @override
  void close({bool force = false}) {}
}

Dio _dioWith(_ScriptedAdapter adapter) => Dio()..httpClientAdapter = adapter;

ResponseBody _json(String body, int status) {
  return ResponseBody.fromString(
    body,
    status,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['application/json'],
    },
  );
}

ResponseBody _retryAfter(String body, int status, String seconds) {
  return ResponseBody.fromString(
    body,
    status,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['application/json'],
      'retry-after': <String>[seconds],
    },
  );
}

void main() {
  probeSuite('unit/rate_limiter_test.dart');
  tearDownAll(() => probeDone('unit/rate_limiter_test.dart'));

  group('RateLimiter', () {
    test('honours Retry-After header', () {
      final limiter = RateLimiter();
      expect(limiter.delayFor(1, retryAfter: '3'), const Duration(seconds: 3));
      expect(
          limiter.delayFor(9, retryAfter: '120'), const Duration(seconds: 120));
    });

    test('ignores unusable Retry-After values', () {
      final limiter = RateLimiter(random: _DeterministicRandom());
      final fallback = const Duration(seconds: 5);
      expect(limiter.delayFor(1, retryAfter: '  '), fallback);
      expect(limiter.delayFor(1, retryAfter: 'soon'), fallback);
      expect(limiter.delayFor(1, retryAfter: '0'), fallback);
    });

    test('backoff is 5s * attempt + jitter', () {
      final limiter = RateLimiter(random: _DeterministicRandom());
      final delay = limiter.delayFor(2);
      expect(delay.inMilliseconds, greaterThanOrEqualTo(10000));
      expect(delay.inMilliseconds, lessThan(11000));
    });

    test('meta allows 8 retries, bytes allow 5', () {
      final limiter = RateLimiter();
      expect(limiter.maxRetriesFor(isBytesRequest: false), 8);
      expect(limiter.maxRetriesFor(isBytesRequest: true), 5);
      expect(limiter.shouldRetry(8, isBytesRequest: false), isTrue);
      expect(limiter.shouldRetry(9, isBytesRequest: false), isFalse);
      expect(limiter.shouldRetry(5, isBytesRequest: true), isTrue);
      expect(limiter.shouldRetry(6, isBytesRequest: true), isFalse);
    });
  });

  group('RateLimitInterceptor (real Dio + scripted adapter)', () {
    test('retries 429 with Retry-After and resolves', () async {
      final adapter = _ScriptedAdapter(<ResponseBody Function()>[
        () => _retryAfter('{"error":"too many"}', 429, '2'),
        () => _json('ok', 200),
      ]);
      final delays = <Duration>[];
      final limiter = RateLimiter(
        maxMetaRetries: 3,
        sleep: (Duration delay) async => delays.add(delay),
      );
      final session = PublicSession(
        dio: _dioWith(adapter),
        rateLimiter: limiter,
      );

      final response = await session.dio.get<String>(
        '/x',
        options: Options(responseType: ResponseType.plain),
      );

      expect(response.statusCode, 200);
      expect(response.data, 'ok');
      expect(delays, <Duration>[const Duration(seconds: 2)]);
      expect(adapter.requests, hasLength(2));
    });

    test('gives up after the byte-request retry budget', () async {
      final adapter = _ScriptedAdapter(<ResponseBody Function()>[
        () => ResponseBody.fromBytes(<int>[1, 2, 3], 429),
      ]);
      final limiter = RateLimiter(
        maxBytesRetries: 1,
        sleep: (Duration _) async {},
      );
      final session = PublicSession(
        dio: _dioWith(adapter),
        rateLimiter: limiter,
      );

      await expectLater(
        session.dio.get<List<int>>(
          '/bytes',
          options: Options(responseType: ResponseType.bytes),
        ),
        throwsA(isA<DioException>()),
      );
      expect(adapter.requests, hasLength(2));
      expect(adapter.requests.last.extra['yacmRateAttempt'], 1);
    });

    test('passes non-429 errors through untouched', () async {
      final adapter = _ScriptedAdapter(<ResponseBody Function()>[
        () => _json('{"error":"boom"}', 500),
      ]);
      final limiter = RateLimiter(sleep: (Duration _) async {});
      final session = PublicSession(
        dio: _dioWith(adapter),
        rateLimiter: limiter,
      );

      await expectLater(
        session.dio.get<dynamic>('/boom'),
        throwsA(
          isA<DioException>().having(
            (DioException e) => e.response?.statusCode,
            'statusCode',
            500,
          ),
        ),
      );
      expect(adapter.requests, hasLength(1));
    });
  });

  test('session sets browser headers and cookie jar', () {
    final session = PublicSession();
    expect(session.dio.options.headers['User-Agent'], contains('Android'));
    expect(session.cookieJar, isNotNull);
    expect(session.dio.options.validateStatus(429), isTrue);
    expect(session.dio.options.validateStatus(500), isFalse);
  });
}

class _DeterministicRandom implements math.Random {
  @override
  int nextInt(int max) => 0;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
