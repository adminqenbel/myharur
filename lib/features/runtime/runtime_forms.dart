import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import '../../core/models/runtime_manifest.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/supabase_config.dart';
import '../../core/widgets/ui.dart';
import '../../core/widgets/ui_runtime_scope.dart';
import 'runtime_features.dart';

// Small, account-scoped memory drafts survive node reordering/reparenting.
// Answers never enter the public runtime cache or logs.
final _drafts = <String, Map<String, dynamic>>{};
String _uuid() {
  final r = Random.secure();
  final b = List.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final s = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
}

class RuntimeForm extends StatefulWidget {
  final Map<String, dynamic> node;
  final String pageId;
  const RuntimeForm({super.key, required this.node, required this.pageId});
  @override
  State<RuntimeForm> createState() => _RuntimeFormState();
}

class _RuntimeFormState extends State<RuntimeForm> {
  final _form = GlobalKey<FormState>();
  final _controllers = <String, TextEditingController>{};
  late final String _owner = AuthService.currentProfile.id;
  late final String _key = '$_owner:${widget.pageId}:${widget.node['id']}';
  late Map<String, dynamic> _values;
  late String _request;
  bool _busy = false, _sent = false;
  String? _error;
  bool get _calculator => widget.node['type'] == 'calculator';

  @override
  void initState() {
    super.initState();
    final draft = _drafts.remove(_key);
    _values = Map<String, dynamic>.from(draft?['values'] ?? {});
    _request = draft?['request'] ?? _uuid();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _change(String id, Object? v) {
    setState(() {
      _values[id] = v;
      _error = null;
      _sent = false;
    });
    _drafts.remove(_key);
    _drafts[_key] = {
      'values': Map<String, dynamic>.from(_values),
      'request': _request
    };
    while (_drafts.length > 8) {
      _drafts.remove(_drafts.keys.first);
    }
  }

  String? _validate(Map<String, dynamic> f, Object? value) {
    final empty = value == null || value is String && value.trim().isEmpty;
    if (f['required'] == true &&
        (empty || f['type'] == 'check' && value != true)) {
      return 'Required';
    }
    if (empty) return null;
    if (f['type'] == 'number') {
      final n =
          value is num ? value.toDouble() : double.tryParse(value.toString());
      if (n == null ||
          !n.isFinite ||
          n < (f['min'] ?? -1000000) ||
          n > (f['max'] ?? 1000000)) {
        return 'Enter a number within the allowed range';
      }
    } else if (value is String) {
      if (value.runes.length > (f['max_length'] ?? 200)) {
        return 'This answer is too long';
      }
      if (f['type'] == 'email' &&
          !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value)) {
        return 'Enter a valid email';
      }
      if (f['type'] == 'phone' &&
          !RegExp(r'^\+?[0-9]{10,15}$').hasMatch(value)) {
        return 'Enter a valid phone number';
      }
      if (f['type'] == 'date') {
        final d = DateTime.tryParse(value);
        if (d == null ||
            !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) ||
            d.toIso8601String().substring(0, 10) != value) {
          return 'Use YYYY-MM-DD';
        }
      }
    }
    return null;
  }

  Future<void> _submit() async {
    if (_busy || UiRuntimeScope.isPreview(context)) return;
    if (!_form.currentState!.validate()) return;
    if (!AuthService.isAuthenticated ||
        !AuthService.currentProfile.isOnboardingComplete ||
        AuthService.currentProfile.id != _owner) {
      return;
    }
    final fields = widget.node['fields'] as List;
    final answers = <String, dynamic>{};
    for (final f in fields) {
      final v = _values[f['id']];
      if (v == null || v is String && v.trim().isEmpty) continue;
      answers[f['id']] = f['type'] == 'number'
          ? num.parse(v.toString())
          : v is String
              ? v.trim()
              : v;
    }
    if (utf8.encode(jsonEncode(answers)).length > 8192) {
      setState(() => _error = 'Answers are too large');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = SupabaseConfig.client;
      if (client == null) throw StateError('Offline');
      await client.rpc('submit_runtime_form', params: {
        'p_actor': _owner,
        'p_page': widget.pageId,
        'p_form': widget.node['id'],
        'p_answers': answers,
        'p_request': _request,
      }).timeout(const Duration(seconds: 12));
      _drafts.remove(_key);
      if (mounted) {
        setState(() {
          _sent = true;
          _request = _uuid();
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not submit. Your input is still here. Check the connection or updated form requirements, then retry.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fields = widget.node['fields'] as List;
    final preview = UiRuntimeScope.isPreview(context);
    final numbers = <String, double>{};
    for (final f in fields) {
      final n = double.tryParse('${_values[f['id']]}');
      if (n != null && _validate(f, _values[f['id']]) == null) {
        numbers[f['id']] = n;
      }
    }
    final result = _calculator
        ? RuntimeManifest.calculate(widget.node['expression'], numbers)
        : null;
    return AppCard(
        child: Form(
            key: _form,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                      runtimeText(context, widget.node['text'],
                          _calculator ? 'Calculator' : 'Form'),
                      style: Theme.of(context).textTheme.titleLarge),
                  if (widget.node['subtitle'] != null)
                    Text(runtimeText(context, widget.node['subtitle'])),
                  const SizedBox(height: 12),
                  for (final raw in fields) _field(raw, preview),
                  if (_calculator)
                    Text(result == null ? '—' : result.toStringAsFixed(2),
                        style: Theme.of(context).textTheme.headlineMedium)
                  else if (!AuthService.isAuthenticated ||
                      !AuthService.currentProfile.isOnboardingComplete)
                    TextButton(
                        onPressed: preview
                            ? null
                            : () => openRuntimeAction(context,
                                {'type': 'native', 'target': 'signin'}),
                        child: const Text('Sign in to submit'))
                  else ...[
                    const Text(
                        'Your answers will be shared with the MyHarur team.'),
                    const SizedBox(height: 12),
                    PrimaryButton(
                        label: _sent ? 'Submitted' : 'Submit',
                        loading: _busy,
                        onPressed: preview || _sent ? null : _submit),
                  ],
                  if (_error != null)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error))),
                ])));
  }

  Widget _field(Map<String, dynamic> f, bool preview) {
    final id = f['id'] as String;
    final label = runtimeText(context, f['label']);
    if (f['type'] == 'check') {
      return FormField<bool>(
          key: ValueKey(id),
          initialValue: _values[id] == true,
          validator: (v) => _validate(f, v),
          builder: (state) => Column(children: [
                CheckboxListTile(
                    title: Text(label),
                    value: _values[id] == true,
                    onChanged: preview
                        ? null
                        : (v) {
                            _change(id, v);
                            state.didChange(v);
                          }),
                if (state.hasError)
                  Text(state.errorText!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
              ]));
    }
    if (f['type'] == 'choice') {
      final options = f['options'] as List;
      final value = options.any((o) => o['value'] == _values[id])
          ? _values[id] as String?
          : null;
      return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<String>(
            key: ValueKey('$id:${options.map((o) => o['value']).join(',')}'),
            initialValue: value,
            decoration: InputDecoration(labelText: label),
            isExpanded: true,
            items: [
              for (final o in options)
                DropdownMenuItem(
                    value: o['value'],
                    child: Text(runtimeText(context, o['label'])))
            ],
            validator: (v) => _validate(f, v),
            onChanged: preview ? null : (v) => _change(id, v),
          ));
    }
    final controller = _controllers.putIfAbsent(
        id, () => TextEditingController(text: _values[id]?.toString()));
    return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          key: ValueKey(id),
          controller: controller,
          readOnly: preview,
          maxLength: f['max_length'] ?? 200,
          minLines: 1,
          maxLines: f['type'] == 'paragraph' ? 4 : 1,
          keyboardType: f['type'] == 'number'
              ? const TextInputType.numberWithOptions(
                  decimal: true, signed: true)
              : f['type'] == 'email'
                  ? TextInputType.emailAddress
                  : f['type'] == 'phone'
                      ? TextInputType.phone
                      : TextInputType.text,
          decoration: InputDecoration(
              labelText: label,
              hintText: f['type'] == 'date' ? 'YYYY-MM-DD' : null),
          validator: (v) => _validate(f, v),
          onChanged: (v) => _change(id, v),
        ));
  }
}
