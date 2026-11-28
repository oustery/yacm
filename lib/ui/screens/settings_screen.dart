import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';

/// Settings: theme, remembered passwords, about.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int _storedPasswords = 0;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() => _refreshCount());
  }

  Future<void> _refreshCount() async {
    final count = await ref.read(securePasswordsProvider).count();
    if (mounted) {
      setState(() => _storedPasswords = count);
    }
  }

  Future<void> _clearPasswords() async {
    await ref.read(securePasswordsProvider).clear();
    await _refreshCount();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        children: <Widget>[
          const ListTile(
            leading: Icon(Icons.palette_outlined),
            title: Text('Тема'),
          ),
          RadioListTile<ThemeMode>(
            value: ThemeMode.system,
            groupValue: themeMode,
            onChanged: (value) => ref.read(themeModeProvider.notifier).state =
                value ?? ThemeMode.system,
            title: const Text('Системная'),
          ),
          RadioListTile<ThemeMode>(
            value: ThemeMode.light,
            groupValue: themeMode,
            onChanged: (value) => ref.read(themeModeProvider.notifier).state =
                value ?? ThemeMode.light,
            title: const Text('Светлая'),
          ),
          RadioListTile<ThemeMode>(
            value: ThemeMode.dark,
            groupValue: themeMode,
            onChanged: (value) => ref.read(themeModeProvider.notifier).state =
                value ?? ThemeMode.dark,
            title: const Text('Тёмная'),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: Text('Запомненные пароли шаров: $_storedPasswords'),
            subtitle: const Text(
              'Хранятся в защищённом хранилище устройства (flutter_secure_storage)',
            ),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Очистить',
              onPressed: _clearPasswords,
            ),
          ),
          const Divider(),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('О приложении'),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'YACM — Yet another clouds manager. Просмотр публичных ссылок '
              'Cloud mail.ru, Яндекс.Диска и mega.nz: списки папок, фото, '
              'стриминг видео, работа с запароленными шарами. '
              'Приложение не хранит логины и не запрашивает OAuth-токены: '
              'используется только публичный доступ (имитация браузерного '
              'клиента: User-Agent, cookies, Referer). Ссылки и кэш хранятся '
              'локально (Hive), синхронизации нет. Офлайн-скачивание не входит '
              'в MVP — только стриминг и просмотр.',
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
