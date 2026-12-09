import 'package:flutter/material.dart';
import '../../core/models/runtime_manifest.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/feature_flag_service.dart';
import '../../core/services/ui_runtime_service.dart';
import '../../core/services/runtime_assets.dart';
import '../../core/util/safe_launch.dart';
import '../../core/widgets/ui_runtime_scope.dart';
import '../auth/auth_page.dart';
import '../alerts/submit_alert_page.dart';
import '../support/support_bot_page.dart';
import '../account/notifications_page.dart';
import '../../main.dart' show TownShell, AppTab;
import 'runtime_nodes.dart';

String runtimeText(BuildContext context, Object? text,
        [String fallback = '']) =>
    RuntimeManifest.text(
        text, Localizations.localeOf(context).languageCode, fallback);

IconData runtimeIcon(String? name) => switch (name) {
      'home' => Icons.home_rounded,
      'news' => Icons.newspaper_rounded,
      'weather' => Icons.cloud_rounded,
      'reports' => Icons.campaign_rounded,
      'account' => Icons.person_rounded,
      'help' => Icons.help_outline,
      'place' => Icons.place_outlined,
      'event' => Icons.event,
      'work' => Icons.work_outline,
      'school' => Icons.school_outlined,
      'heart' => Icons.favorite_outline,
      'phone' => Icons.phone_outlined,
      'info' => Icons.info_outline,
      _ => Icons.widgets_outlined,
    };

bool runtimePageVisible(Map<String, dynamic> p) =>
    p['enabled'] == true &&
    (p['audience'] == 'public' ||
        p['audience'] == 'member' &&
            AuthService.isAuthenticated &&
            AuthService.currentProfile.isOnboardingComplete ||
        p['audience'] == 'staff' && AuthService.currentProfile.isStaff);

Future<void> openRuntimeAction(
    BuildContext context, Map<String, dynamic>? action) async {
  if (action == null || UiRuntimeScope.isPreview(context)) return;
  final target = action['target'] as String? ?? '';
  switch (action['type']) {
    case 'external':
      await safeLaunch(target);
      return;
    case 'refresh':
      await UiRuntimeService.instance.refresh(force: true);
      await FeatureFlagService.refresh();
      return;
    case 'page':
      final pages = UiRuntimeScope.configOf(context).manifest.pages;
      if (!pages.any((p) => p['id'] == target && runtimePageVisible(p))) return;
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => RuntimeFeaturePage(pageId: target)));
      return;
    case 'native':
      if (!['home', 'news', 'weather', 'features', 'signin'].contains(target) &&
          AuthService.isAuthenticated &&
          !AuthService.currentProfile.isOnboardingComplete) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Complete your account setup first.')));
        return;
      }
      if (!['home', 'news', 'weather', 'features', 'signin'].contains(target) &&
          !AuthService.isAuthenticated) {
        await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => const AuthPage(addingAccount: true)));
        return;
      }
      if (target == 'signin') {
        await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => const AuthPage(addingAccount: true)));
        return;
      }
      if (target == 'features') {
        await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const RuntimeFeaturesPage()));
        return;
      }
      if (target == 'report') {
        await Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const SubmitAlertPage()));
        return;
      }
      if (target == 'support') {
        await Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const SupportBotPage()));
        return;
      }
      if (target == 'notifications') {
        await Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const NotificationsPage()));
        return;
      }
      if (['events', 'jobs'].contains(target) &&
          !FeatureFlagService.isEnabled(target)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('This service is currently unavailable.')));
        return;
      }
      final tab = switch (target) {
        'news' => AppTab.news,
        'weather' => AppTab.weather,
        'account' => AppTab.account,
        'reports' || 'events' || 'jobs' => AppTab.reports,
        _ => AppTab.home,
      };
      // Close runtime detail routes so the selected native tab is visible.
      final shell = context.findAncestorWidgetOfExactType<TownShell>();
      if (shell != null) {
        TownShell.goTo(context, tab,
            reportKind: target == 'events'
                ? 'event'
                : target == 'jobs'
                    ? 'job'
                    : null);
      } else {
        final nav = Navigator.of(context);
        nav.popUntil((route) => route.isFirst);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = nav.context;
          TownShell.goTo(ctx, tab,
              reportKind: target == 'events'
                  ? 'event'
                  : target == 'jobs'
                      ? 'job'
                      : null);
        });
      }
  }
}

