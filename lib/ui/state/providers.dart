import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/link_classifier.dart';
import '../../core/public_session.dart';
import '../../data/local/links_store.dart';
import '../../data/local/listing_cache.dart';
import '../../data/local/secure_passwords.dart';
import '../../data/providers/cloud_provider.dart';
import '../../data/providers/mega_public_provider.dart';
import '../../data/providers/mailru_public_provider.dart';
import '../../data/providers/yandex_public_provider.dart';
import '../../domain/models/cloud_item.dart';

final sessionProvider = Provider<PublicSession>((ref) => PublicSession());

final cloudProvidersProvider =
    Provider<Map<CloudProviderType, CloudProvider>>((ref) {
  final session = ref.watch(sessionProvider);
  return <CloudProviderType, CloudProvider>{
    CloudProviderType.yandex: YandexPublicProvider(session.dio),
    CloudProviderType.mailru: MailruPublicProvider(session.dio),
    CloudProviderType.mega: MegaPublicProvider(session.dio),
  };
});

final linksStoreProvider = Provider<LinksStore>(
  (ref) => throw UnimplementedError('override linksStoreProvider'),
);

final listingCacheProvider = Provider<ListingCache>(
  (ref) => throw UnimplementedError('override listingCacheProvider'),
);

final securePasswordsProvider = Provider<SecurePasswords>(
  (ref) => throw UnimplementedError('override securePasswordsProvider'),
);

final themeModeProvider = StateProvider<ThemeMode>(
  (ref) => ThemeMode.system,
);

// ---------------------------------------------------------------------------
// Saved links
// ---------------------------------------------------------------------------

class LinksState {
  const LinksState({this.links = const <SavedLink>[], this.busy = false});

  final List<SavedLink> links;
  final bool busy;

  LinksState copyWith({List<SavedLink>? links, bool? busy}) => LinksState(
        links: links ?? this.links,
        busy: busy ?? this.busy,
      );
}

class LinksController extends StateNotifier<LinksState> {
  LinksController(this._store) : super(const LinksState()) {
    _reload();
  }

  final LinksStore _store;

  void _reload() {
    state = state.copyWith(links: _store.all());
  }

  String? validate(String url) => LinkClassifier.validationError(url);

  Future<void> add(String url, {String? title}) async {
    final type = LinkClassifier.classify(url);
    if (type == null) {
      return;
    }
    final uri = LinkClassifier.normalize(url)!;
    final normalized = uri.toString();
    if (_store.find(normalized) != null) {
      return;
    }
    var name = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
    if (type == CloudProviderType.mega && name.isEmpty) {
      name = uri.fragment;
    }
    final effectiveTitle = (title == null || title.trim().isEmpty)
        ? Uri.decodeComponent(name.isEmpty ? normalized : name)
        : title.trim();
    await _store.add(
      SavedLink(
        url: normalized,
        title: effectiveTitle,
        provider: type,
        createdAt: DateTime.now(),
      ),
    );
    _reload();
  }

  Future<void> rename(String url, String title) async {
    await _store.rename(url, title);
    _reload();
  }

  Future<void> remove(String url) async {
    await _store.remove(url);
    _reload();
  }
}

final linksControllerProvider =
    StateNotifierProvider<LinksController, LinksState>(
  (ref) => LinksController(ref.watch(linksStoreProvider)),
);

// ---------------------------------------------------------------------------
// Folder browsing (24h cache + gone registry + password retry)
// ---------------------------------------------------------------------------

class FolderKey {
  const FolderKey({required this.link, required this.path});

  final String link;
  final String path;

  @override
  bool operator ==(Object other) =>
      other is FolderKey && other.link == link && other.path == path;

  @override
  int get hashCode => Object.hash(link, path);
}

class FolderState {
  const FolderState({
    this.items = const <CloudItem>[],
    this.total = 0,
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.gone = false,
    this.needsPassword = false,
  });

  final List<CloudItem> items;
  final int total;
  final bool loading;
  final bool loadingMore;
  final String? error;
  final bool gone;
  final bool needsPassword;

  FolderState copyWith({
    List<CloudItem>? items,
    int? total,
    bool? loading,
    bool? loadingMore,
    String? error,
    bool clearError = false,
    bool? gone,
    bool? needsPassword,
  }) =>
      FolderState(
        items: items ?? this.items,
        total: total ?? this.total,
        loading: loading ?? this.loading,
        loadingMore: loadingMore ?? this.loadingMore,
        error: clearError ? null : (error ?? this.error),
        gone: gone ?? this.gone,
        needsPassword: needsPassword ?? this.needsPassword,
      );
}

class FolderController extends StateNotifier<FolderState> {
  FolderController({
    required this.provider,
    required this.cache,
    required this.key,
    this.password,
  }) : super(const FolderState()) {
    load(refresh: true);
  }

  final CloudProvider provider;
  final ListingCache cache;
  final FolderKey key;
  String? password;

  String get _cacheKey =>
      ListingCache.listingKey(provider.type.name, key.link, key.path);

  bool get hasMore => state.items.length < state.total && !state.loadingMore;

  Future<void> load({bool refresh = false, String? newPassword}) async {
    if (newPassword != null && newPassword.isNotEmpty) {
      password = newPassword;
    }
    state = refresh
        ? state.copyWith(
            loading: true, clearError: true, gone: false, needsPassword: false)
        : state.copyWith(loadingMore: true);

    if (cache.isGone(_cacheKey)) {
      state = state.copyWith(loading: false, loadingMore: false, gone: true);
      return;
    }
    if (!refresh && state.items.isEmpty) {
      final cached = cache.get(_cacheKey);
      if (cached != null) {
        state = state.copyWith(
          items: cached.items,
          total: cached.total,
          loading: false,
          loadingMore: false,
        );
        return;
      }
    }

    final offset = refresh ? 0 : state.items.length;
    final result = await provider.listFolder(
      key.link,
      password: password,
      path: key.path,
      offset: offset,
      limit: 100,
    );
    await result.when(
      success: (listing) async {
        if (refresh) {
          await cache.invalidate(_cacheKey);
        }
        await cache.put(_cacheKey, listing);
        final items = refresh
            ? listing.items
            : <CloudItem>[...state.items, ...listing.items];
        state = state.copyWith(
          items: items,
          total: listing.total,
          loading: false,
          loadingMore: false,
          clearError: true,
        );
      },
      failure: (failure) async {
        if (failure.gone) {
          await cache.markGone(_cacheKey);
        }
        state = state.copyWith(
          loading: false,
          loadingMore: false,
          error: failure.message,
          gone: failure.gone,
          needsPassword: failure.needsPassword,
        );
      },
    );
  }
}

final folderControllerProvider =
    StateNotifierProvider.family<FolderController, FolderState, FolderKey>(
  (ref, key) {
    final providers = ref.watch(cloudProvidersProvider);
    final type = LinkClassifier.classify(key.link) ?? CloudProviderType.mega;
    return FolderController(
      provider: providers[type]!,
      cache: ref.watch(listingCacheProvider),
      key: key,
    );
  },
);

// ---------------------------------------------------------------------------
// Viewer: stream URL resolution (incl. MEGA local proxy)
// ---------------------------------------------------------------------------

/// Arguments passed to the viewer screen.
class ViewerArgs {
  const ViewerArgs({
    required this.item,
    required this.link,
    required this.providerType,
    this.password,
  });

  final CloudItem item;
  final String link;
  final CloudProviderType providerType;
  final String? password;
}
