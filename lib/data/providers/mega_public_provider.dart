import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/link_classifier.dart';
import '../../core/mega_crypto.dart';
import '../../core/result.dart';
import '../../domain/models/cloud_item.dart';
import 'cloud_provider.dart';

/// MEGA public links via g.api.mega.co.nz/cs JSON-RPC: `a:f` for folders,
/// `a:g` for files. Keys and names are decrypted locally (AES-128-ECB/CBC);
/// password-protected `#P!` links are decrypted on-device via
/// PBKDF2-HMAC-SHA512 — the password is never sent anywhere.
class MegaPublicProvider extends CloudProvider {
  MegaPublicProvider(this._dio, {math.Random? random})
      : _random = random ?? math.Random();

  final dynamic _dio;
  final math.Random _random;

  int _seq = 0;
  static const String _apiBase = 'https://g.api.mega.co.nz/cs';

  @override
  CloudProviderType get type => CloudProviderType.mega;

  /// Parses new (`/folder/H#K`, `/file/H#K`), legacy (`#F!H!K`, `#!H!K`) and
  /// password (`#P!<blob>`) link forms.
  static MegaLinkInfo? parseLink(String url) {
    final uri = LinkClassifier.normalize(url);
    if (uri == null) {
      return null;
    }
    final path = uri.path;
    final fragment = Uri.decodeComponent(uri.fragment);
    if (fragment.startsWith('P!')) {
      try {
        return MegaLinkInfo(
          isFolder: true,
          handle: '',
          requiresPassword: true,
          passwordBlob: megaBase64Decode(fragment.substring(2)),
        );
      } on FormatException {
        return null;
      }
    }
    final match = RegExp(r'^/(folder|file)/([^/#?]+)$').firstMatch(path);
    if (match != null) {
      final isFolder = match.group(1) == 'folder';
      return MegaLinkInfo(
        isFolder: isFolder,
        handle: match.group(2)!,
        key32: _decodeKey(fragment),
      );
    }
    if (fragment.startsWith('F!')) {
      final parts = fragment.split('!');
      if (parts.length >= 3 && parts[1].isNotEmpty) {
        return MegaLinkInfo(
          isFolder: true,
          handle: parts[1],
          key32: _decodeKey(parts[2]),
        );
      }
      return null;
    }
    if (fragment.startsWith('!')) {
      final parts = fragment.split('!');
      if (parts.length >= 3 && parts[1].isNotEmpty) {
        return MegaLinkInfo(
          isFolder: false,
          handle: parts[1],
          key32: _decodeKey(parts[2]),
        );
      }
      return null;
    }
    return null;
  }

  static Uint8List? _decodeKey(String value) {
    if (value.isEmpty) {
      return null;
    }
    try {
      return megaBase64Decode(value);
    } on FormatException {
      return null;
    }
  }

  Future<dynamic> _api(
    List<Map<String, dynamic>> payload, {
    String? publicHandle,
  }) async {
    _seq += 1 + _random.nextInt(3);
    final uri = Uri.parse(_apiBase).replace(
      queryParameters: <String, String>{
        'id': '$_seq',
        if (publicHandle != null && publicHandle.isNotEmpty) 'n': publicHandle,
      },
    );
    final response = await _dio.postUri(
      uri,
      data: payload,
      options: Options(
        headers: <String, dynamic>{
          'Content-Type': 'application/json',
          'Referer': 'https://mega.nz/',
        },
      ),
    );
    final data = response.data;
    if (data is List && data.isNotEmpty) {
      final result = data.first;
      if (result is num && result < 0) {
        throw _apiError(result.toInt());
      }
      return result;
    }
    throw const CloudException('Некорректный ответ MEGA API');
  }

  CloudException _apiError(int code) {
    switch (code) {
      case -2:
        return const CloudException('Некорректный запрос MEGA (EARGS)',
            statusCode: 400, gone: true);
      case -3:
        return const CloudException('Повторите запрос (EAGAIN)',
            statusCode: 503);
      case -4:
        return const CloudException(
            'Слишком частые запросы к MEGA (ERATELIMIT)',
            statusCode: 429);
      case -9:
        return const CloudException('Ресурс недоступен (ENOENT)',
            statusCode: 404, gone: true);
      case -11:
        return const CloudException('Доступ запрещён (EACCESS)',
            statusCode: 403, needsPassword: true);
      case -13:
        return const CloudException('Некорректный ключ (EKEY)',
            statusCode: 400);
      case -14:
        return const CloudException('Ссылка больше не существует (ECANCELED)',
            statusCode: 410, gone: true);
      default:
        return CloudException('Ошибка MEGA ($code)', statusCode: 400);
    }
  }

