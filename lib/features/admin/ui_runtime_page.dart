import 'package:flutter/material.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/models/ui_runtime_config.dart';
import '../../core/services/supabase_config.dart';
import '../../core/services/ui_runtime_service.dart';
import '../../core/models/ui_screen_config.dart';
import 'ui_screen_editor.dart';
import 'ui_runtime_preview.dart';
import '../../core/models/runtime_manifest.dart';
import 'runtime_workbench.dart';
import 'runtime_submissions_page.dart';

/// Local drafts never affect other users until the server authorizes Publish.
class UiRuntimePage extends StatefulWidget {
  const UiRuntimePage({super.key});
  @override
  State<UiRuntimePage> createState() => _UiRuntimePageState();
}

class _UiRuntimePageState extends State<UiRuntimePage> {
  late List<UiBlock> _blocks;
  late Map<String, UiScreenConfig> _screens;
  late RuntimeManifest _manifest;
  String _screen = 'home';
  bool _compact = false;
  bool _busy = true;
  int _revision = 0;
  String? _error;
  String? _status;
  List<Map<String, dynamic>> _history = [];

  String tr(String en, String ta) =>
      LocaleController.instance.isTamil ? ta : en;

  @override
  void initState() {
    super.initState();
    _setDraft(UiRuntimeService.instance.current.config);
    _load();
  }

  void _setDraft(UiRuntimeConfig config) {
    _manifest = config.manifest;
    _blocks = config.blocks.toList();
    _screens = {
      for (final name in UiScreenConfig.names) name: config.screen(name)
    };
    _compact = config.compact;
  }

  UiRuntimeConfig _validated() => UiRuntimeConfig.parse(UiRuntimeConfig(
          compact: _compact,
          blocks: _blocks,
          screens: _screens,
          runtime: _manifest)
      .toJson());

  Future<void> _load() async {
    final fetched = await UiRuntimeService.instance.refresh(force: true);
    final ok = fetched && UiRuntimeService.instance.current.config.schema == 3;
    List<Map<String, dynamic>> history = [];
    try {
      final client = SupabaseConfig.client;
      if (client != null) {
        history = await client
            .from('ui_runtime_history_v3')
            .select('revision,document,note,created_at')
            .order('revision', ascending: false)
            .limit(10);
      }
    } catch (_) {/* The editor remains usable if history is unavailable. */}
    if (!mounted) return;
    setState(() {
      _busy = false;
      _revision = ok ? UiRuntimeService.instance.current.revision : 0;
      if (ok) _setDraft(UiRuntimeService.instance.current.config);
      _history = history;
      _error = ok
          ? null
          : tr('Cannot load the published layout. Retry before publishing.',
              'வெளியிடப்பட்ட அமைப்பை ஏற்ற முடியவில்லை. மீண்டும் முயலவும்.');
    });
  }

