import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myharur/core/l10n/locale_controller.dart';
import 'package:myharur/core/models/user_profile.dart';
import 'package:myharur/core/services/auth_service.dart';
import 'package:myharur/core/theme/app_theme.dart';
import 'package:myharur/features/account/account_page.dart';
import 'package:myharur/features/auth/otp_signin_page.dart';

Widget app(Widget home) => MaterialApp(
  theme: AppTheme.light,
  supportedLocales: LocaleController.supported,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: home,
);

void main() {
  testWidgets('existing residents manage their MyHarur account directly', (tester) async {
    AuthService.debugSetProfile(const UserProfile(id: 'legacy', mmid: '123', username: 'resident', fullName: 'Existing resident', email: 'resident@example.invalid'));
    AuthService.mfa.value = MfaStatus.notEnrolled;
    await tester.pumpWidget(app(const Scaffold(body: AccountPage())));
    await tester.pumpAndSettle();
    expect(find.text('Existing resident'), findsOneWidget);
    expect(find.text('QenBel Account'), findsNothing);
    expect(find.text('MyHarur service account'), findsNothing);
  });

  testWidgets('OTP onboarding stays in MyHarur without central registration', (tester) async {
    await tester.pumpWidget(app(const OtpSignInPage(isPhone: false)));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Continue with email'), findsOneWidget);
    expect(find.textContaining('QenBel account'), findsNothing);
  });
}
