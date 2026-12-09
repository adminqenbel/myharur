import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myharur/core/l10n/locale_controller.dart';
import 'package:myharur/core/models/user_profile.dart';
import 'package:myharur/core/services/auth_service.dart';
import 'package:myharur/core/services/error_reporter.dart';
import 'package:myharur/core/services/feature_flag_service.dart';
import 'package:myharur/core/services/update_service.dart';
import 'package:myharur/features/auth/auth_page.dart';
import 'package:myharur/features/news/news_page.dart';
import 'package:myharur/features/reports/reports_page.dart';
import 'package:myharur/features/splash/splash_gate.dart';
import 'package:myharur/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.debugSetProfile(UserProfile.guest, loggedIn: false);
    AuthService.clearFailure();
    AuthService.mfa.value = MfaStatus.unknown;
    AppErrors.crash.value = null;
    SplashGate.debugReset();
    FeatureFlagService.debugSetFlags({'events': true, 'jobs': true});
    UpdateService.debugSet(UpdateLevel.none, null);
  });

  testWidgets('guests can browse public headlines and return to sign in',
      (tester) async {
    await tester.pumpWidget(const MyHarurApp());
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Browse as guest'));
    await tester.tap(find.text('Browse as guest'));
    await tester.pumpAndSettle();
    expect(find.byType(NewsPage), findsOneWidget);
    expect(
        tester.widget<NewsPage>(find.byType(NewsPage)).headlinesOnly, isTrue);
    expect(find.text('Community'), findsNothing);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.byType(AuthPage), findsOneWidget);
  });

  testWidgets('the web app callback opens the auth shell', (tester) async {
    await tester.pumpWidget(const MyHarurApp());
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(AuthPage));
    Navigator.of(context).pushNamed('/app/?code=test-return');
    await tester.pumpAndSettle();
    expect(find.byType(AuthPage).hitTestable(), findsOneWidget);
    expect(find.text('Browse as guest'), findsOneWidget);
    const policy = UpdateInfo(latestBuild: 10, minSupportedBuild: 9,
      url: 'https://github.com/adminqenbel/myharur/releases/latest/download/myharur.apk');
    UpdateService.debugSet(UpdateLevel.available, policy);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Update available'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    UpdateService.debugSet(UpdateLevel.required, policy);
    await tester.pump();
    expect(find.text('Update required').hitTestable(), findsOneWidget);
  });

  testWidgets('an unresolved or failed MFA check keeps a signed-in user behind the gate', (tester) async {
    AuthService.debugSetProfile(const UserProfile(
      id: 'resident', mmid: '1', username: '@resident', fullName: 'Resident',
      email: 'resident@example.test', onboardingState: 'COMPLETE',
    ));
    await tester.pumpWidget(const MyHarurApp());
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(TownShell), findsNothing);
    AuthService.mfa.value = MfaStatus.unavailable;
    await tester.pump();
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(TownShell), findsNothing);
  });

  for (final kind in ['event', 'job']) {
    testWidgets('a listing link selects the requested $kind feed',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        supportedLocales: LocaleController.supported,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: ReportsPage(initialKind: kind)),
      ));
      await tester.pumpAndSettle();
      expect(find.byTooltip(kind == 'event' ? 'Add event' : 'Post a job'),
          findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
