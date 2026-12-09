import 'package:flutter/material.dart';
import '../models/runtime_manifest.dart';
import '../services/runtime_assets.dart';

Color runtimePalette(String name) => switch (name) {
      'indigo' => const Color(0xFF4B3DBB),
      'teal' => const Color(0xFF006B60),
      _ => const Color(0xFF007AFF),
    };
ThemeData buildRuntimeTheme(ThemeData base, RuntimeManifest manifest) {
  final color = runtimePalette(manifest.theme['palette']);
  final font = RuntimeAssets.instance
          .fontFor(manifest.assets[manifest.branding['font']]) ??
      'Inter';
  final background = switch (manifest.theme['background']) {
    'white' => Colors.white,
    'blue_tint' => const Color(0xFFEDF4FC),
    _ => const Color(0xFFF2F2F7),
  };
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(primary: color, secondary: color),
    scaffoldBackgroundColor: background,
    textTheme: base.textTheme.apply(fontFamily: font),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: font),
    appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: background,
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
