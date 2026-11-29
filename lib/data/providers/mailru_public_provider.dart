import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/link_classifier.dart';
import '../../core/result.dart';
import '../../domain/models/cloud_item.dart';
import 'cloud_provider.dart';

/// Cloud.mail.ru public links without any auth: weblink meta via
/// api/v2/folder?weblink=..., shard via api/v2/dispatcher, direct URL via the
/// weblink_get shard (requires the X-Requested-With header, like the web
/// client). Password ("pin") flows through api/v4/public/pin/exchange and is
/// sent as a pin query parameter on list calls.
class MailruPublicProvider extends CloudProvider {
  MailruPublicProvider(this._dio);

  final dynamic _dio;

  static const String _host = 'https://cloud.mail.ru';

  @override
  CloudProviderType get type => CloudProviderType.mailru;

  /// Extracts the "weblink" (`ID/NAME[/sub]`) part of a /public/... URL.
  static String? extractWeblink(String url) {
    final uri = LinkClassifier.normalize(url);
    if (uri == null) {
      return null;
    }
    final segments = uri.pathSegments
        .map((segment) => Uri.decodeComponent(segment))
        .toList();
    final publicIndex = segments.indexWhere(
      (segment) => segment.toLowerCase() == 'public',
    );
    if (publicIndex < 0 || segments.length <= publicIndex + 1) {
      return null;
    }
    return segments
        .sublist(publicIndex + 1)
        .where((segment) => segment.isNotEmpty)
        .join('/');
  }

