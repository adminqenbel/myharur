import 'dart:convert';
import 'ui_screen_config.dart';
import 'runtime_manifest.dart';

/// Versioned, declarative UI only. No scripts, URLs, queries or permissions.
class UiRuntimeConfig {
  static const schemaVersion = 1;
  static const minimumBuild = 15;
  static const maxBytes = 65536;
  static const blockTypes = {
    'weather',
    'reports',
    'sponsored',
    'events',
    'jobs',
    'news',
    'notice',
    'shortcuts',
  };
  static const actions = {'home', 'news', 'weather', 'reports', 'account'};
  final RuntimeManifest? runtime;
  RuntimeManifest get manifest => runtime ?? RuntimeManifest.defaults;
  final Map<String, UiScreenConfig>? screens;
  int get schema => runtime != null
      ? 3
      : screens == null
          ? 1
          : 2;
  UiScreenConfig screen(String name) =>
      screens?[name] ?? UiScreenConfig.defaults(name);
  final bool compact;
  final List<UiBlock> blocks;

  UiRuntimeConfig(
      {this.compact = false,
      this.runtime,
      required List<UiBlock> blocks,
      Map<String, UiScreenConfig>? screens})
      : blocks = List.unmodifiable(blocks),
        screens = screens == null ? null : Map.unmodifiable(screens);

  static UiRuntimeConfig get defaults => UiRuntimeConfig(blocks: [
        for (final type in [
          'weather',
          'reports',
          'sponsored',
          'events',
          'jobs',
          'news'
        ])
          UiBlock(id: type, type: type),
      ]);

  factory UiRuntimeConfig.parse(Object? value) {
    if (utf8.encode(jsonEncode(value)).length >
            (value is Map && value['schema'] == 3 ? maxBytes : 32768) ||
        value is! Map<String, dynamic>) {
      throw const FormatException('UI document is invalid or too large');
    }
    _keys(value, {
      'schema',
      'density',
      'blocks',
      if ([2, 3].contains(value['schema'])) 'screens',
      if (value['schema'] == 3) 'runtime'
    });
    if (![1, 2, 3].contains(value['schema']) ||
        !['comfortable', 'compact'].contains(value['density'])) {
      throw const FormatException('Unsupported UI schema or density');
    }
    final raw = value['blocks'];
    if (raw is! List || raw.isEmpty || raw.length > 12) {
      throw const FormatException('Use between 1 and 12 blocks');
    }
    final blocks = raw.map(UiBlock.parse).toList();
    final ids = <String>{};
    final nativeTypes = <String>{};
    for (final block in blocks) {
      if (!ids.add(block.id) ||
          (!['notice', 'shortcuts'].contains(block.type) &&
              !nativeTypes.add(block.type))) {
        throw const FormatException('Duplicate block');
      }
    }
    if (!blocks.any(
        (b) => b.visible && ['weather', 'reports', 'news'].contains(b.type))) {
      throw const FormatException(
          'Keep at least one main content section visible');
    }
    Map<String, UiScreenConfig>? screens;
    if ([2, 3].contains(value['schema'])) {
      final rawScreens = value['screens'];
      if (rawScreens is! Map<String, dynamic> ||
          rawScreens.length != 3 ||
          !rawScreens.keys.every(UiScreenConfig.names.contains)) {
        throw const FormatException('All three screen contracts are required');
      }
      screens = {
        for (final name in UiScreenConfig.names)
          name: UiScreenConfig.parse(name, rawScreens[name],
              extended: value['schema'] == 3)
      };
    }
    return UiRuntimeConfig(
        runtime: value['schema'] == 3
            ? RuntimeManifest.parse(value['runtime'])
            : null,
        screens: screens,
        compact: value['density'] == 'compact',
        blocks: blocks);
  }

  Map<String, dynamic> toJson() => {
        'schema': schema,
        if (runtime != null) 'runtime': runtime!.toJson(),
        if (screens != null)
          'screens': screens!.map((k, v) => MapEntry(k, v.toJson())),
        'density': compact ? 'compact' : 'comfortable',
        'blocks': blocks.map((b) => b.toJson()).toList(),
      };

  static void _keys(Map<String, dynamic> map, Set<String> allowed) {
    if (map.keys.any((key) => !allowed.contains(key))) {
      throw const FormatException('Unsupported UI property');
    }
  }
}

