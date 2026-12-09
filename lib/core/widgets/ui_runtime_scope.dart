import 'package:flutter/material.dart';
import '../models/ui_runtime_config.dart';
import '../models/ui_screen_config.dart';
import '../services/ui_runtime_service.dart';
import '../theme/app_theme.dart';

/// Lives above the Navigator, so OTP routes also receive live presentation data.
class UiRuntimeScope extends InheritedNotifier<UiRuntimeService> {
  final UiRuntimeConfig? configOverride;
  final bool preview;
  UiRuntimeScope(
      {super.key,
      UiRuntimeService? service,
      this.configOverride,
      this.preview = false,
      required super.child})
      : super(notifier: service ?? UiRuntimeService.instance);

  static UiRuntimeConfig configOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<UiRuntimeScope>();
    return scope?.configOverride ??
        scope?.notifier?.current.config ??
        UiRuntimeService.instance.current.config;
  }

  static UiScreenConfig screen(BuildContext context, String name) =>
      configOf(context).screen(name);
  static bool isPreview(BuildContext context) =>
      context.getInheritedWidgetOfExactType<UiRuntimeScope>()?.preview ?? false;

  @override
  bool updateShouldNotify(UiRuntimeScope oldWidget) =>
      configOverride != oldWidget.configOverride ||
      preview != oldWidget.preview ||
      super.updateShouldNotify(oldWidget);
}

extension UiScreenPresentation on UiScreenConfig {
  String label(BuildContext context, String key, String fallback) =>
      text(key, Localizations.localeOf(context).languageCode, fallback);
  TextAlign get textAlign =>
      alignment == 'center' ? TextAlign.center : TextAlign.start;
  Color get color => switch (accent) {
        'indigo' => const Color(0xFF4B3DBB),
        'teal' => const Color(0xFF006B60),
        _ => AppColors.primary,
      };
}

/// Stable block keys retain native form/controller state across remote reorders.
/// Preview absorbs child taps while the surrounding scroll view still scrolls.
class RuntimeScreenBlocks extends StatelessWidget {
  final UiScreenConfig config;
  final Map<String, Widget> children;
  const RuntimeScreenBlocks(
      {super.key, required this.config, required this.children});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final id in config.order)
            if (config.shows(id) && children.containsKey(id))
              RuntimeScreenBlock(
                  key: ValueKey('${config.name}:$id'),
                  config: config,
                  child: children[id]!),
        ],
      );
}

class RuntimeScreenBlock extends StatelessWidget {
  final UiScreenConfig config;
  final Widget child;
  const RuntimeScreenBlock(
      {super.key, required this.config, required this.child});
  @override
  Widget build(BuildContext context) => AbsorbPointer(
        absorbing: UiRuntimeScope.isPreview(context),
        child: Container(
          margin: EdgeInsets.only(
              bottom: config.name == 'account' ? 0 : (config.compact ? 8 : 16)),
          padding: config.surface == 'outlined'
              ? const EdgeInsets.all(12)
              : EdgeInsets.zero,
          decoration: config.surface == 'outlined'
              ? BoxDecoration(
                  border: Border.all(color: config.color.withValues(alpha: .3)),
                  borderRadius: BorderRadius.circular(18),
                  color: AppColors.card)
              : null,
          child: Theme(
            data: Theme.of(context).copyWith(
              colorScheme:
                  Theme.of(context).colorScheme.copyWith(primary: config.color),
              textButtonTheme: TextButtonThemeData(
                  style: Theme.of(context).textButtonTheme.style?.copyWith(
                      foregroundColor: WidgetStatePropertyAll(config.color))),
            ),
            child: child,
          ),
        ),
      );
}

class RuntimeScreenNotice extends StatelessWidget {
  final UiScreenConfig config;
  const RuntimeScreenNotice({super.key, required this.config});
  @override
  Widget build(BuildContext context) {
    final title = config.label(context, 'notice_title', '');
    final body = config.label(context, 'notice_body', '');
    if (title.isEmpty && body.isEmpty) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(
          color: config.color.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(16)),
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (title.isNotEmpty)
              Text(title,
                  style: AppTextStyles.headline, textAlign: config.textAlign),
            if (body.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(body,
                      style: AppTextStyles.callout,
                      textAlign: config.textAlign)),
          ])),
    );
  }
}
