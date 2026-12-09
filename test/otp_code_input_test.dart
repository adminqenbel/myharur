import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myharur/features/auth/otp_code_input.dart';
import 'package:myharur/core/services/auth_service.dart';

void main() {
  testWidgets(
      'an eight-digit email OTP can be pasted without losing its last two digits',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: OtpCodeInput(
      controller: controller,
      digits: AuthService.emailOtpLength,
      label: '8-digit code',
    ))));
    await tester.enterText(find.byType(TextField), '12345678');
    expect(controller.text, '12345678');
    await tester.enterText(find.byType(TextField), '12a3456789');
    expect(controller.text, '12345678');
  });

  testWidgets('SMS entry keeps its six-digit limit and one-time-code autofill',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: OtpCodeInput(
      controller: controller,
      digits: AuthService.phoneOtpLength,
      label: '6-digit code',
    ))));
    await tester.enterText(find.byType(TextField), '12345678');
    expect(controller.text, '123456');
    expect(tester.widget<TextField>(find.byType(TextField)).autofillHints,
        contains(AutofillHints.oneTimeCode));
  });
}
