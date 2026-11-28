import 'package:hive_ce/hive.dart';

import '../providers/cloud_provider.dart';

/// 24-hour Hive cache of folder listings plus "gone" markers for dead shares
/// (HTTP 400/404/410): gone links are skipped without repeat requests until
/// the cache entry expires.
class ListingCache {
  ListingCache(this._box, {this.ttl = const Duration(hours: 24)});

  final Box<dynamic> _box;
  final Duration ttl;

  static const String _listingPrefix = 'listing:';
  static const String _gonePrefix = 'gone:';

  static String listingKey(String provider, String link, String path) =>
      '$provider|$link|$path';

  FolderListing? get(String key) {
    final entry = _box.get('$_listingPrefix$key');
    if (entry is! Map) {
      return null;
    }
    final storedAt = (entry['at'] as num?)?.toInt() ?? 0;
    final age = DateTime.now().millisecondsSinceEpoch - storedAt;
    if (age > ttl.inMilliseconds) {
      return null;
    }
    final listing = entry['listing'];
    if (listing is! Map) {
      return null;
    }
    try {
      return FolderListing.fromJson(
        Map<String, dynamic>.from(listing),
      );
    } on FormatException {
      return null;
    }
  }

  Future<void> put(String key, FolderListing listing) =>
      _box.put('$_listingPrefix$key', <String, dynamic>{
        'at': DateTime.now().millisecondsSinceEpoch,
        'listing': listing.toJson(),
      });

  bool isGone(String key) {
    final entry = _box.get('$_gonePrefix$key');
    if (entry is! Map) {
      return false;
    }
    final storedAt = (entry['at'] as num?)?.toInt() ?? 0;
    final age = DateTime.now().millisecondsSinceEpoch - storedAt;
    return age <= ttl.inMilliseconds;
  }

  Future<void> markGone(String key) =>
      _box.put('$_gonePrefix$key', <String, dynamic>{
        'at': DateTime.now().millisecondsSinceEpoch,
      });

  Future<void> invalidate(String key) async {
    await _box.delete('$_listingPrefix$key');
    await _box.delete('$_gonePrefix$key');
  }
}