  Future<void> _publish() async {
    UiRuntimeConfig config;
    try {
      config = _validated();
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title:
                  Text(tr('Publish this layout?', 'இந்த அமைப்பை வெளியிடவா?')),
              content: Text(tr(
                  'Compatible apps will receive it within five minutes online. '
                      'You can restore a previous layout from History.',
                  'இணையத்தில் உள்ள ஆதரிக்கப்படும் செயலிகளுக்கு ஐந்து நிமிடங்களில் கிடைக்கும். பழைய அமைப்பை மீட்டெடுக்கலாம்.')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(context.t.cancel)),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(tr('Publish', 'வெளியிடு')))
              ],
            ));
    if (yes != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    try {
      final client = SupabaseConfig.client;
      if (client == null) throw StateError('Offline');
      await client.rpc('publish_ui_runtime_v3', params: {
        'p_expected_revision': _revision,
        'p_document': config.toJson(),
        'p_note': 'Published from MyHarur UI editor',
      });
      await UiRuntimeService.instance.refresh(force: true);
      await _load();
      if (mounted) {
        setState(() =>
            _status = tr('Layout published.', 'அமைப்பு வெளியிடப்பட்டது.'));
      }
    } catch (e) {
      if (!mounted) return;
      final message = e.toString();
      setState(() {
        _busy = false;
        _error = message.contains('revision_conflict')
            ? tr('Another layout was published. Reload before editing again.',
                'வேறு அமைப்பு வெளியிடப்பட்டுள்ளது. மீண்டும் ஏற்றவும்.')
            : message.contains('aal2_required') || message.contains('forbidden')
                ? tr(
                    'A super admin with a verified two-factor session must publish.',
                    'இரு கட்ட சரிபார்ப்புடன் உள்ள சூப்பர் நிர்வாகி வெளியிட வேண்டும்.')
                : tr(
                    'Publishing failed. Your draft is still here; check the connection and retry.',
                    'வெளியிட முடியவில்லை. வரைவு இங்கே உள்ளது; மீண்டும் முயலவும்.');
      });
    }
  }

  Future<void> _edit(int index) async {
    final block = _blocks[index];
    final en = TextEditingController(text: block.title['en']);
    final ta = TextEditingController(text: block.title['ta']);
    final bodyEn = TextEditingController(text: block.body['en']);
    final bodyTa = TextEditingController(text: block.body['ta']);
    var tone = block.tone;
    var action = block.action;
    var shortcuts = block.shortcuts.toSet();
    final save = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
              builder: (ctx, update) => AlertDialog(
                title: Text(block.type),
                content: SizedBox(
                    width: 440,
                    child: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      TextField(
                          controller: en,
                          maxLength: 80,
                          decoration: const InputDecoration(
                              labelText: 'Title · English')),
                      TextField(
                          controller: ta,
                          maxLength: 80,
                          decoration: const InputDecoration(
                              labelText: 'தலைப்பு · தமிழ்')),
                      if (block.type == 'notice') ...[
                        TextField(
                            controller: bodyEn,
                            maxLength: 600,
                            maxLines: 3,
                            decoration: const InputDecoration(
                                labelText: 'Message · English')),
                        TextField(
                            controller: bodyTa,
                            maxLength: 600,
                            maxLines: 3,
                            decoration: const InputDecoration(
                                labelText: 'செய்தி · தமிழ்')),
                        DropdownButtonFormField<String>(
                            initialValue: tone,
                            decoration:
                                const InputDecoration(labelText: 'Appearance'),
                            items: [
                              for (final v in ['info', 'success', 'warning'])
                                DropdownMenuItem(value: v, child: Text(v))
                            ],
                            onChanged: (v) => update(() => tone = v!)),
                        DropdownButtonFormField<String>(
                            initialValue: action ?? '',
                            decoration: const InputDecoration(
                                labelText: 'Open section'),
                            items: [
                              const DropdownMenuItem(
                                  value: '', child: Text('No action')),
                              for (final v in UiRuntimeConfig.actions)
                                DropdownMenuItem(value: v, child: Text(v))
                            ],
                            onChanged: (v) =>
                                update(() => action = v == '' ? null : v)),
                      ],
                      if (block.type == 'shortcuts')
                        for (final v in UiRuntimeConfig.actions)
                          CheckboxListTile(
                              title: Text(v),
                              value: shortcuts.contains(v),
                              onChanged: (checked) => update(() {
                                    if (checked == true) {
                                      shortcuts.add(v);
                                    } else {
                                      shortcuts.remove(v);
                                    }
                                  })),
                    ]))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(context.t.cancel)),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(tr('Save draft', 'வரைவைச் சேமி')))
                ],
              ),
            ));
    if (save == true && mounted) {
      setState(() {
        _blocks[index] = UiBlock(
            id: block.id,
            type: block.type,
            visible: block.visible,
            title: {'en': en.text, 'ta': ta.text},
            body: {'en': bodyEn.text, 'ta': bodyTa.text},
            tone: tone,
            action: action,
            shortcuts: shortcuts.toList());
        _status = null;
      });
    }
    // The dialog's route animation may still reference its controllers.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    en.dispose();
    ta.dispose();
    bodyEn.dispose();
    bodyTa.dispose();
  }

  void _preview() {
    try {
      final config = _validated();
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => UiRuntimePreview(config: config, screen: _screen)));
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('UI runtime', 'திரை அமைப்பு')), actions: [
          IconButton(
              tooltip: tr('Reload published layout', 'மீண்டும் ஏற்று'),
              onPressed: _busy
                  ? null
                  : () {
                      setState(() => _busy = true);
                      _load();
                    },
              icon: const Icon(Icons.refresh))
        ]),
        body: _busy
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(tr(
                      'Published revision $_revision · UI schema 3 · Build 17+',
                      'வெளியீடு $_revision · திரை அமைப்பு 3 · Build 17+')),
                  const SizedBox(height: 8),
                  Text(tr(
                      'Design home, login, onboarding and account pages. Blank text uses native translations. '
                          'Events and Jobs still require their feature switches. Drafts stay on this screen until published.',
                      'முகப்புப் பகுதிகளை மாற்றி அமைக்கலாம். காலித் தலைப்புக்கு இயல்பான மொழிபெயர்ப்பு பயன்படும். வெளியிடும் வரை வரைவு இங்கே மட்டுமே இருக்கும்.')),
                  if (_error != null)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(_error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error))),
                  if (_status != null)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(_status!)),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                      initialValue: _screen,
                      decoration:
                          const InputDecoration(labelText: 'Screen to design'),
                      items: [
                        for (final name in [
                          'home',
                          ...UiScreenConfig.names,
                          'runtime'
                        ])
                          DropdownMenuItem(value: name, child: Text(name))
                      ],
                      onChanged: (name) {
                        if (name != null) setState(() => _screen = name);
                      }),
                  const SizedBox(height: 16),
                  if (_screen == 'runtime') ...[
                    RuntimeWorkbench(
                        manifest: _manifest,
                        onChanged: (m) => setState(() => _manifest = m)),
                    TextButton(
                        onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) =>
                                    const RuntimeSubmissionsPage())),
                        child: const Text('View submitted forms')),
                  ] else if (_screen != 'home')
                    UiScreenEditor(
                        key: ValueKey(_screen),
                        config: _screens[_screen]!,
                        onChanged: (config) => setState(() {
                              _screens[_screen] = config;
                              _status = null;
                            }))
                  else ...[
                    SwitchListTile(
                        title: Text(tr('Compact spacing', 'குறைந்த இடைவெளி')),
                        value: _compact,
                        onChanged: (v) => setState(() {
                              _compact = v;
                              _status = null;
                            })),
                    ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _blocks.length,
                        onReorderItem: (oldIndex, newIndex) => setState(() {
                              _blocks.insert(
                                  newIndex, _blocks.removeAt(oldIndex));
                              _status = null;
                            }),
                        itemBuilder: (ctx, i) {
                          final b = _blocks[i];
                          return ListTile(
                              key: ValueKey(b.id),
                              contentPadding: const EdgeInsets.only(right: 44),
                              leading: Switch(
                                  value: b.visible,
                                  onChanged: (v) => setState(() {
                                        _blocks[i] = UiBlock(
                                            id: b.id,
                                            type: b.type,
                                            visible: v,
                                            title: b.title,
                                            body: b.body,
                                            tone: b.tone,
                                            action: b.action,
                                            shortcuts: b.shortcuts);
                                        _status = null;
                                      })),
                              trailing: ['notice', 'shortcuts'].contains(b.type)
                                  ? IconButton(
                                      tooltip:
                                          tr('Remove block', 'பகுதியை நீக்கு'),
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: () => setState(() {
                                            _blocks.removeAt(i);
                                            _status = null;
                                          }))
                                  : null,
                              title: Text(b.type),
                              subtitle: Text(b.title['en'] ?? b.id),
                              onTap: () => _edit(i));
                        }),
                    Wrap(spacing: 8, children: [
                      for (final type in ['notice', 'shortcuts'])
                        OutlinedButton(
                            onPressed: _blocks.length >= 12
                                ? null
                                : () => setState(() {
                                      _blocks.add(UiBlock(
                                          id:
                                              '${type}_${DateTime.now().microsecondsSinceEpoch}',
                                          type: type,
                                          title: type == 'notice'
                                              ? {'en': 'Announcement'}
                                              : {},
                                          shortcuts: type == 'shortcuts'
                                              ? ['news', 'weather']
                                              : []));
                                      _status = null;
                                    }),
                            child: Text('+ $type')),
                    ]),
                  ],
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(
                        child: OutlinedButton(
                            onPressed: _preview,
                            child: Text(tr('Preview', 'முன்னோட்டம்')))),
                    const SizedBox(width: 12),
                    Expanded(
                        child: FilledButton(
                            onPressed: _revision > 0 ? _publish : null,
                            child: Text(tr('Publish', 'வெளியிடு'))))
                  ]),
                  TextButton(
                      onPressed: () => setState(() {
                            _setDraft(UiRuntimeConfig.defaults);
                            _status = null;
                          }),
                      child: Text(tr('Load bundled layout as draft',
                          'இயல்பான அமைப்பை வரைவாக ஏற்று'))),
                  if (_history.isNotEmpty) ...[
                    const Divider(),
                    Text(tr(
                        'History · tap to restore as draft, then preview and publish',
                        'வரலாறு · வரைவாக மீட்டமைத்து வெளியிடவும்')),
                    for (final entry in _history)
                      ListTile(
                          title: Text('Revision ${entry['revision']}'),
                          subtitle:
                              Text('${entry['created_at']} · ${entry['note']}'),
                          onTap: () {
                            try {
                              final restored =
                                  UiRuntimeConfig.parse(entry['document']);
                              setState(() {
                                _setDraft(restored);
                                _status = tr('Previous layout loaded as draft.',
                                    'பழைய அமைப்பு வரைவாக ஏற்றப்பட்டது.');
                              });
                            } on FormatException catch (e) {
                              setState(() => _error = e.message);
                            }
                          }),
                  ],
                ],
              ),
      );
}
