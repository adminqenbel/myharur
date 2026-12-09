import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_theme.dart';

/// Channel-specific limits must match Auth: email has eight digits, SMS six.
class OtpCodeInput extends StatelessWidget {
  final TextEditingController controller;
  final int digits;
  final String label;
  final ValueChanged<String>? onSubmitted;
  const OtpCodeInput(
      {super.key,
      required this.controller,
      required this.digits,
      required this.label,
      this.onSubmitted});

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.oneTimeCode],
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        textAlign: TextAlign.center,
        maxLength: digits,
        style: AppTextStyles.title1,
        onSubmitted: onSubmitted,
        decoration: InputDecoration(labelText: label, counterText: ''),
      );
}
