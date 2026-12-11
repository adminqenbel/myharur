import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'features/local_hub/local_data.dart';
import 'features/local_hub/local_home.dart';
import 'features/local_hub/local_inbox.dart';
import 'package:flutter/services.dart';
import 'core/l10n/locale_controller.dart';
import 'core/services/alerts_service.dart';
import 'core/services/auth_service.dart';
import 'core/services/error_reporter.dart';
import 'core/services/feature_flag_service.dart';
import 'core/services/push_service.dart';
import 'core/services/supabase_config.dart';
import 'core/services/weather_service.dart';
import 'core/services/ui_runtime_service.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/runtime_theme.dart';
import 'core/theme/theme_controller.dart';
import 'core/widgets/ui_runtime_scope.dart';
import 'features/runtime/runtime_features.dart';
import 'core/widgets/ui.dart';
import 'features/account/account_page.dart';
import 'features/account/notifications_page.dart';
import 'features/alerts/submit_alert_page.dart';
import 'features/auth/auth_page.dart';
import 'features/errors/error_pages.dart';
import 'features/home/home_page.dart';
import 'features/moderation/moderation_page.dart';
import 'features/news/news_page.dart';
import 'features/onboarding/onboarding_page.dart';
import 'features/reports/reports_page.dart';
import 'features/security/force_password_page.dart';
import 'features/security/mfa_pages.dart';
import 'features/security/suspended_page.dart';
import 'features/splash/splash_gate.dart';
import 'features/update/update_gate.dart';
import 'features/weather/weather_page.dart';

// ==============================================================================
// MAIN ENTRY POINT
// Every uncaught error is caught here: a widget that fails to build shows a small friendly box,
// uncaught async errors are reported (redacted) instead of crashing, and a crash loop shows the
// crash page with Restart / Report.
// ==============================================================================
Future<void> main() async {
  await runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    _installErrorHandlers();

    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

    await Future.wait([
      LocaleController.instance.load(),
      ThemeController.instance.load(),
      warmBrandLogo(),
      LocalTown.load(),
    ]);
    await SupabaseConfig.initialize();
    await UiRuntimeService.instance.initialize();
    AuthService.init();
    unawaited(FeatureFlagService
        .loadFlags()); // fail-safe defaults; don't delay first paint
    unawaited(WeatherService.fetch(LocalTown.selected.value));

    runApp(const UiRuntimeHost(child: AppRoot()));
  }, (error, stack) => AppErrors.handle(error, stack));
}

void _installErrorHandlers() {
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    AppErrors.handle(details.exception, details.stack,
        screen: details.library ?? '');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    AppErrors.handle(error, stack);
    return true; // handled: do not crash the process
  };
  // In release a broken widget shows a small neutral box instead of Flutter's red error screen.
  ErrorWidget.builder =
      (details) => kDebugMode ? ErrorWidget(details) : const FriendlyErrorBox();
}

// ==============================================================================
// ROOT: "Restart" rebuilds everything under a fresh key.
// ==============================================================================
class AppRoot extends StatelessWidget {
  const AppRoot({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppErrors.restartCount,
      builder: (context, n, _) =>
          KeyedSubtree(key: ValueKey(n), child: const MyHarurApp()),
    );
  }
}

class MyHarurApp extends StatelessWidget {
  const MyHarurApp({super.key});

  /// Routes that belong to the OAuth return trip must not be treated as "not found".
  static bool _isSignInReturn(String? name) {
    final uri = Uri.tryParse(name ?? '');
    if (uri == null) return false;
    if (uri.hasScheme) {
      return uri.scheme == 'com.myharur.app' &&
          uri.host == 'login-callback' &&
          (uri.path.isEmpty || uri.path == '/');
    }
    return !uri.hasAuthority &&
        (uri.path.isEmpty ||
            uri.path == '/' ||
            uri.path == '/login-callback' ||
            uri.path == '/app' ||
            uri.path == '/app/');
  }

