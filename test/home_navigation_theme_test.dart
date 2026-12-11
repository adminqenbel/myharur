import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myharur/core/l10n/locale_controller.dart';
import 'package:myharur/core/models/user_profile.dart';
import 'package:myharur/core/models/weather.dart';
import 'package:myharur/core/services/auth_service.dart';
import 'package:myharur/core/services/feature_flag_service.dart';
import 'package:myharur/core/services/weather_service.dart';
import 'package:myharur/core/theme/app_theme.dart';
import 'package:myharur/core/theme/theme_controller.dart';
import 'package:myharur/core/widgets/ui.dart';
import 'package:myharur/features/account/account_page.dart';
import 'package:myharur/features/alerts/submit_alert_page.dart';
import 'package:myharur/features/local_hub/local_data.dart';
import 'package:myharur/features/weather/inline_weather.dart';
import 'package:myharur/features/weather/weather_page.dart';
import 'package:myharur/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget app(Widget home, {ThemeMode themeMode = ThemeMode.light}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      supportedLocales: LocaleController.supported,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: home,
    );

WeatherReport forecast(double temp) {
  final now = DateTime(2026, 12, 11, 10);
  return WeatherReport(
    current: CurrentWeather(
      time: now,
      temp: temp,
      feelsLike: temp,
      humidity: 64,
      precipitation: 0,
      windKmh: 6,
      code: 0,
      isDay: true,
    ),
    hourly: [
      HourlyPoint(time: now, temp: temp, rainChance: 0, code: 0, isDay: true)
    ],
    daily: [
      DailyPoint(
          date: now,
          code: 0,
          max: temp,
          min: 20,
          rainChance: 0,
          sunrise: now,
          sunset: now.add(const Duration(hours: 8)),
          uv: 4)
    ],
    fetchedAt: now,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'push_prompted_v1': true});
    ThemeController.instance.value = ThemeMode.system;
    AuthService.debugSetProfile(const UserProfile(
      id: 'resident',
      mmid: '1',
      username: '@resident',
      fullName: 'Resident',
      email: 'resident@example.test',
      onboardingState: 'COMPLETE',
    ));
    FeatureFlagService.debugSetFlags({'local_hub': true});
    LocalTown.selected.value = WeatherLocation.harur;
    WeatherService.debugPrime(WeatherLocation.harur, forecast(28));
    WeatherService.debugPrime(WeatherLocation.dharmapuri, forecast(25));
  });

  testWidgets('home shows inline, tappable weather and news above reports',
      (tester) async {
    await tester.pumpWidget(app(const TownShell()));
    await tester.pump();

    final town = find.text('Harur');
    final reading = find.textContaining('28°');
    expect(reading, findsOneWidget);
    expect(tester.getCenter(reading).dy, closeTo(tester.getCenter(town).dy, 1));
    expect(find.byType(InlineWeather), findsOneWidget);

    final news = find.text('Latest news');
    final reports = find.text('Latest reports');
    await tester.scrollUntilVisible(reports, 180,
        scrollable: find.byType(Scrollable).first);
    expect(tester.getTopLeft(news).dy, lessThan(tester.getTopLeft(reports).dy));

    await tester.ensureVisible(town);
    await tester.pump();
    await tester.tap(town);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dharmapuri').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('25°'), findsOneWidget);
    await tester.tap(find.byType(InlineWeather));
    await tester.pumpAndSettle();
    expect(
        tester.widget<WeatherPage>(find.byType(WeatherPage)).showBack, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets(
      'the floating bar overlays scrolling content and plus opens reports',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(app(const TownShell()));
    await tester.pump();
    await tester.pumpWidget(app(const TownShell(), themeMode: ThemeMode.dark));
    await tester.pumpAndSettle();

    final header = find.descendant(
      of: find.byType(LargeTitleSliver),
      matching: find.byWidgetPredicate((widget) => widget is DecoratedBox &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == AppPalette.dark.background),
    );
    expect(header, findsOneWidget);

    final bar = find.byType(AppTabBar);
    final pill =
        find.descendant(of: bar, matching: find.byType(BackdropFilter));
    final scroll = tester.getRect(find.byType(CustomScrollView).first);
    final pillRect = tester.getRect(pill);
    expect(pillRect.bottom, lessThan(scroll.bottom));
    expect(pillRect.left, greaterThan(scroll.left));
    final inset = tester.element(find.byType(CustomScrollView).first);
    expect(MediaQuery.paddingOf(inset).bottom,
        greaterThanOrEqualTo(AppTabBar.height));

    final add = find.descendant(of: bar, matching: find.byTooltip('Report'));
    expect(tester.getCenter(add).dx, closeTo(pillRect.center.dx, 1));
    await tester.tap(add);
    await tester.pumpAndSettle();
    final composer = find.byType(SubmitAlertPage);
    expect(composer, findsOneWidget);
    expect(Theme.of(tester.element(composer)).brightness, Brightness.dark);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('appearance selection applies and persists across a reload',
      (tester) async {
    final controller = ThemeController.instance;
    await tester.pumpWidget(ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, mode, _) =>
          app(const Scaffold(body: AccountPage()), themeMode: mode),
    ));
    final appearance = find.text('Appearance');
    await tester.ensureVisible(appearance);
    await tester.pumpAndSettle();
    await tester.tap(appearance);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    final account = tester.element(find.byType(AccountPage));
    expect(
        Theme.of(account).scaffoldBackgroundColor, AppPalette.dark.background);
    controller.value = ThemeMode.system;
    await controller.load();
    expect(controller.value, ThemeMode.dark);
  });
}
