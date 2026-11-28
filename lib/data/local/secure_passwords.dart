import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores share passwords: either in flutter_secure_storage (when the user
/// toggles "запомнить") or only in process memory. Nothing is ever written to
/// Hive or logs.
class SecurePasswords {
  SecurePasswords({this.useInMemory = false});

  final bool useInMemory;
  final Map<String, String> _memory = <String, String>{};
  FlutterSecureStorage? _storage;

  static const String _prefix = 'yacm.pwd.';

  FlutterSecureStorage get _store => _storage ??= const FlutterSecureStorage();

  String _key(String url) =>
      _prefix + crypto.md5.convert(utf8.encode(url)).toString();

  Future<String?> get(String url) async {
    if (useInMemory) {
      return _memory[url];
    }
    try {
      return await _store.read(key: _key(url));
    } catch (_) {
      return _memory[url];
    }
  }

  Future<void> save(String url, String password) async {
    _memory[url] = password;
    if (useInMemory) {
      return;
    }
    try {
      await _store.write(key: _key(url), value: password);
    } catch (_) {
      // keep memory-only fallback
    }
  }

  Future<void> forget(String url) async {
    _memory.remove(url);
    if (useInMemory) {
      return;
    }
    try {
      await _store.delete(key: _key(url));
    } catch (_) {}
  }

  Future<void> clear() async {
    _memory.clear();
    if (useInMemory) {
      return;
    }
    try {
      await _store.deleteAll();
    } catch (_) {}
  }

  Future<int> count() async {
    if (useInMemory) {
      return _memory.length;
    }
    try {
      final all = await _store.readAll();
      return all.keys.where((key) => key.startsWith(_prefix)).length;
    } catch (_) {
      return _memory.length;
    }
  }
}

/// Convenience helper used by the viewer: keeps a password only for the
/// current session when the user did not ask to remember it.
class SessionPasswordCache {
  final Map<String, String> _cache = <String, String>{};

  String? operator [](String key) => _cache[key];

  void put(String key, String password) => _cache[key] = password;

  void remove(String key) => _cache.remove(key);

  Uint8List nothing() => Uint8List(0);
}
