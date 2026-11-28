import 'dart:async';

import '../../core/link_classifier.dart';
import '../../core/result.dart';
import '../../domain/models/cloud_item.dart';

/// One page of a folder listing.
class FolderListing {
  const FolderListing({
    required this.items,
    required this.total,
    required this.offset,
    this.path = '/',
    this.linkPath,
  });

  final List<CloudItem> items;
  final int total;
  final int offset;
  final String path;

  /// Sub-path inside the share this listing refers to.
  final String? linkPath;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'items': items.map((item) => item.toJson()).toList(),
        'total': total,
        'offset': offset,
        'path': path,
        'linkPath': linkPath,
      };

  factory FolderListing.fromJson(Map<String, dynamic> json) => FolderListing(
        items: ((json['items'] as List?) ?? const [])
            .map(
              (item) =>
                  CloudItem.fromJson(Map<String, dynamic>.from(item as Map)),
            )
            .toList(),
        total: (json['total'] as num?)?.toInt() ?? 0,
        offset: (json['offset'] as num?)?.toInt() ?? 0,
        path: json['path'] as String? ?? '/',
        linkPath: json['linkPath'] as String?,
      );
}

/// Provider-side error carrying HTTP/API semantics to the UI layer.
class CloudException implements Exception {
  const CloudException(
    this.message, {
    this.statusCode,
    this.gone = false,
    this.needsPassword = false,
  });

  final String message;
  final int? statusCode;
  final bool gone;
  final bool needsPassword;

  @override
  String toString() => message;
}

/// Wraps a provider action, converting thrown [CloudException]s (and anything
/// else) into a [Failure] so callers never deal with exceptions.
Future<Result<T>> guard<T>(Future<T> Function() action) async {
  try {
    return Success(await action());
  } on CloudException catch (error) {
    return Failure(
      error.message,
      statusCode: error.statusCode,
      gone: error.gone,
      needsPassword: error.needsPassword,
      cause: error,
    );
  } catch (error) {
    return Failure('Ошибка сети: $error', cause: error);
  }
}

/// Maps a provider HTTP status into [CloudException] semantics shared by the
/// yandex and mail.ru implementations.
CloudException statusToException(
  int? status, {
  String? fallback,
  bool passwordSupplied = false,
}) {
  if (status == 400 || status == 404 || status == 410) {
    return CloudException(
      'Ресурс недоступен (HTTP $status)',
      statusCode: status,
      gone: true,
    );
  }
  if (status == 401 || status == 403) {
    return CloudException(
      'Доступ ограничен или требуется пароль',
      statusCode: status,
      needsPassword: !passwordSupplied,
    );
  }
  return CloudException(
    fallback ?? 'Неожиданный ответ сервера (HTTP $status)',
    statusCode: status,
  );
}

/// Public-link cloud provider. All implementations are tokenless: they imitate
/// the browser client of each service (UA / cookies / referer / dispatcher).
abstract class CloudProvider {
  CloudProviderType get type;

  /// Lists a folder page. [path] selects a subfolder inside the share
  /// (yandex: resource path; mail.ru: appended to weblink; mega: resolved by
  /// decrypted folder names from the share root).
  Future<Result<FolderListing>> listFolder(
    String link, {
    String? password,
    String? path = '/',
    int offset = 0,
    int limit = 100,
  });

  /// Resolves a share link (file or folder root) to metadata.
  Future<Result<CloudItem>> resolveItem(String link, {String? password});

  /// Direct, tokenless URL for streaming the item's bytes.
  Future<Result<String>> getStreamUrl(CloudItem item, {String? password});

  /// Thumbnail URL for the item, when the provider offers one.
  Future<Result<String?>> getThumbnail(CloudItem item) async =>
      Success(item.thumbUrl);
}
