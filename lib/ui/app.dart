import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/local/links_store.dart';
import 'screens/folder_screen.dart';
import 'screens/links_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/viewer_screen.dart';
import 'state/providers.dart';

final goRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      ShellRoute(
        builder: (context, state, child) =>
            _Shell(location: state.matchedLocation, child: child),
        routes: <RouteBase>[
          GoRoute(
            path: '/',
            builder: (context, state) => const LinksScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/folder',
        builder: (context, state) {
          final link = state.extra;
          if (link is! SavedLink) {
            return const Scaffold(
              body: Center(child: Text('Ссылка не найдена')),
            );
          }
          return FolderScreen(savedLink: link);
        },
      ),
      GoRoute(
        path: '/viewer',
        builder: (context, state) {
          final args = state.extra;
          if (args is! ViewerArgs) {
            return const Scaffold(
              body: Center(child: Text('Не выбран элемент')),
            );
          }
          return ViewerScreen(args: args);
        },
      ),
    ],
  );
});

class _Shell extends StatelessWidget {
  const _Shell({required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final index = location.startsWith('/settings') ? 1 : 0;
    return Scaffold(
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (value) =>
            context.go(value == 0 ? '/' : '/settings'),
        destinations: const <Widget>[
          NavigationDestination(
            icon: Icon(Icons.link_outlined),
            selectedIcon: Icon(Icons.link),
            label: 'Ссылки',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Настройки',
          ),
        ],
      ),
    );
  }
}

class YacmApp extends ConsumerWidget {
  const YacmApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp.router(
      title: 'YACM',
      themeMode: themeMode,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      routerConfig: ref.watch(goRouterProvider),
    );
  }

  ThemeData _theme(Brightness brightness) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF3949AB),
        brightness: brightness,
      ),
    );
  }
}
