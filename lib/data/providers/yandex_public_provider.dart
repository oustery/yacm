import '../../core/link_classifier.dart';
import '../../core/result.dart';
import '../../domain/models/cloud_item.dart';
import 'cloud_provider.dart';

/// Yandex Disk public resources via cloud-api.yandex.net/v1/disk/public/* —
/// tokenless (no Authorization header), exactly like the anonymous web client.
class YandexPublicProvider extends CloudProvider {
  YandexPublicProvider(this._dio);

  final dynamic _dio;

  static const String _base = 'https://cloud-api.yandex.net/v1/disk/public';

  @override
  CloudProviderType get type => CloudProviderType.yandex;

  @override
  Future<Result<FolderListing>> listFolder(
    String link, {
    String? password,
    String? path = '/',
    int offset = 0,
    int limit = 100,
  }) =>
      guard(() async {
        if (password != null && password.isNotEmpty) {
          throw const CloudException(
            'Запароленные шары Яндекс.Диска недоступны через публичный API '
            '(нужна браузерная сессия с cookies)',
            statusCode: 403,
          );
        }
        final response = await _dio.get(
          '$_base/resources',
          queryParameters: <String, dynamic>{
            'public_key': link,
            'limit': limit,
            'offset': offset,
            if (path != null && path != '/' && path.isNotEmpty) 'path': path,
          },
        );
        _ensureOk(response.statusCode);
        final data = _asMap(response.data);
        final embedded = _asMap(data['_embedded']);
        final items =
            ((embedded['items'] as List?) ?? const []).map(_mapItem).toList();
        return FolderListing(
          items: items,
          total: (embedded['total'] as num?)?.toInt() ?? items.length,
          offset: (embedded['offset'] as num?)?.toInt() ?? offset,
          path: embedded['path'] as String? ?? path ?? '/',
          linkPath: path,
        );
      });

  @override
  Future<Result<CloudItem>> resolveItem(
    String link, {
    String? password,
  }) =>
      guard(() async {
        final response = await _dio.get(
          '$_base/resources',
          queryParameters: <String, dynamic>{'public_key': link},
        );
        _ensureOk(response.statusCode);
        return _mapItem(_asMap(response.data));
      });

  @override
  Future<Result<String>> getStreamUrl(
    CloudItem item, {
    String? password,
  }) =>
      guard(() async {
        final direct = item.streamUrl;
        if (direct != null && direct.isNotEmpty) {
          return direct;
        }
        final publicKey = item.extra['publicKey'] as String? ?? '';
        final path = item.extra['path'] as String? ?? '';
        final response = await _dio.get(
          '$_base/resources/download',
          queryParameters: <String, dynamic>{
            if (publicKey.isNotEmpty) 'public_key': publicKey,
            if (path.isNotEmpty && path != '/') 'path': path,
          },
        );
        _ensureOk(response.statusCode);
        final href = _asMap(response.data)['href'] as String?;
        if (href == null || href.isEmpty) {
          throw const CloudException('Яндекс не вернул ссылку на скачивание');
        }
        return href;
      });

  CloudItem _mapItem(dynamic raw) {
    final item = _asMap(raw);
    final type = item['type'] as String? ?? 'file';
    final isFolder = type == 'dir';
    return CloudItem(
      id: item['path'] as String? ?? item['name'] as String? ?? '',
      name: item['name'] as String? ?? '',
      size: (item['size'] as num?)?.toInt(),
      mime: item['mime_type'] as String?,
      isFolder: isFolder,
      thumbUrl: item['preview'] as String?,
      streamUrl: item['file'] as String?,
      hash: item['md5'] as String?,
      provider: CloudProviderType.yandex,
      extra: <String, dynamic>{
        'path': item['path'] as String? ?? '',
        'publicKey': item['public_key'] as String? ?? '',
      },
    );
  }

  Map<String, dynamic> _asMap(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  void _ensureOk(int? status) {
    if (status == null || (status >= 200 && status < 300)) {
      return;
    }
    throw statusToException(status, fallback: 'Ошибка Яндекс.Диска');
  }
}
