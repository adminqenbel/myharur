import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/models/runtime_manifest.dart';
import '../../core/services/runtime_assets.dart';
import '../../core/services/supabase_config.dart';

class RuntimeWorkbench extends StatefulWidget {
  final RuntimeManifest manifest;
  final ValueChanged<RuntimeManifest> onChanged;
  const RuntimeWorkbench(
      {super.key, required this.manifest, required this.onChanged});
  @override
  State<RuntimeWorkbench> createState() => _RuntimeWorkbenchState();
}

class _RuntimeWorkbenchState extends State<RuntimeWorkbench> {
  bool _busy = false;
  String? _error;
  void _change(Map<String, dynamic> data) {
    try {
      widget.onChanged(RuntimeManifest.parse(data));
      setState(() => _error = null);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _json() async {
    final ctrl = TextEditingController(
        text: const JsonEncoder.withIndent('  ')
            .convert(widget.manifest.toJson()));
    String? error;
    final saved = await showDialog<RuntimeManifest>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
                  title: const Text('Feature / navigation document'),
                  content: SizedBox(
                      width: 680,
                      child: SingleChildScrollView(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                        const Text(
                            'Compose supported components and actions. Unknown code, endpoints and settings are rejected.'),
                        if (error != null)
                          Text(error!,
                              style: TextStyle(
                                  color: Theme.of(ctx).colorScheme.error)),
                        TextField(
                            controller: ctrl,
                            minLines: 12,
                            maxLines: 22,
                            maxLength: 65536,
                            style: const TextStyle(
                                fontFamily: 'monospace', fontSize: 12)),
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () {
                          try {
                            Navigator.pop(ctx,
                                RuntimeManifest.parse(jsonDecode(ctrl.text)));
                          } on FormatException catch (e) {
                            update(() => error = e.message);
                          }
                        },
                        child: const Text('Validate and save draft'))
                  ],
                )));
    if (saved != null && mounted) widget.onChanged(saved);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    ctrl.dispose();
  }

  Future<void> _logo() async {
    final image = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (image == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await image.readAsBytes();
      if (bytes.length > 1048576 || bytes.length < 12) {
        throw const FormatException('Choose a PNG, JPG or WebP up to 1 MiB.');
      }
      final ext = bytes[0] == 137 && bytes[1] == 80
          ? 'png'
          : bytes[0] == 255 && bytes[1] == 216
              ? 'jpg'
              : String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
                      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP'
                  ? 'webp'
                  : null;
      if (ext == null) throw const FormatException('Unsupported image type');
      final hash = sha256.convert(bytes).toString();
      final path = '$hash.$ext';
      final client = SupabaseConfig.client;
      if (client == null) throw StateError('Offline');
      try {
        await client.storage.from('ui-runtime-assets').uploadBinary(path, bytes,
            fileOptions: FileOptions(
                contentType: ext == 'jpg' ? 'image/jpeg' : 'image/$ext',
                cacheControl: '31536000',
                upsert: false));
      } on StorageException catch (e) {
        if (e.statusCode != '409') rethrow;
      }
      final data = widget.manifest.toJson();
      data['assets']['brand_logo'] = {
        'kind': 'image',
        'path': path,
        'sha256': hash,
        'bytes': bytes.length
      };
      data['branding']['logo'] = 'brand_logo';
      data['branding']['splash'] = 'fade';
      final next = RuntimeManifest.parse(data);
      await RuntimeAssets.instance.warm(next, preview: true);
      if (mounted) widget.onChanged(next);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Upload failed. Use an image up to 1 MiB and a super-admin MFA session.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _template(String kind) {
    final d = widget.manifest.toJson();
    final id = 'feature_${DateTime.now().microsecondsSinceEpoch}';
    final node = switch (kind) {
      'FAQ' => {
          'id': 'faq',
          'type': 'accordion',
          'items': [
            {
              'title': {'en': 'Question'},
              'body': {'en': 'Answer'}
            }
          ]
        },
      'Form' => {
          'id': 'registration',
          'type': 'form',
          'text': {'en': 'Registration'},
          'fields': [
            {
              'id': 'name',
              'type': 'text',
              'label': {'en': 'Name'},
              'required': true,
              'max_length': 100
            },
            {
              'id': 'message',
              'type': 'paragraph',
              'label': {'en': 'Message'},
              'required': false,
              'max_length': 500
            }
          ]
        },
      'Calculator' => {
          'id': 'calculator',
          'type': 'calculator',
          'text': {'en': 'Quantity calculator'},
          'fields': [
            {
              'id': 'quantity',
              'type': 'number',
              'label': {'en': 'Quantity'},
              'required': true,
              'min': 0,
              'max': 1000
            }
          ],
          'expression': {
            'op': 'multiply',
            'args': [
              {'field': 'quantity'},
              {'const': 10}
            ]
          }
        },
      'Live news' => {'id': 'feed', 'type': 'collection', 'source': 'news'},
      _ => {
          'id': 'directory',
          'type': 'grid',
          'columns': 2,
          'children': [
            {
              'id': 'first',
              'type': 'card',
              'text': {'en': 'Directory item'},
              'children': [
                {
                  'id': 'description',
                  'type': 'text',
                  'text': {'en': 'Details'}
                },
                {
                  'id': 'open',
                  'type': 'button',
                  'text': {'en': 'Open'},
                  'action': {'type': 'native', 'target': 'support'}
                }
              ]
            }
          ]
        },
    };
    (d['pages'] as List).add({
      'id': id,
      'title': {'en': kind},
      'icon': 'features',
      'audience': 'member',
      'enabled': false,
      'nodes': [node]
    });
    _change(d);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.manifest;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('App runtime',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      SwitchListTile(
          title: const Text('Enable remote runtime'),
          subtitle: const Text('Turn off for bundled native defaults.'),
          value: m.enabled,
          onChanged: (v) {
            final d = m.toJson();
            d['enabled'] = v;
            _change(d);
          }),
      if (_error != null)
        Text(_error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
      const Text(
          'Branding · public managed assets, verified hashes and offline cache'),
      Wrap(spacing: 8, children: [
        OutlinedButton.icon(
            onPressed: _busy ? null : _logo,
            icon: const Icon(Icons.image_outlined),
            label: const Text('Upload logo')),
        TextButton(
            onPressed: () {
              final d = m.toJson();
              d['branding']['logo'] = null;
              d['branding']['font'] = null;
              _change(d);
            },
            child: const Text('Use bundled logo / font'))
      ]),
      for (final setting in {
        'palette': ['blue', 'indigo', 'teal'],
        'background': ['grouped', 'white', 'blue_tint'],
        'motion': ['full', 'reduced']
      }.entries)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: DropdownButtonFormField<String>(
                key: ValueKey('${setting.key}:${m.theme[setting.key]}'),
                initialValue: m.theme[setting.key],
                decoration: InputDecoration(labelText: setting.key),
                items: [
                  for (final v in setting.value)
                    DropdownMenuItem(value: v, child: Text(v))
                ],
                onChanged: (v) {
                  final d = m.toJson();
                  d['theme'][setting.key] = v;
                  _change(d);
                })),
      DropdownButtonFormField<String>(
          key: ValueKey('splash:${m.branding['splash']}'),
          initialValue: m.branding['splash'],
          decoration: const InputDecoration(labelText: 'Splash animation'),
          items: [
            for (final v in ['none', 'fade', 'write'])
              DropdownMenuItem(value: v, child: Text(v))
          ],
          onChanged: (v) {
            final d = m.toJson();
            d['branding']['splash'] = v;
            _change(d);
          }),
      const SizedBox(height: 16),
      Text('New feature pages · ${m.pages.length}/6'),
      const Text(
          'Templates start disabled. Edit their text, fields, actions and enabled flag in the validated document, then preview and publish.'),
      Wrap(spacing: 8, children: [
        for (final kind in [
          'FAQ',
          'Directory',
          'Form',
          'Calculator',
          'Live news'
        ])
          OutlinedButton(
              onPressed: m.pages.length >= 6 ? null : () => _template(kind),
              child: Text('+ $kind'))
      ]),
      for (final p in m.pages)
        SwitchListTile(
            title: Text(RuntimeManifest.text(p['title'], 'en', p['id'])),
            subtitle: Text('${p['audience']} · ${p['id']}'),
            value: p['enabled'],
            onChanged: (v) {
              final d = m.toJson();
              (d['pages'] as List)
                  .firstWhere((x) => x['id'] == p['id'])['enabled'] = v;
              _change(d);
            }),
      const SizedBox(height: 12),
      FilledButton.tonal(
          onPressed: _json,
          child: const Text('Edit feature, navigation and asset document')),
      const SizedBox(height: 12),
      const Text(
          '17 native components · 6 feature pages · 8 insertion points · native feeds, forms and safe calculators. '
          'No script engine or WebView. Native permissions, authentication providers and OS launcher icons require an APK.'),
    ]);
  }
}