  Future<_Link> _resolveLink(String link, String? password) async {
    var info = parseLink(link);
    if (info == null) {
      throw const CloudException('Некорректная ссылка MEGA',
          statusCode: 400, gone: true);
    }
    if (info.requiresPassword) {
      if (password == null || password.isEmpty) {
        throw const CloudException('Требуется пароль',
            statusCode: 401, needsPassword: true);
      }
      try {
        final blob =
            await decryptMegaPasswordLink(info.passwordBlob!, password);
        info = MegaLinkInfo(
          isFolder: blob.isFolder,
          handle: megaBase64Encode(blob.handle),
          key32: blob.key,
        );
      } on MegaPasswordException {
        throw const CloudException('Неверный пароль шара',
            statusCode: 403, needsPassword: true);
      }
    }
    final key = info.key32;
    if (key == null || key.isEmpty) {
      throw const CloudException('В ссылке нет ключа', statusCode: 400);
    }
    if (!info.isFolder && key.length != 32) {
      throw const CloudException('Ключ файла некорректен', statusCode: 400);
    }
    return _Link(info, key);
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
        final resolved = await _resolveLink(link, password);
        final folderKey = resolved.isFolder
            ? megaAesKey(resolved.key)
            : unmergeFileKey(resolved.key);
        final result = await _api(
          <Map<String, dynamic>>[
            {'a': 'f', 'c': 1, 'r': 1}
          ],
          publicHandle: resolved.handle,
        );
        final nodes = (result is Map ? result['f'] : null) as List? ?? const [];
        final parsed = _parseNodes(nodes, folderKey);
        final root = _findRootHandle(nodes, parsed);
        final children = _resolvePath(parsed, root, path ?? '/');
        return FolderListing(
          items: children.skip(offset).take(limit).toList(),
          total: children.length,
          offset: offset,
          linkPath: path,
        );
      });

  @override
  Future<Result<CloudItem>> resolveItem(
    String link, {
    String? password,
  }) =>
      guard(() async {
        final resolved = await _resolveLink(link, password);
        if (resolved.isFolder) {
          return CloudItem(
            id: resolved.handle,
            name: 'MEGA',
            isFolder: true,
            provider: CloudProviderType.mega,
            extra: <String, dynamic>{
              'key32': megaBase64Encode(resolved.key),
              'folderHandle': resolved.handle,
            },
          );
        }
        final result = await _api(
          <Map<String, dynamic>>[
            {'a': 'g', 'p': resolved.handle}
          ],
        );
        if (result is! Map) {
          throw const CloudException('Некорректный ответ MEGA API');
        }
        final body = Map<String, dynamic>.from(result);
        final aesKey = unmergeFileKey(resolved.key);
        final attrs = body['at'] is String
            ? decryptAttributes(aesKey, body['at'] as String)
            : const <String, dynamic>{};
        return CloudItem(
          id: resolved.handle,
          name: attrs['n'] as String? ?? resolved.handle,
          size: (body['s'] as num?)?.toInt(),
          provider: CloudProviderType.mega,
          extra: <String, dynamic>{
            'key32': megaBase64Encode(resolved.key),
            'handle': resolved.handle,
          },
        );
      });

  @override
  Future<Result<String>> getStreamUrl(
    CloudItem item, {
    String? password,
  }) =>
      guard(() async {
        final handle = item.extra['handle'] as String? ?? item.id;
        final folderHandle = item.extra['folderHandle'] as String?;
        final result = await _api(
          <Map<String, dynamic>>[
            <String, dynamic>{'a': 'g', 'g': 1, 'ssl': 2, 'p': handle},
          ],
          publicHandle: (folderHandle != null && folderHandle.isNotEmpty)
              ? folderHandle
              : null,
        );
        final url = result is Map ? result['g'] as String? : null;
        if (url == null || url.isEmpty) {
          throw const CloudException('MEGA не вернула временную ссылку');
        }
        return url;
      });

  List<_MegaNode> _parseNodes(List<dynamic> rawNodes, Uint8List folderKey) {
    final nodes = <_MegaNode>[];
    for (final raw in rawNodes) {
      if (raw is! Map) {
        continue;
      }
      final node = Map<String, dynamic>.from(raw);
      final handle = node['h'] as String? ?? '';
      if (handle.isEmpty) {
        continue;
      }
      final keyOwner = (node['k'] as String? ?? '').split(':').first;
      final key32 = _decryptNodeKey(node['k'] as String? ?? '', folderKey);
      if (key32 == null) {
        continue;
      }
      final attrBlob = node['a'] as String?;
      var name = handle;
      if (attrBlob != null && attrBlob.isNotEmpty) {
        final attrs = decryptAttributes(megaAesKey(key32), attrBlob);
        final decryptedName = attrs['n'] as String?;
        if (decryptedName != null && decryptedName.isNotEmpty) {
          name = decryptedName;
        }
      }
      nodes.add(_MegaNode(
        handle: handle,
        parent: node['p'] as String? ?? '',
        isFolder: (node['t'] as num?)?.toInt() == 1,
        size: (node['s'] as num?)?.toInt(),
        key32: key32,
        keyOwner: keyOwner,
        name: name,
      ));
    }
    return nodes;
  }

  Uint8List? _decryptNodeKey(String kField, Uint8List folderKey) {
    if (kField.isEmpty) {
      return null;
    }
    for (final alternative in kField.split('/')) {
      final parts = alternative.split(':');
      final encoded = parts.isEmpty ? alternative : parts.last;
      try {
        final encrypted = megaBase64Decode(encoded);
        if (encrypted.isEmpty || encrypted.length % 16 != 0) {
          continue;
        }
        return aesEcbDecrypt(folderKey, encrypted);
      } on FormatException {
        continue;
      }
    }
    return null;
  }

  String _findRootHandle(List<dynamic> rawNodes, List<_MegaNode> nodes) {
    for (final node in nodes) {
      if (node.keyOwner == node.handle) {
        return node.handle;
      }
    }
    if (nodes.isNotEmpty) {
      return nodes.first.handle;
    }
    throw const CloudException('MEGA вернула пустую папку');
  }

  List<CloudItem> _resolvePath(
    List<_MegaNode> nodes,
    String rootHandle,
    String path,
  ) {
    final segments =
        path.split('/').where((segment) => segment.isNotEmpty).toList();
    var current = rootHandle;
    for (final segment in segments) {
      final matches = nodes
          .where((node) => node.parent == current && node.isFolder)
          .where((node) => node.name == segment);
      if (matches.isEmpty) {
        throw CloudException('Папка не найдена: $segment',
            statusCode: 404, gone: true);
      }
      current = matches.first.handle;
    }
    return nodes
        .where((node) => node.parent == current)
        .map(
          (node) => CloudItem(
            id: node.handle,
            name: node.name,
            size: node.isFolder ? null : node.size,
            isFolder: node.isFolder,
            provider: CloudProviderType.mega,
            extra: <String, dynamic>{
              'key32': megaBase64Encode(node.key32),
              'handle': node.handle,
              'folderHandle': rootHandle,
            },
          ),
        )
        .toList();
  }
}

class MegaLinkInfo {
  const MegaLinkInfo({
    required this.isFolder,
    required this.handle,
    this.key32,
    this.requiresPassword = false,
    this.passwordBlob,
  });

  final bool isFolder;
  final String handle;
  final Uint8List? key32;
  final bool requiresPassword;
  final Uint8List? passwordBlob;
}

class _Link {
  const _Link(this.info, this.key);

  final MegaLinkInfo info;
  final Uint8List key;

  bool get isFolder => info.isFolder;
  String get handle => info.handle;
}

class _MegaNode {
  const _MegaNode({
    required this.handle,
    required this.parent,
    required this.isFolder,
    required this.size,
    required this.key32,
    required this.keyOwner,
    required this.name,
  });

  final String handle;
  final String parent;
  final bool isFolder;
  final int? size;
  final Uint8List key32;
  final String keyOwner;
  final String name;
}
