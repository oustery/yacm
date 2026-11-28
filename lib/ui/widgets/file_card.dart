import 'package:flutter/material.dart';

import '../../domain/models/cloud_item.dart';

/// Human-readable byte size ("1,5 ГБ").
String formatFileSize(int? bytes) {
  if (bytes == null) {
    return '—';
  }
  if (bytes < 1024) {
    return '$bytes Б';
  }
  const units = <String>['КБ', 'МБ', 'ГБ', 'ТБ'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final hasFraction = value < 100 && value != value.roundToDouble();
  return '${value.toStringAsFixed(hasFraction ? 1 : 0)} ${units[unit]}';
}

/// Card of a file/folder entry, used in both list and grid modes.
class FileCard extends StatelessWidget {
  const FileCard({
    super.key,
    required this.item,
    this.onTap,
    this.onLongPress,
    this.isGrid = false,
    this.gone = false,
  });

  final CloudItem item;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool isGrid;

  /// Dimmed look for entries of shares known to be unavailable.
  final bool gone;

  IconData get _icon {
    if (item.isFolder) {
      return Icons.folder_outlined;
    }
    if (item.isImage) {
      return Icons.image_outlined;
    }
    if (item.isVideo) {
      return Icons.movie_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = item.isFolder ? 'Папка' : formatFileSize(item.size);
    final child =
        isGrid ? _gridBody(theme, subtitle) : _listTile(theme, subtitle);
    return Opacity(
      opacity: gone ? 0.55 : 1,
      child: child,
    );
  }

  Widget _listTile(ThemeData theme, String subtitle) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: ListTile(
        leading: Icon(_icon, color: theme.colorScheme.primary),
        title: Text(
          item.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(subtitle),
        trailing: gone
            ? const Icon(Icons.cloud_off_outlined)
            : (item.isFolder
                ? const Icon(Icons.chevron_right)
                : const Icon(Icons.play_arrow_outlined)),
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }

  Widget _gridBody(ThemeData theme, String subtitle) {
    return Card(
      margin: const EdgeInsets.all(4),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(_icon, size: 40, color: theme.colorScheme.primary),
              const SizedBox(height: 6),
              Text(
                item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
