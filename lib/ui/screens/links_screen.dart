import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/link_classifier.dart';
import '../../data/local/links_store.dart';
import '../state/providers.dart';

/// Home screen: saved public links (local Hive store only).
class LinksScreen extends ConsumerStatefulWidget {
  const LinksScreen({super.key, this.onOpenLink});

  final void Function(BuildContext context, SavedLink link)? onOpenLink;

  @override
  ConsumerState<LinksScreen> createState() => _LinksScreenState();
}

class _LinksScreenState extends ConsumerState<LinksScreen> {
  bool _grid = false;

  void _open(SavedLink link) {
    if (widget.onOpenLink != null) {
      widget.onOpenLink!(context, link);
    } else {
      context.push('/folder', extra: link);
    }
  }

  Future<void> _showAddDialog() async {
    final urlController = TextEditingController();
    final titleController = TextEditingController();
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text('Новая ссылка'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TextField(
                    controller: urlController,
                    autofocus: true,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: 'Публичная ссылка',
                      hintText: 'mega.nz / disk.yandex.ru / cloud.mail.ru',
                      errorText: error,
                    ),
                  ),
                  TextField(
                    controller: titleController,
                    decoration: const InputDecoration(
                      labelText: 'Название (необязательно)',
                    ),
                  ),
                ],
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Отмена'),
                ),
                FilledButton(
                  onPressed: () {
                    final validation =
                        ref.read(linksControllerProvider.notifier).validate(
                              urlController.text,
                            );
                    setDialogState(() => error = validation);
                    if (validation == null) {
                      Navigator.of(dialogContext).pop(true);
                    }
                  },
                  child: const Text('Добавить'),
                ),
              ],
            );
          },
        );
      },
    );
    if (saved == true && mounted) {
      await ref
          .read(linksControllerProvider.notifier)
          .add(urlController.text, title: titleController.text);
    }
  }

  Future<void> _confirmRemove(SavedLink link) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Удалить ссылку?'),
        content: Text(link.title),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(linksControllerProvider.notifier).remove(link.url);
    }
  }

  Future<void> _rename(SavedLink link) async {
    final controller = TextEditingController(text: link.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Переименовать'),
        content: TextField(controller: controller, autofocus: true),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (newTitle != null && newTitle.isNotEmpty && mounted) {
      await ref
          .read(linksControllerProvider.notifier)
          .rename(link.url, newTitle);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(linksControllerProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('YACM'),
        actions: <Widget>[
          IconButton(
            icon: Icon(
                _grid ? Icons.view_list_outlined : Icons.grid_view_outlined),
            tooltip: _grid ? 'Списком' : 'Плиткой',
            onPressed: () => setState(() => _grid = !_grid),
          ),
        ],
      ),
      body: state.links.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.cloud_queue_outlined,
                      size: 64, color: Theme.of(context).colorScheme.outline),
                  const SizedBox(height: 12),
                  const Text('Пока нет сохранённых ссылок'),
                  const SizedBox(height: 4),
                  const Text(
                    'Добавьте публичную ссылку\nmail.ru, Яндекс.Диска или mega.nz',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(linksControllerProvider);
              },
              child: _grid
                  ? GridView.builder(
                      padding: const EdgeInsets.all(4),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                        childAspectRatio: 1.1,
                      ),
                      itemCount: state.links.length,
                      itemBuilder: (context, index) =>
                          _linkGridItem(state.links[index]),
                    )
                  : ListView.builder(
                      itemCount: state.links.length,
                      itemBuilder: (context, index) =>
                          _linkTile(state.links[index]),
                    ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddDialog,
        icon: const Icon(Icons.add_link),
        label: const Text('Ссылка'),
      ),
    );
  }

  Widget _linkTile(SavedLink link) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: ListTile(
        leading: Icon(_providerIcon(link)),
        title: Text(link.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          link.url,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'rename') {
              _rename(link);
            } else if (value == 'delete') {
              _confirmRemove(link);
            } else if (value == 'open') {
              _open(link);
            }
          },
          itemBuilder: (_) => const <PopupMenuEntry<String>>[
            PopupMenuItem<String>(value: 'open', child: Text('Открыть')),
            PopupMenuItem<String>(
                value: 'rename', child: Text('Переименовать')),
            PopupMenuItem<String>(value: 'delete', child: Text('Удалить')),
          ],
        ),
        onTap: () => _open(link),
        onLongPress: () => _rename(link),
      ),
    );
  }

  Widget _linkGridItem(SavedLink link) {
    return Card(
      margin: const EdgeInsets.all(4),
      child: InkWell(
        onTap: () => _open(link),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(_providerIcon(link), size: 40),
              const SizedBox(height: 6),
              Text(
                link.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _providerIcon(SavedLink link) {
    switch (link.provider) {
      case CloudProviderType.yandex:
        return Icons.cloud_outlined;
      case CloudProviderType.mailru:
        return Icons.mark_email_unread_outlined;
      case CloudProviderType.mega:
        return Icons.vpn_key_outlined;
    }
  }
}
