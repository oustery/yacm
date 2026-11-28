import 'package:hive_ce/hive.dart';

import '../../core/link_classifier.dart';

/// A user-saved public link.
class SavedLink {
  const SavedLink({
    required this.url,
    required this.title,
    required this.provider,
    required this.createdAt,
  });

  final String url;
  final String title;
  final CloudProviderType provider;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'url': url,
        'title': title,
        'provider': provider.name,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  factory SavedLink.fromJson(Map<String, dynamic> json) => SavedLink(
        url: json['url'] as String? ?? '',
        title: json['title'] as String? ?? json['url'] as String? ?? '',
        provider: CloudProviderType.values.firstWhere(
          (p) => p.name == json['provider'],
          orElse: () => CloudProviderType.mega,
        ),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (json['createdAt'] as num?)?.toInt() ?? 0,
        ),
      );

  SavedLink copyWith({String? title}) => SavedLink(
        url: url,
        title: title ?? this.title,
        provider: provider,
        createdAt: createdAt,
      );
}

/// Hive-backed local store of saved links. No sync, no accounts — links live
/// only on the device.
class LinksStore {
  LinksStore(this._box);

  final Box<dynamic> _box;

  List<SavedLink> all() {
    final result = <SavedLink>[];
    for (final value in _box.values) {
      if (value is Map) {
        try {
          result.add(SavedLink.fromJson(Map<String, dynamic>.from(value)));
        } on FormatException {
          continue;
        }
      }
    }
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  SavedLink? find(String url) {
    final value = _box.get(url);
    if (value is! Map) {
      return null;
    }
    try {
      return SavedLink.fromJson(Map<String, dynamic>.from(value));
    } on FormatException {
      return null;
    }
  }

  Future<void> add(SavedLink link) => _box.put(link.url, link.toJson());

  Future<void> rename(String url, String title) async {
    final existing = find(url);
    if (existing != null) {
      await _box.put(url, existing.copyWith(title: title).toJson());
    }
  }

  Future<void> remove(String url) => _box.delete(url);
}