  static String normalizeSubPath(String? path) {
    if (path == null || path.isEmpty || path == '/') {
      return '';
    }
    final trimmed = path.startsWith('/') ? path.substring(1) : path;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  @override
  Future<Result<FolderListing>> listFolder(
    String link, {
    String? password,
    String? path = '/',
    int offset = 0,
    int limit = 100,
  }) =>
      guard(() async {
        final weblink = extractWeblink(link);
        if (weblink == null || weblink.isEmpty) {
          throw const CloudException(
            'Некорректная ссылка cloud.mail.ru',
            statusCode: 400,
            gone: true,
          );
        }
        final sub = normalizeSubPath(path);
        final weblinkParam = sub.isEmpty ? weblink : '$weblink/$sub';
        final response = await _dio.get(
          '$_host/api/v2/folder',
          queryParameters: <String, dynamic>{
            'weblink': weblinkParam,
            'offset': offset,
            'limit': limit,
            'api': 2,
            if (password != null && password.isNotEmpty) 'pin': password,
          },
        );
        final body = _ensureBody(response.statusCode, response.data,
            passwordSupplied: password != null && password.isNotEmpty);
        final entries = (body['list'] as List?) ?? const [];
        final items = entries.map(_mapEntry).toList();
        final count = body['count'] is Map
            ? Map<String, dynamic>.from(body['count'] as Map)
            : const <String, dynamic>{};
        final total = ((count['files'] as num?)?.toInt() ?? 0) +
            ((count['folders'] as num?)?.toInt() ?? 0);
        return FolderListing(
          items: items,
          total: total > 0 ? total : items.length,
          offset: offset,
          linkPath: sub.isEmpty ? '/' : '/$sub',
        );
      });

  @override
  Future<Result<CloudItem>> resolveItem(
    String link, {
    String? password,
  }) =>
      guard(() async {
        final weblink = extractWeblink(link);
        if (weblink == null || weblink.isEmpty) {
          throw const CloudException(
            'Некорректная ссылка cloud.mail.ru',
            statusCode: 400,
            gone: true,
          );
        }
        final response = await _dio.get(
          '$_host/api/v2/file',
          queryParameters: <String, dynamic>{
            'weblink': weblink,
            'api': 2,
            if (password != null && password.isNotEmpty) 'pin': password,
          },
        );
        final body = _ensureBody(response.statusCode, response.data,
            passwordSupplied: password != null && password.isNotEmpty);
        return CloudItem(
          id: body['weblink'] as String? ?? weblink,
          name: body['name'] as String? ?? weblink,
          size: (body['size'] as num?)?.toInt(),
          isFolder: false,
          hash: body['hash'] as String?,
          provider: CloudProviderType.mailru,
          extra: <String, dynamic>{
            'weblink': body['weblink'] as String? ?? weblink
          },
        );
      });

  @override
  Future<Result<String>> getStreamUrl(
    CloudItem item, {
    String? password,
  }) =>
      guard(() async {
        final weblink =
            item.extra['weblink'] as String? ?? (item.isFolder ? '' : item.id);
        if (weblink.isEmpty) {
          throw const CloudException('Не найден weblink элемента');
        }
        final shardUrl = await _getWeblinkShard();
        // The shard answers 301 with the direct datacloudmail URL; following
        // the redirect would start the download, so we only read Location.
        final response = await _dio.get(
          '$shardUrl/$weblink',
          options: Options(
            headers: <String, dynamic>{
              'X-Requested-With': 'XMLHttpRequest',
              'Referer': '$_host/',
            },
            followRedirects: false,
          ),
        );
        final status = response.statusCode as int?;
        final location = response.headers?.value(HttpHeaders.locationHeader);
        if (location != null &&
            location.isNotEmpty &&
            (status == 301 ||
                status == 302 ||
                status == 307 ||
                status == 308)) {
          final resolved =
              response.realUri?.resolve(location) ?? Uri.parse(location);
          return resolved.toString();
        }
        throw CloudException(
          'Не удалось получить прямую ссылку cloud.mail.ru (HTTP $status)',
          statusCode: status,
        );
      });

  Future<String> _getWeblinkShard() async {
    final response = await _dio.get(
      '$_host/api/v2/dispatcher',
      queryParameters: <String, dynamic>{'api': 2},
    );
    final data = response.data;
    if (data is! Map) {
      throw const CloudException(
          'Не удалось получить dispatcher cloud.mail.ru');
    }
    final body = data['body'] is Map
        ? Map<String, dynamic>.from(data['body'] as Map)
        : Map<String, dynamic>.from(data);
    final shards = (body['weblink_get'] as List?) ?? const [];
    if (shards.isEmpty) {
      throw const CloudException('Dispatcher не вернул shard для скачивания');
    }
    final url =
        Map<String, dynamic>.from(shards.first as Map)['url'] as String?;
    if (url == null || url.isEmpty) {
      throw const CloudException('Dispatcher вернул пустой shard');
    }
    return url;
  }

  CloudItem _mapEntry(dynamic raw) {
    final entry = Map<String, dynamic>.from(raw as Map);
    final type = entry['type'] as String? ?? 'file';
    return CloudItem(
      id: entry['weblink'] as String? ?? entry['name'] as String? ?? '',
      name: entry['name'] as String? ?? '',
      size: (entry['size'] as num?)?.toInt(),
      isFolder: type == 'folder',
      hash: entry['hash'] as String?,
      provider: CloudProviderType.mailru,
      extra: <String, dynamic>{'weblink': entry['weblink'] as String? ?? ''},
    );
  }

  Map<String, dynamic> _ensureBody(
    int? status,
    dynamic data, {
    required bool passwordSupplied,
  }) {
    if (data is! Map) {
      throw CloudException('Некорректный ответ cloud.mail.ru',
          statusCode: status);
    }
    final envelopeStatus = (data['status'] as num?)?.toInt() ?? status;
    if (envelopeStatus != null &&
        !(envelopeStatus >= 200 && envelopeStatus < 300)) {
      throw statusToException(
        envelopeStatus,
        fallback: 'Ошибка cloud.mail.ru',
        passwordSupplied: passwordSupplied,
      );
    }
    final body = data['body'];
    if (body is! Map) {
      throw CloudException('Пустой ответ cloud.mail.ru',
          statusCode: envelopeStatus);
    }
    return Map<String, dynamic>.from(body);
  }
}
