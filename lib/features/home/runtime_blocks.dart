import 'package:flutter/material.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/models/ui_runtime_config.dart';
import '../../core/theme/app_theme.dart';
import '../../main.dart' show AppTab, TownShell;

/// Fixed native destinations only. Remote UI cannot open arbitrary URLs/routes.
void openRuntimeAction(BuildContext context, String action) {
  final tab = switch (action) {
    'news' => AppTab.news,
    'weather' => AppTab.weather,
    'reports' => AppTab.reports,
    'account' => AppTab.account,
    _ => AppTab.home,
  };
  TownShell.goTo(context, tab);
}

String runtimeActionLabel(BuildContext context, String action) =>
    switch (action) {
      'news' => context.t.tabNews,
      'weather' => context.t.tabWeather,
      'reports' => context.t.tabReports,
      'account' => context.t.tabAccount,
      _ => context.t.tabHome,
    };

class RuntimeNotice extends StatelessWidget {
  final UiBlock block;
  const RuntimeNotice({super.key, required this.block});
  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    final color = switch (block.tone) {
      'warning' => AppColors.warning,
      'success' => AppColors.success,
      _ => AppColors.primary,
    };
    final body = block.localized(block.body, language, '');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: DecoratedBox(
        decoration: BoxDecoration(
            color: color.withValues(alpha: .09),
            borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(block.localized(block.title, language, ''),
                style: AppTextStyles.headline),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(body, style: AppTextStyles.body),
            ],
            if (block.action != null)
              TextButton(
                  onPressed: () => openRuntimeAction(context, block.action!),
                  child: Text(runtimeActionLabel(context, block.action!))),
          ]),
        ),
      ),
    );
  }
}

class RuntimeShortcuts extends StatelessWidget {
  final UiBlock block;
  const RuntimeShortcuts({super.key, required this.block});
  @override
  Widget build(BuildContext context) {
    final title = block.localized(
        block.title, Localizations.localeOf(context).languageCode, '');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title.isNotEmpty) ...[
          Text(title, style: AppTextStyles.title3),
          const SizedBox(height: 10),
        ],
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final action in block.shortcuts)
            ActionChip(
                label: Text(runtimeActionLabel(context, action)),
                onPressed: () => openRuntimeAction(context, action)),
        ]),
      ]),
    );
  }
}
