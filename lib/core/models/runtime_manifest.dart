import 'dart:convert';
import 'dart:math' as math;

/// Data-driven features. No executable strings, arbitrary endpoints or auth rules.
class RuntimeManifest {
  static const maxBytes = 65536;
  static const nativeTargets = [
    'home',
    'news',
    'weather',
    'reports',
    'events',
    'jobs',
    'account',
    'support',
    'notifications',
    'report',
    'signin',
    'features'
  ];
  static const nodeTypes = [
    'text',
    'image',
    'icon',
    'button',
    'card',
    'column',
    'row',
    'grid',
    'divider',
    'spacer',
    'notice',
    'accordion',
    'collection',
    'form',
    'calculator',
    'metric'
  ];
  static const placements = [
    'home_top',
    'home_bottom',
    'login_before',
    'login_after',
    'onboarding_before',
    'onboarding_after',
    'account_top',
    'account_bottom'
  ];
  static const icons = [
    'home',
    'news',
    'weather',
    'reports',
    'account',
    'features',
    'help',
    'place',
    'event',
    'work',
    'info',
    'school',
    'heart',
    'phone'
  ];
  final Map<String, dynamic> _data;
  RuntimeManifest._(Map<String, dynamic> data)
      : _data = _freeze(data) as Map<String, dynamic>;
  Map<String, dynamic> toJson() => jsonDecode(jsonEncode(_data));
  bool get enabled => _data['enabled'] as bool;
  Map<String, dynamic> get branding => _data['branding'];
  Map<String, dynamic> get theme => _data['theme'];
  Map<String, dynamic> get navigation => _data['navigation'];
  Map<String, dynamic> get assets => _data['assets'];
  List<dynamic> get pages => _data['pages'];
  List<dynamic> slot(String name) => _data['placements'][name] ?? const [];
  static final RuntimeManifest defaults = RuntimeManifest.parse({
    'enabled': true,
    'branding': {
      'logo': null,
      'font': null,
      'splash': 'write',
      'splash_ms': 900
    },
    'theme': {
      'palette': 'blue',
      'background': 'grouped',
      'text_scale': 1.0,
      'motion': 'full'
    },
    'navigation': {
      'order': ['home', 'news', 'weather', 'reports', 'account'],
      'labels': {}
    },
    'assets': {},
    'pages': [],
    'placements': {},
  });

  static Object? _freeze(Object? value) => value is Map
      ? Map<String, dynamic>.unmodifiable(
          value.map((k, v) => MapEntry(k as String, _freeze(v))))
      : value is List
          ? List<dynamic>.unmodifiable(value.map(_freeze))
          : value;
  static Never bad(String message) => throw FormatException(message);
  static bool id(Object? v) =>
      v is String && RegExp(r'^[a-z][a-z0-9_]{0,39}$').hasMatch(v);
  static Map<String, dynamic> object(Object? v, Set<String> keys) {
    if (v is! Map<String, dynamic> || v.keys.any((k) => !keys.contains(k))) {
      bad('Unsupported runtime properties');
    }
    return v;
  }

  static void choice(Object? v, List<String> allowed) {
    if (!allowed.contains(v)) bad('Unsupported runtime choice');
  }

  static void number(Object? v, num min, num max) {
    if (v is! num || !v.isFinite || v < min || v > max) {
      bad('Runtime number is out of bounds');
    }
  }

  static void localized(Object? v, int limit) {
    if (v is! Map<String, dynamic> ||
        v.keys.any((k) => !['en', 'ta'].contains(k)) ||
        v.values.any((s) =>
            s is! String ||
            s.runes.length > limit ||
            RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]').hasMatch(s))) {
      bad('Invalid bilingual text');
    }
  }

  static String text(Object? v, String language, [String fallback = '']) {
    if (v is! Map) return fallback;
    final local = v[language];
    final en = v['en'];
    return local is String && local.trim().isNotEmpty
        ? local
        : en is String && en.trim().isNotEmpty
            ? en
            : fallback;
  }

