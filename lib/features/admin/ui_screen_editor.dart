import 'package:flutter/material.dart';
import '../../core/models/ui_screen_config.dart';

/// Edits presentation data only. Required native blocks have no hide switch.
class UiScreenEditor extends StatelessWidget {
  final UiScreenConfig config;
  final ValueChanged<UiScreenConfig> onChanged;
  const UiScreenEditor(
      {super.key, required this.config, required this.onChanged});

  void _change(String key, Object value) {
    final json = config.toJson();
    json[key] = value;
    onChanged(UiScreenConfig.parse(config.name, json, extended: true));
  }

  Future<void> _editCopy(BuildContext context, String key) async {
    final en = TextEditingController(text: config.copy[key]?['en']);
    final ta = TextEditingController(text: config.copy[key]?['ta']);
    String? error;
    final result = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
                  title: Text(key.replaceAll('_', ' ')),
                  content: SizedBox(
                      width: 420,
                      child: SingleChildScrollView(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                        if (error != null)
                          Text(error!,
                              style: TextStyle(
                                  color: Theme.of(ctx).colorScheme.error)),
                        TextField(
                            controller: en,
                            maxLength: UiScreenConfig.textLimit(key),
                            maxLines: key.endsWith('title') ? 2 : 4,
                            decoration: const InputDecoration(
                                labelText: 'English',
                                helperText:
                                    'Blank uses the native translation')),
                        TextField(
                            controller: ta,
                            maxLength: UiScreenConfig.textLimit(key),
                            maxLines: key.endsWith('title') ? 2 : 4,
                            decoration:
                                const InputDecoration(labelText: 'தமிழ்')),
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () {
                          try {
                            UiScreenConfig.parse(
                                config.name,
                                {
                                  ...config.toJson(),
                                  'copy': {
                                    ...config.copy,
                                    key: {'en': en.text, 'ta': ta.text},
                                  }
                                },
                                extended: true);
                            Navigator.pop(ctx, true);
                          } on FormatException catch (e) {
                            update(() => error = e.message);
                          }
                        },
                        child: const Text('Save draft'))
                  ],
                )));
    if (result == true) {
      final copy = {
        ...config.copy,
        key: {'en': en.text, 'ta': ta.text}
      };
      _change('copy', copy);
    }
    await Future<void>.delayed(const Duration(milliseconds: 350));
    en.dispose();
    ta.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Native ${config.name} screen',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text(
            'Drag sections to change their visual order. Required controls stay available. '
            'Onboarding step order, verification, privacy, sign-out and deletion behavior are controlled by the app.'),
        const SizedBox(height: 12),
        for (final setting in {
          'density': ['comfortable', 'compact'],
          'surface': ['plain', 'outlined'],
          'alignment': ['start', 'center'],
          'accent': ['brand', 'blue', 'indigo', 'teal'],
        }.entries)
          Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DropdownButtonFormField<String>(
                key: ValueKey(
                    '${config.name}:${setting.key}:${config.toJson()[setting.key]}'),
                initialValue: config.toJson()[setting.key] as String,
                decoration: InputDecoration(labelText: setting.key),
                items: [
                  for (final value in setting.value)
                    DropdownMenuItem(value: value, child: Text(value))
                ],
                onChanged: (value) {
                  if (value != null) _change(setting.key, value);
                },
              )),
        DropdownButtonFormField<String>(
            key:
                ValueKey('vertical:${config.name}:${config.verticalAlignment}'),
            initialValue: config.verticalAlignment,
            decoration:
                const InputDecoration(labelText: 'Vertical content alignment'),
            items: [
              for (final v in ['start', 'center', 'end', 'space_between'])
                DropdownMenuItem(value: v, child: Text(v))
            ],
            onChanged: (v) {
              final layout = {...config.layout, 'vertical_alignment': v};
              _change('layout', layout);
            }),
        for (final setting in {
          'gap': [0.0, 32.0, config.gap],
          'padding': [12.0, 32.0, config.horizontalPadding],
          'max_width': [320.0, 720.0, config.maxWidth],
          'logo_width': [120.0, 300.0, config.logoWidth],
          'radius': [8.0, 32.0, config.radius]
        }.entries)
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${setting.key}: ${setting.value[2].round()}'),
            Slider(
                min: setting.value[0],
                max: setting.value[1],
                value: setting.value[2],
                onChanged: (v) => _change('layout',
                    {...config.layout, setting.key: v.roundToDouble()})),
          ]),
        ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: config.order.length,
            onReorderItem: (oldIndex, newIndex) {
              final order = config.order.toList();
              order.insert(newIndex, order.removeAt(oldIndex));
              _change('order', order);
            },
            itemBuilder: (ctx, i) {
              final id = config.order[i];
              final optional =
                  UiScreenConfig.optional[config.name]!.contains(id) || (config.name == 'login' && id == 'footer');
              return ListTile(
                  key: ValueKey('${config.name}:$id'),
                  contentPadding: const EdgeInsets.only(right: 44),
                  title: Text(id),
                  subtitle: Text(optional
                      ? 'Optional presentation'
                      : 'Required native section'),
                  leading: optional
                      ? Switch(
                          value: config.shows(id),
                          onChanged: (visible) {
                            final hidden = config.hidden.toList();
                            if (visible) {
                              hidden.remove(id);
                            } else {
                              hidden.add(id);
                            }
                            _change('hidden', hidden);
                          })
                      : const Icon(Icons.lock_outline));
            }),
        if (config.name == 'login') ...[
          const Text('Primary login choices · all methods remain available'),
          ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: config.methodOrder.length,
              onReorderItem: (oldIndex, newIndex) {
                final order = config.methodOrder.toList();
                order.insert(newIndex, order.removeAt(oldIndex));
                _change('method_order', order);
              },
              itemBuilder: (ctx, i) => ListTile(
                  key: ValueKey('method:${config.methodOrder[i]}'),
                  title: Text(config.methodOrder[i]),
                  contentPadding: const EdgeInsets.only(right: 44))),
        ],
        const SizedBox(height: 12),
        const Text(
            'English / Tamil text · blank values keep native translations'),
        for (final key in UiScreenConfig.textKeys[config.name]!)
          ListTile(
              title: Text(key.replaceAll('_', ' ')),
              subtitle: Text(config.copy[key]?['en']?.isNotEmpty == true
                  ? config.copy[key]!['en']!
                  : 'Native translation'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _editCopy(context, key)),
      ]);
}
