import 'dart:io';
import 'dart:math' as math;

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

/// Retry policy for HTTP 429 responses: honours Retry-After when present,
/// otherwise backs off 5s * attempt with a small jitter. Meta requests may
/// retry up to 8 times, byte requests (streams) up to 5.
class RateLimiter {
  RateLimiter({
    this.maxMetaRetries = 8,
    this.maxBytesRetries = 5,
    this.baseDelay = const Duration(seconds: 5),
    math.Random? random,
    Future<void> Function(Duration delay)? sleep,
  })  : random = random ?? math.Random(),
        _sleep = sleep ?? ((delay) => Future<void>.delayed(delay));

  final int maxMetaRetries;
  final int maxBytesRetries;
  final Duration baseDelay;
  final math.Random random;
  final Future<void> Function(Duration) _sleep;

  int maxRetriesFor({required bool isBytesRequest}) =>
      isBytesRequest ? maxBytesRetries : maxMetaRetries;

  bool shouldRetry(int attempt, {required bool isBytesRequest}) =>
      attempt <= maxRetriesFor(isBytesRequest: isBytesRequest);

  /// Delay before the [attempt]-th retry (1-based).
  Duration delayFor(int attempt, {String? retryAfter}) {
    final seconds = retryAfter?.trim().isEmpty ?? true
        ? null
        : int.tryParse(retryAfter!.trim());
    if (seconds != null && seconds > 0) {
      return Duration(seconds: seconds);
    }
    final jitterMs = random.nextInt(1000);
    return baseDelay * attempt + Duration(milliseconds: jitterMs);
  }

  Future<void> wait(Duration delay) => _sleep(delay);
}

/// Interceptor implementing the [RateLimiter] policy on any Dio instance.
class RateLimitInterceptor extends Interceptor {
  RateLimitInterceptor(this._dio, this._limiter);

  final Dio _dio;
  final RateLimiter _limiter;

  static const String _attemptKey = 'yacmRateAttempt';

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final response = err.response;
    if (response?.statusCode != 429) {
      return handler.next(err);
    }
    final options = err.requestOptions;
    final attempt = (options.extra[_attemptKey] as int? ?? 0) + 1;
    final isBytesRequest = options.responseType == ResponseType.bytes ||
        options.responseType == ResponseType.stream;
    if (!_limiter.shouldRetry(attempt, isBytesRequest: isBytesRequest)) {
      return handler.next(err);
    }
    final retryAfter = response?.headers.value(HttpHeaders.retryAfterHeader);
    await _limiter.wait(
      _limiter.delayFor(attempt, retryAfter: retryAfter),
    );
    options.extra[_attemptKey] = attempt;
    try {
      final res = await _dio.fetch<dynamic>(options);
      return handler.resolve(res);
    } on DioException catch (retryError) {
      return handler.next(retryError);
    }
  }
}

/// Browser-imitating public session shared by all providers: mobile Chrome
/// User-Agent, Accept/Accept-Language headers, in-memory CookieJar, lenient
/// status validation (<500 never throws) and 429 handling. No OAuth, no API
/// tokens anywhere — this is a public-links-only client.
class PublicSession {
  PublicSession({Dio? dio, CookieJar? cookieJar, RateLimiter? rateLimiter})
      : cookieJar = cookieJar ?? CookieJar(),
        rateLimiter = rateLimiter ?? RateLimiter() {
    this.dio = dio ?? _buildDefaultDio();
    this.dio.interceptors.add(CookieManager(this.cookieJar));
    this.dio.interceptors.add(RateLimitInterceptor(this.dio, this.rateLimiter));
  }

  late final Dio dio;
  final CookieJar cookieJar;
  final RateLimiter rateLimiter;

  static const String mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/124.0.0.0 Mobile Safari/537.36';

  static Dio _buildDefaultDio() {
    return Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 120),
        validateStatus: (code) => code != null && code < 500,
        followRedirects: true,
        maxRedirects: 8,
        headers: <String, dynamic>{
          'User-Agent': mobileUserAgent,
          'Accept': '*/*',
          'Accept-Language': 'ru-RU,ru;q=0.9,en;q=0.8',
        },
      ),
    );
  }
}
