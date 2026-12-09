/// Presentation contracts shared by native screens and the UI designer.
/// Required blocks cannot be hidden or omitted; order never changes workflow.
class UiScreenConfig {
  static const names = ['login', 'onboarding', 'account'];
  static const orders = {
    'login': ['brand', 'intro', 'methods', 'guest', 'notice', 'footer'],
    'onboarding': ['heading', 'notice', 'form'],
    'account': [
      'identity',
      'privacy',
      'staff',
      'profile',
      'preferences',
      'signin',
      'safety',
      'support',
      'switcher',
      'session',
      'notice',
      'footer'
    ],
  };
  static const optional = {
    'login': ['brand', 'intro', 'notice'],
    'onboarding': ['notice'],
    'account': ['notice', 'footer'],
  };
  static const textKeys = {
    'login': [
      'signin_subtitle',
      'register_title',
      'register_subtitle',
      'email_title',
      'phone_title',
      'notice_title',
      'notice_body'
    ],
    'onboarding': [
      'username_title',
      'username_subtitle',
      'password_title',
      'password_subtitle',
      'profile_title',
      'profile_subtitle',
      'occupation_title',
      'occupation_subtitle',
      'notice_title',
      'notice_body'
    ],
    'account': [
      'title',
      'profile_title',
      'preferences_title',
      'signin_title',
      'safety_title',
      'support_title',
      'notice_title',
      'notice_body'
    ],
  };
  static const loginMethods = ['google', 'email', 'other'];

  final Map<String, dynamic> layout;
  String get verticalAlignment => layout['vertical_alignment'] ?? 'start';
  double get gap => (layout['gap'] as num?)?.toDouble() ?? (compact ? 8 : 16);
  double get horizontalPadding =>
      (layout['padding'] as num?)?.toDouble() ?? (compact ? 16 : 24);
  double get maxWidth => (layout['max_width'] as num?)?.toDouble() ?? 520;
  double get logoWidth => (layout['logo_width'] as num?)?.toDouble() ?? 210;
  double get radius => (layout['radius'] as num?)?.toDouble() ?? 18;
  final String name;
  final List<String> order;
  final List<String> hidden;
  final List<String> methodOrder;
  final String density;
  final String surface;
  final String alignment;
  final String accent;
  final Map<String, Map<String, String>> copy;

  UiScreenConfig(
      {required this.name,
      Map<String, dynamic> layout = const {},
      required List<String> order,
      List<String> hidden = const [],
      List<String> methodOrder = loginMethods,
      this.density = 'comfortable',
      this.surface = 'plain',
      this.alignment = 'start',
      this.accent = 'blue',
      Map<String, Map<String, String>> copy = const {}})
      : layout = Map.unmodifiable(layout),
        order = List.unmodifiable(order),
        hidden = List.unmodifiable(hidden),
        methodOrder = List.unmodifiable(methodOrder),
        copy = Map.unmodifiable(copy
            .map((k, v) => MapEntry(k, Map<String, String>.unmodifiable(v))));

  factory UiScreenConfig.defaults(String name) => UiScreenConfig(
      name: name, order: orders[name]!, hidden: const ['notice']);

  bool get compact => density == 'compact';
  bool shows(String id) => !hidden.contains(id);
  static int textLimit(String key) => key == 'notice_body'
      ? 600
      : key.endsWith('subtitle')
          ? 240
          : 80;

  factory UiScreenConfig.parse(String name, Object? value,
      {bool extended = false}) {
    if (!names.contains(name) ||
        value is! Map<String, dynamic> ||
        value.keys.any((k) => ![
              'order',
              'hidden',
              'density',
              'surface',
              'alignment',
              'accent',
              'copy',
              'method_order',
              if (extended) 'layout'
            ].contains(k))) {
      throw const FormatException('Unsupported screen or presentation setting');
    }
    List<String> strings(Object? v) {
      if (v is! List || v.any((e) => e is! String)) {
        throw const FormatException('Invalid screen list');
      }
      return v.cast<String>();
    }

    final order = strings(value['order']);
    final hidden = strings(value['hidden']);
    final methods =
        name == 'login' ? strings(value['method_order']) : loginMethods;
    bool permutation(List<String> actual, List<String> allowed) =>
        actual.length == allowed.length &&
        actual.toSet().length == actual.length &&
        actual.every(allowed.contains);
    if (!permutation(order, orders[name]!) ||
        hidden.toSet().length != hidden.length ||
        !hidden.every([...optional[name]!, if (extended && name == 'login') 'footer'].contains) ||
        !permutation(methods, loginMethods) ||
        (name != 'login' && value.containsKey('method_order')) ||
        !['comfortable', 'compact'].contains(value['density']) ||
        !['plain', 'outlined'].contains(value['surface']) ||
        !['start', 'center'].contains(value['alignment']) ||
        !['blue', 'indigo', 'teal', if (extended) 'brand']
            .contains(value['accent'])) {
      throw const FormatException(
          'Keep required sections and login methods; use supported styles');
    }
    final raw = value['copy'];
    if (raw is! Map<String, dynamic> ||
        raw.keys.any((k) => !textKeys[name]!.contains(k))) {
      throw const FormatException('Unsupported screen text');
    }
    final copy = <String, Map<String, String>>{};
    for (final entry in raw.entries) {
      final v = entry.value;
      if (v is! Map<String, dynamic> ||
          v.keys.any((k) => !['en', 'ta'].contains(k)) ||
          v.values.any((s) =>
              s is! String ||
              s.runes.length > textLimit(entry.key) ||
              RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]').hasMatch(s))) {
        throw const FormatException('Invalid or oversized English/Tamil text');
      }
      copy[entry.key] = v.cast<String, String>();
    }
    final layout = value['layout'] ?? <String, dynamic>{};
    if (layout is! Map<String, dynamic> ||
        layout.keys.any((k) => ![
              'vertical_alignment',
              'gap',
              'padding',
              'max_width',
              'logo_width',
              'radius'
            ].contains(k)) ||
        (layout.containsKey('vertical_alignment') &&
            !['start', 'center', 'end', 'space_between']
                .contains(layout['vertical_alignment']))) {
      throw const FormatException('Unsupported layout setting');
    }
    for (final rule in {
      'gap': [0, 32],
      'padding': [12, 32],
      'max_width': [320, 720],
      'logo_width': [120, 300],
      'radius': [8, 32]
    }.entries) {
      final v = layout[rule.key];
      if (v != null &&
          (v is! num ||
              !v.isFinite ||
              v < rule.value[0] ||
              v > rule.value[1])) {
        throw const FormatException('Layout value outside supported range');
      }
    }
    return UiScreenConfig(
        layout: layout,
        name: name,
        order: order,
        hidden: hidden,
        methodOrder: methods,
        density: value['density'],
        surface: value['surface'],
        alignment: value['alignment'],
        accent: value['accent'],
        copy: copy);
  }

  String text(String key, String language, String fallback) {
    final values = copy[key] ?? const {};
    final local = values[language];
    if (local != null && local.trim().isNotEmpty) return local;
    final en = values['en'];
    return en != null && en.trim().isNotEmpty ? en : fallback;
  }

  Map<String, dynamic> toJson() => {
        if (layout.isNotEmpty) 'layout': layout,
        'order': order,
        'hidden': hidden,
        'density': density,
        'surface': surface,
        'alignment': alignment,
        'accent': accent,
        'copy': copy,
        if (name == 'login') 'method_order': methodOrder
      };
}