  factory RuntimeManifest.parse(Object? value) {
    try {
      return _parse(jsonDecode(jsonEncode(value)));
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('Invalid runtime structure');
    }
  }
  static RuntimeManifest _parse(Object? value) {
    final data = object(value, {
      'enabled',
      'branding',
      'theme',
      'navigation',
      'assets',
      'pages',
      'placements'
    });
    if (data.length != 7 ||
        data['enabled'] is! bool ||
        utf8.encode(jsonEncode(data)).length > maxBytes) {
      bad('Incomplete or oversized runtime');
    }
    final assets = data['assets'];
    if (assets is! Map<String, dynamic> || assets.length > 12) {
      bad('Too many assets');
    }
    var bytes = 0;
    for (final e in assets.entries) {
      if (!id(e.key)) bad('Invalid asset identifier');
      final a = object(e.value, {'kind', 'path', 'sha256', 'bytes'});
      choice(a['kind'], ['image', 'font']);
      final hash = a['sha256'];
      final path = a['path'];
      if (hash is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash) ||
          path is! String ||
          !RegExp('^$hash\\.(png|jpg|webp|ttf|otf)\$').hasMatch(path) ||
          (a['kind'] == 'image' &&
              !RegExp(r'\.(png|jpg|webp)$').hasMatch(path)) ||
          (a['kind'] == 'font' && !RegExp(r'\.(ttf|otf)$').hasMatch(path))) {
        bad('Use immutable managed assets');
      }
      number(a['bytes'], 1, a['kind'] == 'font' ? 2097152 : 1048576);
      if (a['bytes'] is! int) bad('Invalid asset length');
      bytes += a['bytes'] as int;
    }
    if (bytes > 8388608) bad('Asset budget exceeds 8 MiB');
    final brand =
        object(data['branding'], {'logo', 'font', 'splash', 'splash_ms'});
    for (final e in {'logo': 'image', 'font': 'font'}.entries) {
      if (brand[e.key] != null && assets[brand[e.key]]?['kind'] != e.value) {
        bad('Brand asset is missing or has the wrong kind');
      }
    }
    choice(brand['splash'], ['none', 'fade', 'write']);
    number(brand['splash_ms'], 0, 2000);
    if (brand['splash_ms'] is! int) bad('Invalid splash duration');
    final theme = object(
        data['theme'], {'palette', 'background', 'text_scale', 'motion'});
    choice(theme['palette'], ['blue', 'indigo', 'teal']);
    choice(theme['background'], ['grouped', 'white', 'blue_tint']);
    choice(theme['motion'], ['full', 'reduced']);
    number(theme['text_scale'], .9, 1.15);
    final nav = object(data['navigation'], {'order', 'labels'});
    final order = nav['order'];
    if (order is! List ||
        order.length < 3 ||
        order.length > 6 ||
        order.toSet().length != order.length ||
        !['home', 'reports', 'account'].every(order.contains) ||
        order.any((v) => ![
              'home',
              'news',
              'weather',
              'reports',
              'features',
              'account'
            ].contains(v))) {
      bad('Keep home, reports and account navigation');
    }
    final labels = nav['labels'];
    if (labels is! Map<String, dynamic> ||
        labels.keys.any((k) => !order.contains(k))) {
      bad('Invalid navigation labels');
    }
    for (final v in labels.values) {
      localized(v, 24);
    }
    final pages = data['pages'];
    final slots = data['placements'];
    if (pages is! List ||
        pages.length > 6 ||
        slots is! Map<String, dynamic> ||
        slots.keys.any((k) => !placements.contains(k))) {
      bad('Invalid pages or placements');
    }
    final pageIds = <String>{};
    for (final raw in pages) {
      final p =
          object(raw, {'id', 'title', 'icon', 'audience', 'enabled', 'nodes'});
      if (!id(p['id']) || !pageIds.add(p['id']) || p['enabled'] is! bool) {
        bad('Invalid or duplicate page');
      }
      localized(p['title'], 80);
      choice(p['icon'], icons);
      choice(p['audience'], ['public', 'member', 'staff']);
    }
    var count = 0;
    void nodes(Object? raw, int depth, Set<String> ids) {
      if (raw is! List || raw.length > 24 || depth > 5) {
        bad('Runtime tree is too deep or wide');
      }
      for (final item in raw) {
        if (++count > 180) bad('Runtime node budget exceeded');
        final n = object(item, {
          'id',
          'type',
          'text',
          'subtitle',
          'image',
          'action',
          'children',
          'items',
          'fields',
          'source',
          'style',
          'columns',
          'space',
          'value',
          'expression'
        });
        if (!id(n['id']) || !ids.add(n['id'])) {
          bad('Invalid or duplicate component');
        }
        choice(n['type'], nodeTypes);
        if (n.containsKey('text')) localized(n['text'], 1200);
        if (n.containsKey('subtitle')) localized(n['subtitle'], 1200);
        if (n.containsKey('style')) {
          choice(n['style'],
              ['body', 'title', 'caption', 'primary', 'success', 'warning']);
        }
        if (n.containsKey('image') && assets[n['image']]?['kind'] != 'image') {
          bad('Unknown component image');
        }
        if (n['type'] == 'image' && !n.containsKey('image')) {
          bad('Image asset required');
        }
        if (n['type'] == 'icon') choice(n['value'], icons);
        if (n['type'] == 'metric' &&
            (n['value'] is! String || (n['value'] as String).length > 40)) {
          bad('Invalid metric');
        }
        if (n.containsKey('action')) validateAction(n['action'], pageIds);
        if (n['type'] == 'button' && !n.containsKey('action')) {
          bad('Button action required');
        }
        if (n.containsKey('columns')) {
          number(n['columns'], 1, 3);
          if (n['columns'] is! int) bad('Invalid grid columns');
        }
        if (n.containsKey('space')) number(n['space'], 0, 48);
        if (n['type'] == 'collection') {
          choice(n['source'], ['news', 'reports', 'events', 'jobs']);
        }
        if (n['type'] == 'accordion') {
          final items = n['items'];
          if (items is! List || items.length > 12) bad('Too many FAQ items');
          for (final item in items) {
            final a = object(item, {'title', 'body'});
            localized(a['title'], 120);
            localized(a['body'], 1200);
          }
        }
        if (['form', 'calculator'].contains(n['type'])) {
          validateFields(n['fields']);
          if (n['type'] == 'calculator') {
            if ((n['fields'] as List).any((f) => f['type'] != 'number')) {
              bad('Calculators require numeric inputs');
            }
            validateExpression(n['expression'],
                (n['fields'] as List).map((f) => f['id'] as String).toSet(), 0);
          }
        }
        if (n.containsKey('children')) {
          if (!['column', 'row', 'grid', 'card'].contains(n['type'])) {
            bad('This component cannot contain children');
          }
          if (n['type'] == 'row' && (n['children'] as List).length > 3) {
            bad('A row supports at most three items');
          }
          nodes(n['children'], depth + 1, ids);
        }
      }
    }

