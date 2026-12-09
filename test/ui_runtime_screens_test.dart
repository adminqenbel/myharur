import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:myharur/core/l10n/locale_controller.dart';
import 'package:myharur/core/models/ui_runtime_config.dart';
import 'package:myharur/core/models/user_profile.dart';
import 'package:myharur/core/services/auth_service.dart';
import 'package:myharur/core/services/ui_runtime_service.dart';
import 'package:myharur/core/theme/app_theme.dart';
import 'package:myharur/core/widgets/ui.dart';
import 'package:myharur/core/widgets/ui_runtime_scope.dart';
import 'package:myharur/features/account/account_page.dart';
import 'package:myharur/features/admin/ui_runtime_preview.dart';
import 'package:myharur/features/auth/auth_page.dart';
import 'package:myharur/features/auth/otp_signin_page.dart';
import 'package:myharur/features/onboarding/onboarding_page.dart';

Map<String, dynamic> document() =>
    jsonDecode(File('design/ui-runtime/app.json').readAsStringSync());
Map<String, dynamic> release(Map<String, dynamic> doc, int revision) =>
    {'revision': revision, 'min_build': 16, 'document': doc};

Widget app(Widget child,
        {UiRuntimeService? service,
        UiRuntimeConfig? config,
        bool preview = false,
        Locale locale = const Locale('en'),
        GlobalKey<NavigatorState>? navigatorKey}) =>
    UiRuntimeScope(
        service: service,
        configOverride: config,
        preview: preview,
        child: MaterialApp(
            navigatorKey: navigatorKey,
            theme: AppTheme.light,
            locale: locale,
            supportedLocales: LocaleController.supported,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: child));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OnboardingPage.debugReset();
    AuthService.debugSetProfile(const UserProfile(
        id: 'u1',
        mmid: '22',
        username: '@demo',
        fullName: 'Demo Resident',
        email: 'demo@example.com',
        roles: ['resident'],
        onboardingState: 'PENDING_USERNAME'));
  });

  test(
      'schema 2 has bounded screen contracts while legacy home config still parses',
      () {
    final config = UiRuntimeConfig.parse(document());
    expect(config.schema, 2);
    expect(config.screen('login').methodOrder, ['google', 'email', 'other']);
    expect(UiRuntimeConfig.parse(UiRuntimeConfig.defaults.toJson()).schema, 1);
    expect(() => UiRuntimeSnapshot.parse(release(document(), 1), 15),
        throwsFormatException);
    expect(
        UiRuntimeSnapshot.parse(release(document(), 1), 16).config.schema, 2);
  });

  test(
      'cannot remove authentication, required onboarding or account security controls',
      () {
    for (final entry in {
      'login': 'methods',
      'onboarding': 'form',
      'account': 'session'
    }.entries) {
      final doc = document();
      doc['screens'][entry.key]['hidden'] = [entry.value];
      expect(() => UiRuntimeConfig.parse(doc), throwsFormatException);
      final removed = document();
      (removed['screens'][entry.key]['order'] as List).remove(entry.value);
      expect(() => UiRuntimeConfig.parse(removed), throwsFormatException);
    }
    final methods = document();
    methods['screens']['login']['method_order'] = ['email', 'other'];
    expect(() => UiRuntimeConfig.parse(methods), throwsFormatException);
    for (final key in [
      'skip_required',
      'otp_length',
      'provider_url',
      'role',
      'delete_immediately'
    ]) {
      final doc = document();
      doc['screens']['onboarding'][key] = true;
      expect(() => UiRuntimeConfig.parse(doc), throwsFormatException);
    }
  });

  test(
      'rejects unknown screens, duplicate blocks, oversized or unsafe presentation',
      () {
    for (final mutate in <void Function(Map<String, dynamic>)>[
      (d) => d['screens'].remove('account'),
      (d) => d['screens']['billing'] = d['screens']['login'],
      (d) => d['screens']['login']['surface'] = 'webview',
      (d) => d['screens']['account']['accent'] = '#ffffff',
      (d) => d['screens']['login']['order'] = List.filled(6, 'methods'),
      (d) => d['screens']['login']['copy'] = {
            'signin_subtitle': {'en': 'x' * 241}
          },
      (d) => d['screens']['account']['copy'] = {
            'email': {'en': 'fake@example.com'}
          },
    ]) {
      final doc = document();
      mutate(doc);
      expect(() => UiRuntimeConfig.parse(doc), throwsFormatException);
    }
  });

  test(
      'schema 1 cache upgrades despite separate revision numbers, then survives offline',
      () async {
    SharedPreferences.setMockInitialValues({
      'ui_runtime_v1': jsonEncode({
        'revision': 40,
        'min_build': 15,
        'document': UiRuntimeConfig.defaults.toJson(),
      })
    });
    final service = UiRuntimeService(fetch: () async => release(document(), 1));
    await service.initialize(build: 16);
    expect(service.current.revision, 40);
    expect(await service.refresh(force: true), isTrue);
    expect(service.current.revision, 1);
    expect(service.current.config.schema, 2);
    service.dispose();
    final offline =
        UiRuntimeService(fetch: () async => throw StateError('offline'));
    await offline.initialize(build: 16);
    expect(offline.current.config.schema, 2);
    expect(await offline.refresh(force: true), isFalse);
    expect(offline.current.config.screen('account').shows('session'), isTrue);
    offline.dispose();
    final downgrade = UiRuntimeService(
        fetch: () async => {
              'revision': 999,
              'min_build': 15,
              'document': UiRuntimeConfig.defaults.toJson(),
            });
    await downgrade.initialize(build: 16);
    expect(await downgrade.refresh(force: true), isFalse);
    expect(downgrade.current.config.schema, 2);
    downgrade.dispose();
  });

  testWidgets(
      'login hot update reorders methods, preserves entered credentials and compact guest access',
      (tester) async {
    var doc = document();
    final service = UiRuntimeService(fetch: () async => release(doc, 1));
    await service.initialize(build: 16);
    await tester.pumpWidget(app(AuthPage(onGuest: () {}), service: service));
    await tester.tap(find.text('Other sign-in methods'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'demo_user');
    await tester.enterText(find.byType(TextField).last, 'test_password');
    doc['screens']['login']['method_order'] = ['email', 'google', 'other'];
    doc['screens']['login']
        ['order'] = ['intro', 'brand', 'notice', 'methods', 'guest', 'footer'];
    doc['screens']['login']['copy'] = {
      'signin_subtitle': {'en': 'Your town account'}
    };
    await tester.runAsync(() => service.refresh(force: true));
    await tester.pumpAndSettle();
    expect(find.text('Your town account'), findsOneWidget);
    expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'demo_user');
    expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        'test_password');
    expect(tester.getTopLeft(find.text('Continue with email')).dy,
        lessThan(tester.getTopLeft(find.text('Continue with Google')).dy));
    final guest = tester
        .widget<TextButton>(find.widgetWithText(TextButton, 'Browse as guest'));
    expect(guest.style!.textStyle!.resolve({})!.fontSize,
        AppTextStyles.caption1.fontSize);
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });

  testWidgets(
      'email OTP route inherits live layout and keeps the entered identifier',
      (tester) async {
    final doc = document();
    final service = UiRuntimeService(fetch: () async => release(doc, 1));
    await service.initialize(build: 16);
    final nav = GlobalKey<NavigatorState>();
    await tester
        .pumpWidget(app(const Scaffold(), service: service, navigatorKey: nav));
    nav.currentState!.push(
        MaterialPageRoute(builder: (_) => const OtpSignInPage(isPhone: false)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'person@example.com');
    doc['screens']['login']['copy'] = {
      'email_title': {'en': 'Use your email'}
    };
    await tester.runAsync(() => service.refresh(force: true));
    await tester.pumpAndSettle();
    expect(find.text('Use your email'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'person@example.com');
    expect(AuthService.emailOtpLength, 8);
    expect(AuthService.phoneOtpLength, 6);
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });

  testWidgets(
      'onboarding live reorder keeps form state, step number and native validation',
      (tester) async {
    final doc = document();
    final service = UiRuntimeService(fetch: () async => release(doc, 1));
    await service.initialize(build: 16);
    await tester.pumpWidget(app(const OnboardingPage(), service: service));
    await tester.enterText(find.byType(TextField), 'a');
    doc['screens']['onboarding']['order'] = ['form', 'notice', 'heading'];
    doc['screens']['onboarding']['accent'] = 'teal';
    doc['screens']['onboarding']['copy'] = {
      'username_title': {'en': 'Choose a town username'}
    };
    await tester.runAsync(() => service.refresh(force: true));
    await tester.pump();
    expect(find.text('Step 1 of 4'), findsOneWidget);
    expect(tester.widget<PrimaryButton>(find.byType(PrimaryButton)).color,
        const Color(0xFF006B60));
    expect(find.text('Choose a town username'), findsOneWidget);
    expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text, 'a');
    await tester.tap(find.text('Continue'));
    await tester.pump();
    final t = AppLocalizations.of(tester.element(find.byType(OnboardingPage)));
    expect(find.text(t.usernameShort), findsOneWidget);
    expect(AuthService.currentProfile.onboardingState, 'PENDING_USERNAME');
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });

  testWidgets(
      'account reorder keeps real identity, security actions and role gates',
      (tester) async {
    final doc = document();
    final order = doc['screens']['account']['order'] as List;
    order.remove('session');
    order.insert(0, 'session');
    order.remove('staff');
    order.insert(0, 'staff');
    doc['screens']['account']['copy'] = {
      'title': {'en': 'Your MyHarur settings'}
    };
    await tester.pumpWidget(app(const Scaffold(body: AccountPage()),
        config: UiRuntimeConfig.parse(doc)));
    await tester.pump();
    expect(find.text('Your MyHarur settings'), findsWidgets);
    expect(find.text('Demo Resident'), findsOneWidget);
    expect(find.text('demo@example.com'), findsOneWidget);
    final t = AppLocalizations.of(tester.element(find.byType(AccountPage)));
    expect(find.text(t.adminPanel), findsNothing);
    expect(find.text(t.deleteAccount), findsOneWidget);
    await tester.tap(find.text(t.signOut));
    await tester.pumpAndSettle();
    expect(find.text(t.signOutConfirm), findsOneWidget);
    await tester.tap(find.text(t.cancel));
    await tester.pumpAndSettle();
    expect(AuthService.currentProfile.id, 'u1');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Tamil screen copy and English fallback render literally',
      (tester) async {
    final doc = document();
    doc['screens']['login']['copy'] = {
      'signin_subtitle': {
        'en': '<script>literal text</script>',
        'ta': 'உங்கள் நகரக் கணக்கு'
      },
    };
    await tester.pumpWidget(app(const AuthPage(),
        config: UiRuntimeConfig.parse(doc), locale: const Locale('ta')));
    expect(find.text('உங்கள் நகரக் கணக்கு'), findsOneWidget);
    doc['screens']['login']['copy']['signin_subtitle']['ta'] = '';
    await tester.pumpWidget(app(const AuthPage(),
        config: UiRuntimeConfig.parse(doc), locale: const Locale('ta')));
    expect(find.text('<script>literal text</script>'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'login preview can inspect registration and other methods without starting login',
      (tester) async {
    final doc = document();
    doc['screens']['login']['copy'] = {
      'register_title': {'en': 'Preview registration'}
    };
    await tester.pumpWidget(app(
        UiRuntimePreview(config: UiRuntimeConfig.parse(doc), screen: 'login')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('register').last);
    await tester.pumpAndSettle();
    expect(find.text('Preview registration'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('other').last);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    expect(AuthService.currentProfile.id, 'u1');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'outlined Tamil screens fit a narrow phone and long copy remains scrollable',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final doc = document();
    for (final name in ['login', 'onboarding', 'account']) {
      doc['screens'][name]['surface'] = 'outlined';
      doc['screens'][name]['hidden'] = <String>[];
      doc['screens'][name]['copy'] = {
        'notice_title': {'ta': 'நகர அறிவிப்பு'},
        'notice_body': {'ta': 'உங்கள் நகரக் கணக்கு. ' * 15}
      };
    }
    final config = UiRuntimeConfig.parse(doc);
    await tester.pumpWidget(app(AuthPage(onGuest: () {}),
        config: config, locale: const Locale('ta')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(app(const OnboardingPage(previewStep: 3),
        config: config, preview: true, locale: const Locale('ta')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(PrimaryButton), findsOneWidget);
    await tester.pumpWidget(app(const Scaffold(body: AccountPage()),
        config: config, locale: const Locale('ta')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'account and onboarding previews cannot submit or invoke account actions',
      (tester) async {
    final doc = document();
    final order = doc['screens']['account']['order'] as List;
    order.remove('session');
    order.insert(0, 'session');
    final config = UiRuntimeConfig.parse(doc);
    await tester
        .pumpWidget(app(UiRuntimePreview(config: config, screen: 'account')));
    await tester.pump();
    await tester.tap(find.text('Sign out'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(AuthService.currentProfile.id, 'u1');
    await tester.pumpWidget(
        app(UiRuntimePreview(config: config, screen: 'onboarding')));
    await tester.pump();
    final button = tester.widget<PrimaryButton>(find.byType(PrimaryButton));
    expect(button.onPressed, isNull);
    expect(AuthService.currentProfile.onboardingState, 'PENDING_USERNAME');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
