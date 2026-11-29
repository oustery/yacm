import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:yacm/core/public_session.dart';
import '../ci_probe.dart';

class _MockDio extends Mock implements Dio {}

void main() {
  probeSuite('unit/rate_limiter_test.dart');
  tearDownAll(() => probeDone('unit/rate_limiter_test.dart'));
  setUpAll(() {
    registerFallbackValue(RequestOptions(path: '/'));
    registerFallbackValue(<String, dynamic>{});
  });

  group('RateLimiter', () {
    test('honours Retry-After header', () {
      final limiter = RateLimiter();
      expect(limiter.delayFor(1, retryAfter: '3'), const Duration(seconds: 3));
      expect(
          limiter.delayFor(9, retryAfter: '120'), const Duration(seconds: 120));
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

  test('interceptor retries 429 using Retry-After and resolves', () async {
    final dio = _MockDio();
    final delays = <Duration>[];
    final limiter = RateLimiter(
      maxMetaRetries: 3,
      sleep: (delay) async => delays.add(delay),
    );
    final options = RequestOptions(path: '/x');
    when(
      () => dio.get(any()),
    ).thenThrow(
      DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: options,
          statusCode: 429,
          headers: Headers.fromMap(<String, List<String>>{
            'retry-after': <String>['2'],
          }),
        ),
      ),
    );
    when(() => dio.fetch<dynamic>(any())).thenAnswer(
      (_) async => Response<dynamic>(
        requestOptions: options,
        statusCode: 200,
        data: 'ok',
      ),
    );
    final session = PublicSession(dio: dio, rateLimiter: limiter);
    final response = await session.dio.get<dynamic>('/x');
    expect(response.statusCode, 200);
    expect(response.data, 'ok');
    expect(delays, <Duration>[const Duration(seconds: 2)]);
  });

  test('interceptor gives up after byte-request retry budget', () async {
    final dio = _MockDio();
    final limiter = RateLimiter(maxBytesRetries: 1, sleep: (_) async {});
    final options = RequestOptions(path: '/x')
      ..responseType = ResponseType.bytes;
    final error = DioException(
      requestOptions: options,
      type: DioExceptionType.badResponse,
      response: Response<dynamic>(
        requestOptions: options,
        statusCode: 429,
      ),
    );
    when(() => dio.get(any())).thenThrow(error);
    when(() => dio.fetch<dynamic>(any())).thenThrow(error);
    final session = PublicSession(dio: dio, rateLimiter: limiter);
    await expectLater(
      session.dio.get<dynamic>('/x'),
      throwsA(isA<DioException>()),
    );
    verify(() => dio.fetch<dynamic>(any())).called(1);
  });

  test('session sets browser headers and cookie jar', () {
    final session = PublicSession();
    expect(
      session.dio.options.headers['User-Agent'],
      contains('Android'),
    );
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