    for (final p in pages) {
      nodes(p['nodes'], 0, <String>{});
    }
    for (final v in slots.values) {
      nodes(v, 0, <String>{});
      // Forms require a dedicated authenticated page and cannot impersonate login.
      bool hasForm(Object? v) =>
          v is List &&
          v.any((n) => n['type'] == 'form' || hasForm(n['children']));
      if (hasForm(v)) bad('Place submission forms on a feature page');
    }
    return RuntimeManifest._(data);
  }

  static void validateAction(Object? value, Set<String> pages) {
    final a = object(value, {'type', 'target'});
    final target = a['target'];
    choice(a['type'], ['native', 'page', 'external', 'refresh']);
    if (a['type'] == 'native') choice(target, nativeTargets);
    if (a['type'] == 'page' && !pages.contains(target)) {
      bad('Unknown feature destination');
    }
    if (a['type'] == 'external') {
      final u = target is String ? Uri.tryParse(target) : null;
      if (u == null ||
          target.length > 500 ||
          u.scheme != 'https' ||
          u.userInfo.isNotEmpty ||
          !RegExp(r'^[a-zA-Z][a-zA-Z0-9.-]*\.[a-zA-Z]{2,}$').hasMatch(u.host) ||
          u.host.endsWith('.local') ||
          u.host.endsWith('.localhost') ||
          (u.hasPort && u.port != 443)) {
        bad('Use a public HTTPS link');
      }
    }
  }

  static void validateFields(Object? fields) {
    if (fields is! List || fields.isEmpty || fields.length > 8) {
      bad('Forms support 1–8 fields');
    }
    final ids = <String>{};
    for (final raw in fields) {
      final f = object(raw, {
        'id',
        'type',
        'label',
        'required',
        'max_length',
        'options',
        'min',
        'max'
      });
      if (!id(f['id']) ||
          !ids.add(f['id']) ||
          ['password', 'otp', 'token', 'secret'].contains(f['id']) ||
          f['required'] is! bool) {
        bad('Invalid form field');
      }
      choice(f['type'], [
        'text',
        'paragraph',
        'email',
        'phone',
        'number',
        'choice',
        'check',
        'date'
      ]);
      localized(f['label'], 80);
      if (f.containsKey('max_length')) {
        number(f['max_length'], 1, 500);
        if (f['max_length'] is! int) bad('Invalid text length');
      }
      if (f.containsKey('min')) number(f['min'], -1000000, 1000000);
      if (f.containsKey('max')) number(f['max'], -1000000, 1000000);
      if ((f['min'] ?? -1000000) > (f['max'] ?? 1000000)) {
        bad('Invalid numeric range');
      }
      if (f['type'] == 'choice') {
        final opts = f['options'];
        final values = <String>{};
        if (opts is! List || opts.isEmpty || opts.length > 12) {
          bad('Invalid choices');
        }
        for (final o in opts) {
          object(o, {'value', 'label'});
          if (!id(o['value']) || !values.add(o['value'])) {
            bad('Duplicate choice');
          }
          localized(o['label'], 80);
        }
      }
    }
  }

  static void validateExpression(Object? raw, Set<String> fields, int depth) {
    if (depth > 4) bad('Expression too deep');
    final e = object(raw, {'field', 'const', 'op', 'args'});
    if (e.length == 1 && e.containsKey('field')) {
      if (!fields.contains(e['field'])) bad('Unknown calculator input');
      return;
    }
    if (e.length == 1 && e.containsKey('const')) {
      number(e['const'], -1000000, 1000000);
      return;
    }
    choice(e['op'],
        ['add', 'subtract', 'multiply', 'divide', 'min', 'max', 'power']);
    final args = e['args'];
    if (e.length != 2 ||
        args is! List ||
        args.isEmpty ||
        args.length > 4 ||
        (['subtract', 'divide', 'power'].contains(e['op']) &&
            args.length != 2)) {
      bad('Invalid calculator expression');
    }
    for (final a in args) {
      validateExpression(a, fields, depth + 1);
    }
  }

  static double? calculate(Map<String, dynamic> e, Map<String, double> values) {
    double? run(Map<String, dynamic> n) {
      if (n.containsKey('field')) return values[n['field']];
      if (n.containsKey('const')) return (n['const'] as num).toDouble();
      final a = (n['args'] as List).map((v) => run(v)).toList();
      if (a.any((v) => v == null)) return null;
      final v = a.cast<double>();
      final result = switch (n['op']) {
        'add' => v.reduce((a, b) => a + b),
        'subtract' => v[0] - v[1],
        'multiply' => v.reduce((a, b) => a * b),
        'divide' => v[1] == 0 ? double.nan : v[0] / v[1],
        'min' => v.reduce(math.min),
        'max' => v.reduce(math.max),
        'power' =>
          v[1].abs() > 12 ? double.nan : math.pow(v[0], v[1]).toDouble(),
        _ => double.nan,
      };
      return result.isFinite && result.abs() <= 1e12 ? result : null;
    }

    try {
      final result = run(e);
      return result != null && result.isFinite && result.abs() <= 1e12 ? result : null;
    } catch (_) {
      return null;
    }
  }
}