class UiBlock {
  final String id;
  final String type;
  final bool visible;
  final Map<String, String> title;
  final Map<String, String> body;
  final String tone;
  final String? action;
  final List<String> shortcuts;

  UiBlock(
      {required this.id,
      required this.type,
      this.visible = true,
      Map<String, String> title = const {},
      Map<String, String> body = const {},
      this.tone = 'info',
      this.action,
      List<String> shortcuts = const []})
      : title = Map.unmodifiable(title),
        body = Map.unmodifiable(body),
        shortcuts = List.unmodifiable(shortcuts);

  factory UiBlock.parse(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid block');
    }
    UiRuntimeConfig._keys(value, {
      'id',
      'type',
      'visible',
      'title',
      'body',
      'tone',
      'action',
      'shortcuts'
    });
    final id = value['id'];
    final type = value['type'];
    if (id is! String ||
        !RegExp(r'^[a-z][a-z0-9_]{0,39}$').hasMatch(id) ||
        !UiRuntimeConfig.blockTypes.contains(type) ||
        value['visible'] is! bool) {
      throw const FormatException('Invalid block identity or visibility');
    }
    final title = _text(value['title'] ?? <String, dynamic>{}, 80);
    final body = _text(value['body'] ?? <String, dynamic>{}, 600);
    final tone = value['tone'] ?? 'info';
    final action = value['action'];
    final shortcuts = value['shortcuts'] ?? <dynamic>[];
    if (!['info', 'success', 'warning'].contains(tone) ||
        (action != null && !UiRuntimeConfig.actions.contains(action)) ||
        shortcuts is! List ||
        shortcuts.length > 5 ||
        shortcuts.any((v) => !UiRuntimeConfig.actions.contains(v)) ||
        shortcuts.toSet().length != shortcuts.length) {
      throw const FormatException('Unsupported action or appearance');
    }
    if (type == 'notice' && (title['en']?.trim().isEmpty ?? true)) {
      throw const FormatException('Announcements need an English title');
    }
    if (type == 'shortcuts' && shortcuts.isEmpty) {
      throw const FormatException('Choose at least one shortcut');
    }
    return UiBlock(
        id: id,
        type: type as String,
        visible: value['visible'],
        title: title,
        body: body,
        tone: tone as String,
        action: action as String?,
        shortcuts: shortcuts.cast<String>());
  }

  static Map<String, String> _text(Object? value, int limit) {
    if (value is! Map<String, dynamic> ||
        value.keys.any((k) => !['en', 'ta'].contains(k)) ||
        value.values.any((v) =>
            v is! String ||
            v.runes.length > limit ||
            RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]').hasMatch(v))) {
      throw const FormatException(
          'Use English/Tamil text within the length limit');
    }
    return value.cast<String, String>();
  }

  String localized(
          Map<String, String> text, String language, String fallback) =>
      text[language]?.trim().isNotEmpty == true
          ? text[language]!
          : (text['en']?.trim().isNotEmpty == true ? text['en']! : fallback);

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'visible': visible,
        if (title.isNotEmpty) 'title': title,
        if (body.isNotEmpty) 'body': body,
        if (type == 'notice') 'tone': tone,
        if (action != null) 'action': action,
        if (shortcuts.isNotEmpty) 'shortcuts': shortcuts,
      };
}

class UiRuntimeSnapshot {
  final int revision;
  final int minBuild;
  final UiRuntimeConfig config;
  const UiRuntimeSnapshot(this.revision, this.minBuild, this.config);

  factory UiRuntimeSnapshot.parse(Map<String, dynamic> row, int build) {
    final revision = row['revision'];
    final minBuild = row['min_build'];
    if (revision is! int ||
        revision < 1 ||
        minBuild is! int ||
        minBuild < UiRuntimeConfig.minimumBuild ||
        minBuild > build) {
      throw const FormatException('Incompatible UI release');
    }
    final config = UiRuntimeConfig.parse(row['document']);
    if (config.schema == 2 && (build < 16 || minBuild < 16)) {
      throw const FormatException('Screen runtime requires build 16');
    }
    if (config.schema == 3 && (build < 17 || minBuild < 17)) {
      throw const FormatException('Runtime 3 requires build 17');
    }
    return UiRuntimeSnapshot(revision, minBuild, config);
  }

  Map<String, dynamic> toJson() => {
        'revision': revision,
        'min_build': minBuild,
        'document': config.toJson(),
      };
}
