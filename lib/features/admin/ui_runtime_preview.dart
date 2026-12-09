import 'package:flutter/material.dart';
import '../../core/models/ui_runtime_config.dart';
import '../../core/widgets/ui_runtime_scope.dart';
import '../account/account_page.dart';
import '../auth/auth_page.dart';
import '../auth/otp_signin_page.dart';
import '../home/home_page.dart';
import '../onboarding/onboarding_page.dart';
import '../../core/theme/runtime_theme.dart';
import '../runtime/runtime_features.dart';

class UiRuntimePreview extends StatefulWidget {
  final UiRuntimeConfig config;
  final String screen;
  const UiRuntimePreview(
      {super.key, required this.config, required this.screen});
  @override
  State<UiRuntimePreview> createState() => _UiRuntimePreviewState();
}

class _UiRuntimePreviewState extends State<UiRuntimePreview> {
  String? _feature;
  int _step = 1;
  String _login = 'entry';
  @override
  Widget build(BuildContext context) => UiRuntimeScope(
      configOverride: widget.config,
      preview: true,
      child: Theme(
          data: buildRuntimeTheme(Theme.of(context), widget.config.manifest),
          child: Scaffold(
            appBar: AppBar(title: Text('Draft preview · ${widget.screen}')),
            body: Column(children: [
              if (widget.screen == 'runtime' &&
                  widget.config.manifest.pages.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.all(12),
                    child: DropdownButtonFormField<String>(
                        initialValue: _feature ??
                            widget.config.manifest.pages.first['id'],
                        items: [
                          for (final p in widget.config.manifest.pages)
                            DropdownMenuItem<String>(
                                value: p['id'], child: Text('${p['id']}'))
                        ],
                        onChanged: (v) => setState(() => _feature = v))),
              if (widget.screen == 'onboarding')
                Padding(
                    padding: const EdgeInsets.all(12),
                    child: DropdownButtonFormField<int>(
                      initialValue: _step,
                      decoration:
                          const InputDecoration(labelText: 'Preview step'),
                      items: [
                        for (var i = 1; i <= 4; i++)
                          DropdownMenuItem(value: i, child: Text('Step $i'))
                      ],
                      onChanged: (v) => setState(() => _step = v!),
                    )),
              if (widget.screen == 'login')
                Padding(
                    padding: const EdgeInsets.all(12),
                    child: DropdownButtonFormField<String>(
                      initialValue: _login,
                      decoration:
                          const InputDecoration(labelText: 'Preview page'),
                      items: [
                        for (final v in [
                          'entry',
                          'register',
                          'other',
                          'email',
                          'phone'
                        ])
                          DropdownMenuItem(value: v, child: Text(v))
                      ],
                      onChanged: (v) => setState(() => _login = v!),
                    )),
              const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                      'Read-only preview · account actions and form submissions are disabled')),
              Expanded(
                  child: switch (widget.screen) {
                'login' => ['entry', 'register', 'other'].contains(_login)
                    ? AuthPage(
                        key: ValueKey(_login),
                        onGuest: () {},
                        previewRegister: _login == 'register',
                        previewOtherMethods: _login == 'other')
                    : OtpSignInPage(
                        key: ValueKey(_login), isPhone: _login == 'phone'),
                'onboarding' =>
                  OnboardingPage(key: ValueKey(_step), previewStep: _step),
                'account' => const AccountPage(),
                'runtime' => widget.config.manifest.pages.isEmpty
                    ? const Center(
                        child: Text('Add a feature template to preview it.'))
                    : RuntimeFeaturePage(
                        pageId: _feature ??
                            widget.config.manifest.pages.first['id']),
                _ => HomePage(runtimeOverride: widget.config),
              }),
            ]),
          )));
}
