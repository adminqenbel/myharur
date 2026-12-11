import 'dart:async';
import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/error_reporter.dart';
import '../../core/services/supabase_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/ui.dart';
import '../../core/widgets/ui_runtime_scope.dart';
import '../common/language_switch.dart';
import 'otp_signin_page.dart';
import '../runtime/runtime_features.dart';

// ==============================================================================
// AUTH PAGE: two clearly separate paths.
//   Google and email/phone OTP create or resume an account. Username passwords can be added afterwards.
//   Sign in:  Google, or @username + password (for accounts that set a password).
// OTP delivery and verification are configured on the server.
// ==============================================================================
class AuthPage extends StatefulWidget {
  /// True when opened from "Add another account": shows a close button and closes itself once a
  /// different account is signed in.
  final bool addingAccount;
  final bool previewRegister;
  final bool previewOtherMethods;
  final VoidCallback? onGuest;
  const AuthPage(
      {super.key,
      this.addingAccount = false,
      this.onGuest,
      this.previewRegister = false,
      this.previewOtherMethods = false});

  /// Bumped by the failure page's "Use username instead" to jump to the username form.
  static final ValueNotifier<int> showUsernameIntent = ValueNotifier<int>(0);

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> with WidgetsBindingObserver {
  final _username = TextEditingController();
  final _password = TextEditingController();
  int _tab = 0; // 0 = sign in, 1 = register
  bool _obscure = true;
  bool _googleBusy = false;
  bool _usernameBusy = false;
  bool _awaitingBrowser = false;
  bool _otherMethods = false;
  Timer? _timeout;
  String? _error;
  late final String _startedAs = AuthService.currentProfile.id;

  @override
  void initState() {
    super.initState();
    if (UiRuntimeScope.isPreview(context)) {
      _tab = widget.previewRegister ? 1 : 0;
      _otherMethods = widget.previewOtherMethods;
    }
    WidgetsBinding.instance.addObserver(this);
    AuthPage.showUsernameIntent.addListener(_onUsernameIntent);
    if (widget.addingAccount) {
      AuthNotifier.instance.addListener(_onAccountChanged);
    }
  }

  /// Add-account mode: a different person is now signed in, so this page is done.
  void _onAccountChanged() {
    final id = AuthService.currentProfile.id;
    if (!mounted || id == 'guest' || id == _startedAs) return;
    AuthNotifier.instance.removeListener(_onAccountChanged);
    Navigator.of(context).maybePop();
    AppErrors.restart(); // fresh screens for the new account
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AuthPage.showUsernameIntent.removeListener(_onUsernameIntent);
    AuthNotifier.instance.removeListener(_onAccountChanged);
    _timeout?.cancel();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _onUsernameIntent() => setState(() {
        _tab = 0;
        _otherMethods = true;
        _error = null;
      });

  /// Coming back from the Google browser without a session means the person cancelled or it failed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_awaitingBrowser) return;
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (!mounted || !_awaitingBrowser || AuthService.isAuthenticated) return;
      _awaitingBrowser = false;
      _timeout?.cancel();
      setState(() => _googleBusy = false);
      AuthService.reportFailure(AuthFailureReason.cancelled);
    });
  }

  Future<void> _google() async {
    if (UiRuntimeScope.isPreview(context)) return;
    setState(() {
      _googleBusy = true;
      _error = null;
    });
    final launched = await AuthService.signInWithGoogle();
    if (!mounted) return;
    if (!launched) {
      setState(() => _googleBusy = false);
      AuthService.reportFailure(AuthFailureReason.failed);
      return;
    }
    _awaitingBrowser = true;
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 120), () {
      if (!mounted || AuthService.isAuthenticated) return;
      _awaitingBrowser = false;
      setState(() => _googleBusy = false);
      AuthService.reportFailure(AuthFailureReason.timeout);
    });
    // the browser is open now; the busy state ends when the session arrives or the person comes back
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _googleBusy = false);
    });
  }

  void _openOtp(bool isPhone) {
    if (UiRuntimeScope.isPreview(context)) return;
    Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => OtpSignInPage(isPhone: isPhone)));
  }

  Future<void> _usernameSignIn() async {
    if (UiRuntimeScope.isPreview(context)) return;
    final t = context.t;
    final u = _username.text.trim();
    final p = _password.text;
    if (u.isEmpty || p.isEmpty) {
      setState(() => _error = t.wrongCredentials);
      return;
    }
    setState(() {
      _usernameBusy = true;
      _error = null;
    });
    final result = await AuthService.signInWithUsername(u, p);
    if (!mounted) return;
    setState(() {
      _usernameBusy = false;
      _error = switch (result) {
        UsernameLoginResult.ok => null,
        UsernameLoginResult.invalid => t.wrongCredentials,
        UsernameLoginResult.tooManyAttempts => t.tooManyAttempts(
            (AuthService.lastRetryAfterSeconds / 60).ceil().clamp(1, 999)),
        UsernameLoginResult.locked =>
          AuthService.lockedPermanently || AuthService.lockedUntil == null
              ? t.passwordLoginOff
              : t.passwordLoginPaused(
                  DateFormat.MMMd(Localizations.localeOf(context).languageCode)
                      .add_jm()
                      .format(AuthService.lockedUntil!)),
        UsernameLoginResult.network => t.authNetwork,
        UsernameLoginResult.error => t.authFailedBody,
      };
      if (result != UsernameLoginResult.ok) _password.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final ui = UiRuntimeScope.screen(context, 'login');
    final configured =
        SupabaseConfig.isConfigured && !UiRuntimeScope.isPreview(context);
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
          child: Column(children: [
        Padding(
            padding: EdgeInsets.fromLTRB(
                ui.horizontalPadding, 12, ui.horizontalPadding, 0),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  widget.addingAccount
                      ? IconButton(
                          tooltip: t.closeAction,
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.of(context).maybePop())
                      : const SizedBox.shrink(),
                  const LanguageSwitch(width: 168),
                ])),
        if (!SupabaseConfig.isConfigured)
          Padding(
              padding: const EdgeInsets.all(12),
              child: Banner2(
                  icon: Icons.cloud_off_rounded,
                  text: t.noBackend,
                  color: AppColors.warning)),
        Expanded(
            child: LayoutBuilder(
                builder: (context, c) => SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.symmetric(
                          horizontal: ui.horizontalPadding),
                      child: Center(
                        child: ConstrainedBox(
                            constraints: BoxConstraints(
                                minHeight: c.maxHeight, maxWidth: ui.maxWidth),
                            child: Column(
                                mainAxisAlignment: ui.mainAlignment,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const RuntimeSlot('login_before'),
                                  RuntimeScreenBlocks(config: ui, children: {
                                    'brand': Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 18),
                                        child: Center(
                                            child: BrandLogo(
                                                width: ui.logoWidth))),
                                    'intro': Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          if (_tab == 1) ...[
                                            Text(
                                                ui.label(
                                                    context,
                                                    'register_title',
                                                    t.registerWelcome),
                                                textAlign: ui.textAlign,
                                                style: AppTextStyles.title3),
                                            const SizedBox(height: 8)
                                          ],
                                          Text(
                                              _tab == 0
                                                  ? ui.label(
                                                      context,
                                                      'signin_subtitle',
                                                      t.signInExplain)
                                                  : ui.label(
                                                      context,
                                                      'register_subtitle',
                                                      t.registerExplain),
                                              textAlign: ui.textAlign,
                                              style: AppTextStyles.subheadline
                                                  .copyWith(
                                                      color: AppColors
                                                          .secondaryLabel)),
                                        ]),
                                    'methods': Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          SegmentedPill(
                                              labels: [
                                                t.tabSignIn,
                                                t.tabRegister
                                              ],
                                              selected: _tab,
                                              onChanged: (i) => setState(() {
                                                    _tab = i;
                                                    _otherMethods = false;
                                                    _error = null;
                                                  })),
                                          const SizedBox(height: 18),
                                          AnimatedSize(
                                              duration: MediaQuery
                                                      .disableAnimationsOf(
                                                          context)
                                                  ? Duration.zero
                                                  : const Duration(
                                                      milliseconds: 260),
                                              curve: Curves.easeOutCubic,
                                              alignment: Alignment.topCenter,
                                              child: _methodButtons(
                                                  context, configured)),
                                        ]),
                                    if (widget.onGuest != null)
                                      'guest': Center(
                                          child: TextButton(
                                              onPressed: widget.onGuest,
                                              style: TextButton.styleFrom(
                                                  foregroundColor:
                                                      context.appColors.secondaryLabel,
                                                  textStyle:
                                                      AppTextStyles.caption1,
                                                  minimumSize:
                                                      const Size(48, 40),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 12,
                                                      vertical: 8)),
                                              child: Text(t.browseAsGuest))),
                                    'notice': RuntimeScreenNotice(config: ui),
                                    'footer': Padding(
                                        padding: const EdgeInsets.only(
                                            top: 4, bottom: 14),
                                        child: Text(t.authFooter,
                                            textAlign: TextAlign.center,
                                            style: AppTextStyles.caption2)),
                                  }),
                                  const RuntimeSlot('login_after'),
                                  if (_error != null)
                                    Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 16),
                                        child: Text(_error!,
                                            textAlign: TextAlign.center,
                                            style: AppTextStyles.footnote
                                                .copyWith(
                                                    color: AppColors.danger))),
                                ])),
                      ),
                    ))),
      ])),
    );
  }

  Widget _methodButtons(BuildContext context, bool configured) {
    final t = context.t;
    final ui = UiRuntimeScope.screen(context, 'login');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final method in ui.methodOrder)
        Padding(
            key: ValueKey(method),
            padding: const EdgeInsets.only(bottom: 10),
            child: switch (method) {
              'google' => _GoogleButton(
                  label:
                      _tab == 0 ? t.continueWithGoogle : t.registerWithGoogle,
                  loading: _googleBusy,
                  onTap: configured ? _google : null),
              'email' => _OtpButton(
                  label: t.continueWithEmail,
                  icon: Icons.mail_outline_rounded,
                  onTap: configured ? () => _openOtp(false) : null),
              _ => _otherSignInMethods(context, configured,
                  includeUsername: _tab == 0),
            }),
    ]);
  }

  Widget _usernameFields(BuildContext context, bool configured) {
    final t = context.t;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _orDivider(t.orDivider),
      TextField(
        controller: _username,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.username],
        decoration:
            InputDecoration(labelText: t.usernameField, prefixText: '@'),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _password,
        obscureText: _obscure,
        autofillHints: const [AutofillHints.password],
        onSubmitted: (_) => _usernameSignIn(),
        decoration: InputDecoration(
          labelText: t.password,
          suffixIcon: IconButton(
            icon: Icon(
                _obscure
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                color: context.appColors.tertiaryLabel),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
      ),
      const SizedBox(height: 14),
      PrimaryButton(
          label: t.usernameSignIn,
          color: UiRuntimeScope.screen(context, 'login').colorFor(context),
          loading: _usernameBusy,
          onPressed: configured ? _usernameSignIn : null),
      const SizedBox(height: 10),
      Text(t.noPasswordYet,
          textAlign: TextAlign.center, style: AppTextStyles.caption1),
    ]);
  }

  Widget _otherSignInMethods(BuildContext context, bool configured,
      {bool includeUsername = true}) {
    final t = context.t;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(
          child: TextButton.icon(
        onPressed: () => setState(() => _otherMethods = !_otherMethods),
        icon: Icon(
            _otherMethods
                ? Icons.expand_less_rounded
                : Icons.expand_more_rounded,
            size: 18),
        label: Text(t.otherSignInMethods),
      )),
      if (_otherMethods) ...[
        _OtpButton(
            label: t.continueWithPhone,
            icon: Icons.sms_outlined,
            onTap: configured ? () => _openOtp(true) : null),
        if (includeUsername) _usernameFields(context, configured),
      ],
    ]);
  }

  Widget _orDivider(String label) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(children: [
          const Expanded(child: Divider()),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(label, style: AppTextStyles.caption1)),
          const Expanded(child: Divider()),
        ]),
      );
}

