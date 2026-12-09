import 'package:flutter/material.dart';
import '../../core/services/alerts_service.dart';
import '../../core/services/news_service.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/feature_flag_service.dart';
import '../../core/widgets/ui.dart';
import '../../core/widgets/ui_runtime_scope.dart';
import 'runtime_features.dart';
import 'runtime_forms.dart';

/// A small native component registry, built lazily by each feature page.
class RuntimeNodes extends StatelessWidget {
  final List<dynamic> nodes;
  final String pageId;
  const RuntimeNodes({super.key, required this.nodes, this.pageId = ''});
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final n in nodes)
          Padding(
              key: ValueKey('$pageId:${n['id']}'),
              padding: const EdgeInsets.only(bottom: 12),
              child: _node(context, n))
      ]);

  Widget _node(BuildContext context, Map<String, dynamic> n) {
    final text = runtimeText(context, n['text']);
    final child =
        RuntimeNodes(nodes: n['children'] ?? const [], pageId: pageId);
    final theme = Theme.of(context);
    switch (n['type']) {
      case 'text':
        return Text(text,
            style: switch (n['style']) {
              'title' => theme.textTheme.headlineSmall,
              'caption' => theme.textTheme.bodySmall,
              _ => theme.textTheme.bodyLarge,
            });
      case 'image':
        return RuntimeImage(
            assetId: n['image'], height: 180, fit: BoxFit.contain);
      case 'icon':
        return Icon(runtimeIcon(n['value']),
            size: 32, color: theme.colorScheme.primary);
      case 'button':
        return PrimaryButton(
            label: text.isEmpty ? 'Open' : text,
            onPressed: UiRuntimeScope.isPreview(context)
                ? null
                : () => openRuntimeAction(context, n['action']));
      case 'card':
        return AppCard(
            onTap: n['action'] == null || UiRuntimeScope.isPreview(context)
                ? null
                : () => openRuntimeAction(context, n['action']),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (text.isNotEmpty)
                    Text(text, style: theme.textTheme.titleLarge),
                  child
                ]));
      case 'column':
        return child;
      case 'row':
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final c in n['children'] ?? const [])
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: RuntimeNodes(nodes: [c], pageId: pageId)))
        ]);
      case 'grid':
        final children = n['children'] as List? ?? const [];
        return LayoutBuilder(builder: (ctx, c) {
          final requested = n['columns'] as int? ?? 2;
          final columns = c.maxWidth < 360 && requested > 2 ? 2 : requested;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final v in children)
              SizedBox(
                  width: (c.maxWidth - 12 * (columns - 1)) / columns,
                  child: RuntimeNodes(nodes: [v], pageId: pageId))
          ]);
        });
      case 'divider':
        return const Divider();
      case 'spacer':
        return SizedBox(height: (n['space'] as num?)?.toDouble() ?? 16);
      case 'notice':
        return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(16)),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(text, style: theme.textTheme.titleMedium),
                  if (n['subtitle'] != null)
                    Text(runtimeText(context, n['subtitle']))
                ]));
      case 'accordion':
        return Column(children: [
          for (final item in n['items'] as List)
            ExpansionTile(
                title: Text(runtimeText(context, item['title'])),
                children: [
                  Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(runtimeText(context, item['body'])))
                ])
        ]);
      case 'collection':
        return _RuntimeCollection(source: n['source']);
      case 'form':
      case 'calculator':
        return RuntimeForm(node: n, pageId: pageId);
      case 'metric':
        return AppCard(
            child: Column(children: [
          Text('${n['value']}', style: theme.textTheme.headlineLarge),
          Text(text)
        ]));
      default:
        return const SizedBox.shrink();
    }
  }
}

class _RuntimeCollection extends StatefulWidget {
  final String source;
  const _RuntimeCollection({required this.source});
  @override
  State<_RuntimeCollection> createState() => _RuntimeCollectionState();
}

class _RuntimeCollectionState extends State<_RuntimeCollection> {
  late Future<List<Map<String, dynamic>>> _data;
  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  @override
  void didUpdateWidget(covariant _RuntimeCollection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) _data = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    if (widget.source == 'news') {
      final rows = await NewsService.fetch(limit: 6);
      return [
        for (final a in rows ?? [])
          {
            'title': a.title,
            'body': a.source ?? '',
            'action': {'type': 'external', 'target': a.url}
          }
      ];
    }
    // Public guests retain their existing news/weather access boundary.
    if (!AuthService.isAuthenticated) return [];
    if (['events', 'jobs'].contains(widget.source) &&
        !FeatureFlagService.isEnabled(widget.source)) {
      return [];
    }
    final rows = await AlertsService.fetchFeedAlerts(
        limit: 6,
        kind: widget.source == 'events'
            ? 'event'
            : widget.source == 'jobs'
                ? 'job'
                : 'report');
    return [
      for (final a in rows ?? [])
        {
          'title': a.title,
          'body': a.body,
          'action': {'type': 'native', 'target': widget.source}
        }
    ];
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<Map<String, dynamic>>>(
          future: _data,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final rows = s.data ?? [];
            if (rows.isEmpty) {
              return const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('No items available.'));
            }
            return Column(children: [
              for (final row in rows)
                ListTile(
                    title: Text(row['title'],
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text(row['body'],
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: UiRuntimeScope.isPreview(context)
                        ? null
                        : () => openRuntimeAction(context, row['action']))
            ]);
          });
}
