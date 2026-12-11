import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeController extends ValueNotifier<ThemeMode> {
  ThemeController._() : super(ThemeMode.system);

  static final instance = ThemeController._();
  static const _key = 'ui_theme';

  Future<void> load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      value = ThemeMode.values.firstWhere((mode) => mode.name == saved,
          orElse: () => ThemeMode.system);
    } catch (_) {
      // The platform preference remains the default if storage is unavailable.
    }
  }

  Future<void> select(ThemeMode mode) async {
    if (mode == value) return;
    value = mode;
    try {
      await (await SharedPreferences.getInstance()).setString(_key, mode.name);
    } catch (_) {
      // The selection still applies until the app is closed.
    }
  }
}
