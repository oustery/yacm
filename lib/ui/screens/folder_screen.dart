import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/local/links_store.dart';
import '../../domain/models/cloud_item.dart';
import '../state/providers.dart';
import '../widgets/file_card.dart';
import '../widgets/password_dialog.dart';

/// Folder listing screen: pagination (limit=100, offset), 24h cache,
/// password dialog for protected shares, gone-status handling.
class FolderScreen extends ConsumerStatefulWidget {
  const FolderScreen({super.key, required this.savedLink});

  final SavedLink savedLink;

  @override
  ConsumerState<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends ConsumerState<FolderScreen> {
  String _path = '/';
  bool _grid = false;
  bool _askingPassword = false;

  FolderKey get _key => FolderKey(link: widget.savedLink.url, path: _path);

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() async {
      final password =
          await ref.read(securePasswordsProvider).get(widget.savedLink.url);
      if (!mounted) {
        return;
      }
      ref
          .read(folderControllerProvider(_key).notifier)
          .load(refresh: true, newPassword: password);
    });
  }

  String _parentPath(String path) {
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.length <= 1) {
      return '/';
    }
    segments.removeLast();
    return '/${segments.join('/')}';
  }

  String _childPath(CloudItem item) {
    final extra = item.extra['path'];
    if (extra is String && extra.isNotEmpty && extra.startsWith('/')) {
      return extra;
    }
    return _path == '/' ? '/${item.name}' : '$_path/${item.name}';
  }

  void _onItemTap(CloudItem item) {
    final controller = ref.read(folderControllerProvider(_key).notifier);
    if (item.isFolder) {
      setState(() => _path = _childPath(item));
      return;
    }
    context.push(
      '/viewer',
      extra: ViewerArgs(
        item: item,
        link: widget.savedLink.url,
        providerType: controller.provider.type,
        password: controller.password,
      ),
    );
  }

  void _maybeAskPassword(FolderState state) {
    if (!state.needsPassword || _askingPassword) {
      return;
    }
    _askingPassword = true;
    showPasswordDialog(context).then((request) {
      _askingPassword = false;
      if (!mounted) {
        return;
      }
      if (request != null) {
        if (request.remember) {
          ref
              .read(securePasswordsProvider)
              .save(widget.savedLink.url, request.password);
        }
        ref
            .read(folderControllerProvider(_key).notifier)
            .load(refresh: true, newPassword: request.password);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(folderControllerProvider(_key));
    final controller = ref.watch(folderControllerProvider(_key).notifier);
    ref.listen<FolderState>(
      folderControllerProvider(_key),
      (previous, next) => _maybeAskPassword(next),
    );
    final pathLabel = _path == '/' ? '' : _path;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(widget.savedLink.title, overflow: TextOverflow.ellipsis),
            if (pathLabel.isNotEmpty)
              Text(
                pathLabel,
                style: Theme.of(context).textTheme.bodySmall,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            icon: Icon(
                _grid ? Icons.view_list_outlined : Icons.grid_view_outlined),
            onPressed: () => setState(() => _grid = !_grid),
          ),
        ],
        leading: _path == '/'
            ? BackButton(onPressed: () => context.pop())
            : IconButton(
                icon: const Icon(Icons.arrow_upward_outlined),
                tooltip: 'На уровень выше',
                onPressed: () => setState(() => _path = _parentPath(_path)),
              ),
      ),
      body: _buildBody(state, controller),
    );
  }

  Widget _buildBody(FolderState state, FolderController controller) {
    if (state.loading) {
      return _skeleton();
    }
    if (state.gone) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.cloud_off_outlined, size: 56),
            const SizedBox(height: 12),
            const Text('Шара недоступна или удалена'),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => controller.load(refresh: true),
              child: const Text('Повторить'),
            ),
          ],
        ),
      );
    }
    if (state.error != null && state.items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.error_outline, size: 56),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(state.error!, textAlign: TextAlign.center),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => controller.load(refresh: true),
              child: const Text('Повторить'),
            ),
          ],
        ),
      );
    }
    if (state.items.isEmpty) {
      return const Center(child: Text('Папка пуста'));
    }
    return RefreshIndicator(
      onRefresh: () => controller.load(refresh: true),
      child:
          _grid ? _gridList(state, controller) : _listBody(state, controller),
    );
  }

  Widget _listBody(FolderState state, FolderController controller) {
    final count = state.items.length + (controller.hasMore ? 1 : 0);
    return ListView.builder(
      itemCount: count,
      itemBuilder: (context, index) {
        if (index >= state.items.length) {
          return ListTile(
            title: Center(
              child: state.loadingMore
                  ? const CircularProgressIndicator(strokeWidth: 2)
                  : Text(
                      'Загрузить ещё (${state.items.length} из ${state.total})',
                    ),
            ),
            onTap: state.loadingMore ? null : () => controller.load(),
          );
        }
        final item = state.items[index];
        return FileCard(
          item: item,
          onTap: () => _onItemTap(item),
          onLongPress: () {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(item.name)),
            );
          },
        );
      },
    );
  }

  Widget _gridList(FolderState state, FolderController controller) {
    return GridView.builder(
      padding: const EdgeInsets.all(4),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        childAspectRatio: 1.0,
      ),
      itemCount: state.items.length,
      itemBuilder: (context, index) {
        final item = state.items[index];
        return FileCard(
          item: item,
          isGrid: true,
          onTap: () => _onItemTap(item),
        );
      },
    );
  }

  Widget _skeleton() {
    return ListView.builder(
      itemCount: 10,
      itemBuilder: (context, index) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Card(
          child: ListTile(
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                shape: BoxShape.circle,
              ),
            ),
            title: Container(
              height: 12,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
            ),
            subtitle: Container(
              height: 10,
              width: 60,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
            ),
          ),
        ),
      ),
    );
  }
}
