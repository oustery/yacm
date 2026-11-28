import '../../core/link_classifier.dart';

/// A single entry of a cloud folder / share.
class CloudItem {
  const CloudItem({
    required this.id,
    required this.name,
    required this.provider,
    this.size,
    this.mime,
    this.isFolder = false,
    this.thumbUrl,
    this.streamUrl,
    this.hash,
    this.extra = const <String, dynamic>{},
  });

  /// Provider-specific stable id: yandex — resource path, mail.ru — weblink,
  /// mega — node handle.
  final String id;
  final String name;
  final int? size;
  final String? mime;
  final bool isFolder;

  /// Tokenless thumbnail URL (yandex/mail.ru); mega uses none.
  final String? thumbUrl;

  /// Tokenless direct URL usable by a player/image loader, when known upfront.
  final String? streamUrl;

  /// Provider content hash (mail.ru md5, yandex md5), when present.
  final String? hash;
  final CloudProviderType provider;

  /// Provider-specific extras that survive JSON round-trips:
  /// yandex — {path, publicKey}; mail.ru — {weblink};
  /// mega — {key32 (b64url), handle, folderHandle}.
  final Map<String, dynamic> extra;

  String get ext {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  static const Set<String> _videoExtensions = {
    'avi',
    'mkv',
    'mp4',
    'm4v',
    'webm',
    'mov',
    'mpeg',
    'mpg',
    'wmv',
    'flv',
    '3gp',
    'ts',
    'm3u8',
  };
  static const Set<String> _imageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'heic',
  };

  bool get isVideo {
    if (mime?.startsWith('video/') ?? false) {
      return true;
    }
    return _videoExtensions.contains(ext);
  }

  bool get isImage {
    if (mime?.startsWith('image/') ?? false) {
      return true;
    }
    return _imageExtensions.contains(ext);
  }

  /// Extensions served by flutter_vlc_player instead of video_player.
  static const Set<String> vlcExtensions = {
    'avi',
    'mkv',
    'mpg',
    'mpeg',
    'wmv',
    'flv',
    '3gp',
  };

  bool get needsVlc => !isFolder && vlcExtensions.contains(ext);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'size': size,
        'mime': mime,
        'isFolder': isFolder,
        'thumbUrl': thumbUrl,
        'streamUrl': streamUrl,
        'hash': hash,
        'provider': provider.name,
        'extra': extra,
      };

  factory CloudItem.fromJson(Map<String, dynamic> json) => CloudItem(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        size: (json['size'] as num?)?.toInt(),
        mime: json['mime'] as String?,
        isFolder: json['isFolder'] as bool? ?? false,
        thumbUrl: json['thumbUrl'] as String?,
        streamUrl: json['streamUrl'] as String?,
        hash: json['hash'] as String?,
        provider: CloudProviderType.values.firstWhere(
          (p) => p.name == json['provider'],
          orElse: () => CloudProviderType.mega,
        ),
        extra: json['extra'] is Map
            ? Map<String, dynamic>.from(json['extra'] as Map)
            : const <String, dynamic>{},
      );
}