  @override
  Widget build(BuildContext context) {
    final manifest = UiRuntimeScope.configOf(context).manifest;
    return ListenableBuilder(
      listenable: Listenable.merge([LocaleController.instance, ThemeController.instance]),
      builder: (context, _) => MaterialApp(
        onGenerateTitle: (ctx) => AppLocalizations.of(ctx).appName,
        debugShowCheckedModeBanner: false,
        theme: buildRuntimeTheme(AppTheme.light, manifest),
        darkTheme: buildRuntimeTheme(AppTheme.dark, manifest),
        themeMode: ThemeController.instance.value,
        scrollBehavior: const BouncingScrollBehavior(),
        locale: LocaleController.instance.locale,
        supportedLocales: LocaleController.supported,
        localizationsDelegates: AppLocalizations.localizationsDelegates,

        // The crash page sits above everything (including dialogs and other routes).
        builder: (context, child) => ValueListenableBuilder<CrashInfo?>(
          valueListenable: AppErrors.crash,
          builder: (context, info, _) => info == null
              ? MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                      textScaler: RuntimeTextScaler(
                          MediaQuery.textScalerOf(context),
                          (manifest.theme['text_scale'] as num).toDouble()),
                      disableAnimations:
                          MediaQuery.disableAnimationsOf(context) ||
                              manifest.theme['motion'] == 'reduced'),
                  child: AnnotatedRegion<SystemUiOverlayStyle>(
                    value: AppTheme.overlayStyle(Theme.of(context).brightness),
                    child: child ?? const SizedBox.shrink(),
                  ))
              : CrashPage(info: info),
        ),

        home: const SplashGate(child: UpdateGate(child: _AuthShell())),
        onGenerateRoute: (settings) => MaterialPageRoute(
          settings: settings,
          builder: (_) => _isSignInReturn(settings.name)
              ? const UpdateGate(child: _AuthShell())
              : const NotFoundPage(),
        ),
      ),
    );
  }
}

// ==============================================================================
// AUTH SHELL: sign-in, sign-in failure, onboarding, two-factor gates, then the app
// ==============================================================================
class _AuthShell extends StatefulWidget {
  const _AuthShell();

  @override
  State<_AuthShell> createState() => _AuthShellState();
}

class _AuthShellState extends State<_AuthShell> {
  bool _browsing = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(
          [AuthNotifier.instance, AuthService.failure, AuthService.mfa, FeatureFlagService.changes]),
      builder: (context, _) {
        final failure = AuthService.failure.value;
        if (!AuthService.isAuthenticated) {
          if (failure != null) {
            return AuthFailurePage(
              reason: failure,
              onUseUsername: () {
                AuthService.clearFailure();
                AuthPage.showUsernameIntent.value++;
              },
            );
          }
          if (_browsing) {
            final t = context.t;
            final local = FeatureFlagService.isEnabled('local_hub');
            final publicFeatures = UiRuntimeScope.configOf(context)
                .manifest
                .pages
                .any((p) => p['enabled'] == true && p['audience'] == 'public');
            return DefaultTabController(
              key: ValueKey((local, publicFeatures)),
              length: 2 + (local ? 1 : 0) + (publicFeatures ? 1 : 0),
              child: Scaffold(
                appBar: AppBar(
                  actions: [
                    TextButton(
                        onPressed: () => setState(() => _browsing = false),
                        child: Text(t.tabSignIn))
                  ],
                  bottom: TabBar(tabs: [
                    if (local) Tab(text: lt(context, 'Explore', 'ஆராயுங்கள்')),
                    Tab(text: t.newsTitle),
                    Tab(text: t.weatherTitle),
                    if (publicFeatures)
                      Tab(
                          text: Localizations.localeOf(context).languageCode ==
                                  'ta'
                              ? 'சேவைகள்'
                              : 'Features')
                  ]),
                ),
                body: TabBarView(children: [
                  if (local)
                    ListView(children: [
                      Builder(
                        builder: (tabContext) => LocalHome(
                          onNews: () => DefaultTabController.of(tabContext).animateTo(1),
                          onSignIn: () {
                            Navigator.of(context).popUntil((route) => route.isFirst);
                            setState(() => _browsing = false);
                          },
                        ),
                      ),
                    ]),
                  const NewsPage(headlinesOnly: true),
                  const WeatherPage(),
                  if (publicFeatures) const RuntimeFeaturesPage()
                ]),
              ),
            );
          }
          return AuthPage(onGuest: () => setState(() => _browsing = true));
        }
        if (!AuthService.currentProfile.isActive &&
            !AuthService.currentProfile.isGuest) {
          return const SuspendedPage();
        }
        if (AuthService.currentProfile.mustChangePassword) {
          return const ForcePasswordPage();
        }
        if (!AuthService.currentProfile.isOnboardingComplete) {
          return const OnboardingPage();
        }

        // Two-factor: admins must have it; anyone who has enrolled must pass the code check.
        final mfa = AuthService.mfa.value;
        if (mfa == MfaStatus.unknown) {
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        }
        if (mfa == MfaStatus.unavailable) {
          return Scaffold(
              body: Center(
                  child: TextButton(
                      onPressed: AuthService.refreshMfa,
                      child: Text(context.t.retry))));
        }
        if (mfa == MfaStatus.needsChallenge) return const MfaChallengePage();
        if (mfa == MfaStatus.notEnrolled &&
            AuthService.currentProfile.requiresMfa) {
          return const MfaEnrollPage(mandatory: true);
        }

        return const TownShell();
      },
    );
  }
}