/// Same visual language as [_GoogleButton] (full width, white, one line) so every sign-in option
/// reads as a single family of choices rather than Google getting special treatment.
class _OtpButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  const _OtpButton({required this.label, required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      haptic: true,
      scale: 0.98,
      child: Opacity(
        opacity: onTap == null ? 0.5 : 1,
        child: SoftShadow(
          radius: 17,
          shadows: const [
            BoxShadow(
                color: Color(0x14000000), blurRadius: 16, offset: Offset(0, 4))
          ],
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration:
                ShapeDecoration(color: context.appColors.card, shape: squircle(17)),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon,
                      size: 22,
                      color: UiRuntimeScope.screen(context, 'login')
                          .colorFor(context)),
                  const SizedBox(width: 12),
                  Flexible(
                      child: Text(label,
                          style: AppTextStyles.headline,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GoogleButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback? onTap;
  const _GoogleButton({required this.label, required this.loading, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: loading ? null : onTap,
      haptic: true,
      scale: 0.98,
      child: Opacity(
        opacity: onTap == null ? 0.5 : 1,
        child: SoftShadow(
          radius: 17,
          shadows: const [
            BoxShadow(
                color: Color(0x14000000), blurRadius: 16, offset: Offset(0, 4))
          ],
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration:
                ShapeDecoration(color: context.appColors.card, shape: squircle(17)),
            child: Center(
              child: loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.2))
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ShaderMask(
                          shaderCallback: (r) => const SweepGradient(
                            colors: [
                              Color(0xFF4285F4),
                              Color(0xFF34A853),
                              Color(0xFFFBBC05),
                              Color(0xFFEA4335),
                              Color(0xFF4285F4)
                            ],
                            startAngle: -0.4,
                            endAngle: 5.9,
                          ).createShader(r),
                          child: const Text('G',
                              style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 25,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                  height: 1)),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                            child: Text(label,
                                style: AppTextStyles.headline,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis)),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
