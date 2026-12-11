import 'package:flutter/material.dart';
import '../models/runtime_manifest.dart';
import '../services/runtime_assets.dart';

Color runtimePalette(String name, {Brightness brightness = Brightness.light}) =>
    switch ((name, brightness)) {
      ('indigo', Brightness.dark) => const Color(0xFFB8ADFF),
      ('teal', Brightness.dark) => const Color(0xFF65DAC7),
      (_, Brightness.dark) => const Color(0xFF85BFFF),
      ('indigo', _) => const Color(0xFF4B3DBB),
      ('teal', _) => const Color(0xFF006B60),
      _ => const Color(0xFF007AFF),
    };
ThemeData buildRuntimeTheme(ThemeData base, RuntimeManifest manifest) {
  final color = runtimePalette(manifest.theme['palette'], brightness: base.brightness);
  final font = RuntimeAssets.instance
          .fontFor(manifest.assets[manifest.branding['font']]) ??
      'Inter';
  final background = switch ((manifest.theme['background'], base.brightness)) {
    ('blue_tint', Brightness.dark) => const Color(0xFF111B2C),
    (_, Brightness.dark) => base.scaffoldBackgroundColor,
    ('white', _) => Colors.white,
    ('blue_tint', _) => const Color(0xFFEDF4FC),
    _ => const Color(0xFFF2F2F7),
  };
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(primary: color, secondary: color),
    scaffoldBackgroundColor: background,
    textTheme: base.textTheme.apply(fontFamily: font),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: font),
    appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: background,
        iconTheme: base.appBarTheme.iconTheme?.copyWith(color: color),
        titleTextStyle:
            base.appBarTheme.titleTextStyle?.copyWith(fontFamily: font)),
    textButtonTheme: TextButtonThemeData(
        style: base.textButtonTheme.style?.copyWith(
            foregroundColor: WidgetStateProperty.resolveWith((s) =>
                s.contains(WidgetState.disabled)
                    ? color.withValues(alpha: .4)
                    : color))),
  );
}

class RuntimeTextScaler extends TextScaler {
  final TextScaler base;
  final double factor;
  const RuntimeTextScaler(this.base, this.factor);
  @override
  double scale(double fontSize) => base.scale(fontSize) * factor;
  @override
  double get textScaleFactor => base.scale(14) / 14 * factor;
}