// ==============================================================================
// TOWN SHELL: Home | News | Add | Reports | (Review, staff only) | Account
// Pages are built lazily on first visit and then kept alive (scroll positions survive).
// ==============================================================================
enum AppTab { home, news, weather, reports, review, account, features }

class TownShell extends StatefulWidget {
  const TownShell({super.key});
  static _TownShellState? _active;

  /// Lets a page (e.g. a "See all" link on Home) switch tabs.
  static void goTo(BuildContext context, AppTab tab, {String? reportKind}) =>
      (context.findAncestorStateOfType<_TownShellState>() ?? _active)
          ?._select(tab, reportKind: reportKind);

  @override
  State<TownShell> createState() => _TownShellState();
}

class _TownShellState extends State<TownShell> {
  AppTab _tab = AppTab.home;
  final Set<AppTab> _visited = {AppTab.home};
  int _pending = 0;
  String _reportsKind = 'report';
  int _reportsRequest = 0;
  int _reportRevision = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    TownShell._active = this;
    _refreshPending();
    _timer =
        Timer.periodic(const Duration(seconds: 90), (_) => _refreshPending());
    PushService.openReportsRequests.addListener(_openReports);
    PushService.openLocalRequest.addListener(_openLocal);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openLocal();
    });
    // ask once, a few seconds in, so it never competes with the first screen
    Future<void>.delayed(const Duration(seconds: 6), () {
      if (mounted) maybeAskAboutNotifications(context);
    });
  }

  @override
  void dispose() {
    if (identical(TownShell._active, this)) TownShell._active = null;
    _timer?.cancel();
    PushService.openReportsRequests.removeListener(_openReports);
    PushService.openLocalRequest.removeListener(_openLocal);
    super.dispose();
  }

  /// A tapped notification lands on the Reports tab.
  void _openReports() => _select(AppTab.reports);

  void _openLocal() {
    final id = PushService.openLocalRequest.value;
    if (id == null || !mounted) return;
    PushService.openLocalRequest.value = null;
    unawaited(openLocalNotification(context, id));
  }

  Future<void> _refreshPending() async {
    if (!AuthService.currentProfile.isStaff) {
      if (_pending != 0 && mounted) setState(() => _pending = 0);
      return;
    }
    final n = await AlertsService.pendingCount();
    if (mounted && n != _pending) setState(() => _pending = n);
  }

  void _select(AppTab tab, {String? reportKind}) {
    if (tab == AppTab.review && !AuthService.currentProfile.isStaff) return;
    if (tab == AppTab.weather) {
      unawaited(openLocalWeather(context));
      return;
    }
    final order =
        UiRuntimeScope.configOf(context).manifest.navigation['order'] as List;
    if (tab != AppTab.review && !order.contains(tab.name)) {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => Scaffold(
              appBar: AppBar(title: Text(tab.name)), body: _page(tab))));
      return;
    }
    if (tab == _tab && reportKind == null) return;
    setState(() {
      _tab = tab;
      _visited.add(tab);
      if (tab == AppTab.reports && reportKind != null) {
        _reportsKind = reportKind;
        _reportsRequest++;
      }
    });
    if (tab == AppTab.review) _refreshPending();
  }

  Future<void> _addReport() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
        fullscreenDialog: true, builder: (_) => const SubmitAlertPage()));
    if (!mounted) return;
    setState(() => _reportRevision++);
    unawaited(_refreshPending());
  }

  Widget _page(AppTab tab) => switch (tab) {
        AppTab.home => HomePage(reportRevision: _reportRevision),
        AppTab.news => const NewsPage(),
        AppTab.weather => const WeatherPage(),
        AppTab.reports => ReportsPage(
            key: ValueKey(_reportsRequest),
            initialKind: _reportsKind,
            reportRevision: _reportRevision),
        AppTab.review => const ModerationPage(asTab: true),
        AppTab.account => const AccountPage(),
        AppTab.features => const RuntimeFeaturesPage(),
      };

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return ListenableBuilder(
      listenable:
          AuthNotifier.instance, // roles can change while the app is open
      builder: (context, _) {
        final staff = AuthService.currentProfile.isStaff;
        final navigation = UiRuntimeScope.configOf(context).manifest.navigation;
        final tabs = <AppTab>[
          for (final name in navigation['order'] as List)
            if (name != AppTab.weather.name)
              AppTab.values.firstWhere((t) => t.name == name)
        ];
        if (staff) tabs.insert(tabs.indexOf(AppTab.account), AppTab.review);
        final current = tabs.contains(_tab) ? _tab : AppTab.home;

        TabSpec nativeSpec(AppTab tab) => switch (tab) {
              AppTab.features => TabSpec(
                  Localizations.localeOf(context).languageCode == 'ta'
                      ? 'சேவைகள்'
                      : 'Features',
                  Icons.widgets_outlined,
                  Icons.widgets_rounded),
              AppTab.home =>
                TabSpec(t.tabHome, Icons.home_outlined, Icons.home_rounded),
              AppTab.news => TabSpec(
                  t.tabNews, Icons.newspaper_outlined, Icons.newspaper_rounded),
              AppTab.weather => TabSpec(
                  t.tabWeather, Icons.cloud_outlined, Icons.cloud_rounded),
              AppTab.reports => TabSpec(t.tabReports, Icons.campaign_outlined,
                  Icons.campaign_rounded),
              AppTab.review => TabSpec(t.tabReview, Icons.fact_check_outlined,
                  Icons.fact_check_rounded,
                  badge: _pending),
              AppTab.account => TabSpec(t.tabAccount,
                  Icons.person_outline_rounded, Icons.person_rounded),
            };

        TabSpec spec(AppTab tab) {
          final base = nativeSpec(tab);
          final label =
              runtimeText(context, navigation['labels'][tab.name], base.label);
          return TabSpec(label, base.icon, base.activeIcon, badge: base.badge);
        }

        return Scaffold(
          extendBody: true,
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: FadeOnChange(
            token: current,
            child: IndexedStack(
              index: tabs.indexOf(current),
              children: [
                for (final tab in tabs)
                  _visited.contains(tab) ? _page(tab) : const SizedBox.shrink()
              ],
            ),
          ),
          bottomNavigationBar: AppTabBar(
            selected: tabs.indexOf(current),
            tabs: [for (final tab in tabs) spec(tab)],
            onTap: (i) => _select(tabs[i]),
            onAdd: _addReport,
            addTooltip: t.report,
          ),
        );
      },
    );
  }
}