class RuntimeImage extends StatelessWidget {
  final String assetId;
  final double? width, height;
  final BoxFit fit;
  final Widget fallback;
  const RuntimeImage(
      {super.key,
      required this.assetId,
      this.width,
      this.height,
      this.fit = BoxFit.contain,
      this.fallback = const SizedBox.shrink()});
  @override
  Widget build(BuildContext context) {
    final asset = UiRuntimeScope.configOf(context).manifest.assets[assetId];
    final bytes = RuntimeAssets.instance.bytesFor(asset);
    if (bytes == null) return fallback;
    return Image.memory(bytes,
        width: width,
        height: height,
        fit: fit,
        cacheWidth: 1024,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => fallback);
  }
}

class RuntimeSlot extends StatelessWidget {
  final String name;
  const RuntimeSlot(this.name, {super.key});
  @override
  Widget build(BuildContext context) {
    final nodes = UiRuntimeScope.configOf(context).manifest.slot(name);
    if (nodes.isEmpty) return const SizedBox.shrink();
    return Padding(
        padding: const EdgeInsets.all(16), child: RuntimeNodes(nodes: nodes));
  }
}

class RuntimeFeatureLinks extends StatelessWidget {
  const RuntimeFeatureLinks({super.key});
  @override
  Widget build(BuildContext context) {
    final pages = UiRuntimeScope.configOf(context)
        .manifest
        .pages
        .where((p) => runtimePageVisible(p))
        .toList();
    if (pages.isEmpty) return const SizedBox.shrink();
    return Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in pages)
            ActionChip(
                avatar: Icon(runtimeIcon(p['icon']), size: 20),
                label: Text(runtimeText(context, p['title'])),
                onPressed: () => openRuntimeAction(
                    context, {'type': 'page', 'target': p['id']})),
        ]));
  }
}

class RuntimeFeaturesPage extends StatelessWidget {
  const RuntimeFeaturesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final pages = UiRuntimeScope.configOf(context)
        .manifest
        .pages
        .where((p) => runtimePageVisible(p))
        .toList();
    return Scaffold(
        appBar: AppBar(
            title: Text(Localizations.localeOf(context).languageCode == 'ta'
                ? 'சேவைகள்'
                : 'Features')),
        body: pages.isEmpty
            ? const Center(
                child: Text('No additional features are available yet.'))
            : ListView(children: [
                for (final p in pages)
                  ListTile(
                      leading: Icon(runtimeIcon(p['icon'])),
                      title: Text(runtimeText(context, p['title'])),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => openRuntimeAction(
                          context, {'type': 'page', 'target': p['id']}))
              ]));
  }
}

class RuntimeFeaturePage extends StatelessWidget {
  final String pageId;
  const RuntimeFeaturePage({super.key, required this.pageId});
  @override
  Widget build(BuildContext context) {
    final pages = UiRuntimeScope.configOf(context).manifest.pages.where((p) =>
        p['id'] == pageId &&
        (UiRuntimeScope.isPreview(context) || runtimePageVisible(p)));
    if (pages.isEmpty) {
      return Scaffold(
          appBar: AppBar(),
          body: const Center(
              child: Text('This feature is currently unavailable.')));
    }
    final page = pages.first;
    return Scaffold(
        appBar: AppBar(title: Text(runtimeText(context, page['title']))),
        body: ListView(
            padding: const EdgeInsets.all(16),
            children: [RuntimeNodes(nodes: page['nodes'], pageId: pageId)]));
  }
}
