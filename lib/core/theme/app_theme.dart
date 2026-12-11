import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// ==============================================================================
// MYHARUR DESIGN TOKENS — iOS-style: quiet neutrals, one blue, generous spacing.
// The single expressive element is the weather gradient (blue -> red).
// ==============================================================================

class AppColors {
  // Brand / system blue
  static const primary = Color(0xFF007AFF);
  static const primaryPressed = Color(0xFF0062CC);
  static const primaryTint = Color(0x1F007AFF); // 12%

  // Semantic
  static const success = Color(0xFF30B350);
  static const warning = Color(0xFFFF9500);
  static const danger = Color(0xFFFF3B30);

  // Alert categories
  static const road = Color(0xFFFF9500);
  static const electricity = Color(0xFFF2B600);
  static const water = Color(0xFF0A84FF);
  static const govt = Color(0xFF5E5CE6);

  // Text (iOS label hierarchy)
  static const ink = Color(0xFF111114);
  static const secondaryLabel = Color(0xFF636368);
  static const tertiaryLabel = Color(0xFF8E8E93);
  static const quaternaryLabel = Color(0xFFB4B4BA);

  // Surfaces
  static const background = Color(0xFFF2F2F7); // grouped background
  static const card = Colors.white;
  static const fill = Color(0x1F767680); // segmented / search fill
  static const separator = Color(0xFFD9D9DE);
  static const hairline = Color(0x1F3C3C43);

  // Weather hero: blue -> violet -> red (the "normal" palette; see weatherPalette() for
  // the hot/rainy/cool variants used once real conditions and temperature are known).
  static const weatherBlue = Color(0xFF0A6CFF);
  static const weatherViolet = Color(0xFF6B4DE6);
  static const weatherRed = Color(0xFFF0384A);
  static const weatherGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [weatherBlue, weatherViolet, weatherRed],
    stops: [0.0, 0.52, 1.0],
  );

  // Backwards-compatible aliases
  static const systemBackground = background;
  static const secondaryBackground = card;
}

class AppSpacing {
  static const gutter = 16.0;
  static const cardRadius = 22.0;
  static const rowRadius = 14.0;
}

class AppPalette {
  const AppPalette({
    required this.background,
    required this.card,
    required this.ink,
    required this.secondaryLabel,
    required this.tertiaryLabel,
    required this.quaternaryLabel,
    required this.fill,
    required this.separator,
    required this.hairline,
  });

  final Color background, card, ink, secondaryLabel, tertiaryLabel;
  final Color quaternaryLabel, fill, separator, hairline;

  static const light = AppPalette(
    background: AppColors.background,
    card: AppColors.card,
    ink: AppColors.ink,
    secondaryLabel: AppColors.secondaryLabel,
    tertiaryLabel: AppColors.tertiaryLabel,
    quaternaryLabel: AppColors.quaternaryLabel,
    fill: AppColors.fill,
    separator: AppColors.separator,
    hairline: AppColors.hairline,
  );

  static const dark = AppPalette(
    background: Color(0xFF10141C),
    card: Color(0xFF1B2230),
    ink: Color(0xFFF3F5F9),
    secondaryLabel: Color(0xFFB7C1D2),
    tertiaryLabel: Color(0xFF9CAAC0),
    quaternaryLabel: Color(0xFF8997AD),
    fill: Color(0xFF293243),
    separator: Color(0xFF3B475A),
    hairline: Color(0x4D8493AB),
  );
}

extension AppPaletteContext on BuildContext {
  AppPalette get appColors => Theme.of(this).brightness == Brightness.dark
      ? AppPalette.dark
      : AppPalette.light;
}

class AppTextStyles {
  // Slightly taller line-height keeps Tamil glyphs from clipping.
  static TextStyle _s(double size, FontWeight w, {double ls = 0, Color? color, double h = 1.28}) =>
      TextStyle( fontSize: size, fontWeight: w, letterSpacing: ls, color: color, height: h);

  static final largeTitle = _s(34, FontWeight.w700, ls: -0.6, h: 1.15);
  static final title1 = _s(28, FontWeight.w700, ls: -0.4, h: 1.2);
  static final title2 = _s(22, FontWeight.w700, ls: -0.3, h: 1.22);
  static final title3 = _s(20, FontWeight.w600, ls: -0.3);
  static final headline = _s(17, FontWeight.w600, ls: -0.3);
  static final body = _s(17, FontWeight.w400, ls: -0.3, h: 1.35);
  static final callout = _s(16, FontWeight.w400, ls: -0.25, h: 1.35);
  static final subheadline = _s(15, FontWeight.w400, ls: -0.2, h: 1.32);
  static final footnote = _s(13, FontWeight.w400, ls: -0.05);
  static final caption1 = _s(12, FontWeight.w400);
  static final caption2 = _s(11, FontWeight.w400);
  static final labelLarge = _s(17, FontWeight.w600, ls: -0.3);
  static final labelSmall = _s(11, FontWeight.w500);
}

class AppTheme {
  static ThemeData get light => _build(Brightness.light, AppPalette.light);
  static ThemeData get dark => _build(Brightness.dark, AppPalette.dark);

  static ThemeData _build(Brightness brightness, AppPalette colors) {
    final dark = brightness == Brightness.dark;
    final primary = dark ? const Color(0xFF85BFFF) : AppColors.primary;
    final scheme = (dark ? const ColorScheme.dark() : const ColorScheme.light())
        .copyWith(
          primary: primary,
          secondary: primary,
          surface: colors.card,
          surfaceContainerHighest: dark ? colors.fill : null,
          onSurface: colors.ink,
          onSurfaceVariant: colors.secondaryLabel,
          outline: colors.tertiaryLabel,
          outlineVariant: colors.separator,
          error: dark ? const Color(0xFFFF8890) : AppColors.danger,
          onPrimary: dark ? const Color(0xFF102035) : Colors.white,
          onError: dark ? const Color(0xFF43090F) : Colors.white,
        );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: colors.background,
      colorScheme: scheme,
      // iOS-style push transition + swipe-back on Android too
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
      splashFactory: NoSplash.splashFactory,
      highlightColor: const Color(0x0F000000),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: AppTextStyles.headline.copyWith(color: colors.ink),
        iconTheme: IconThemeData(color: primary),
        systemOverlayStyle: overlayStyle(brightness),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: _border(colors.separator, 0.5),
        enabledBorder: _border(colors.separator, 0.5),
        focusedBorder: _border(primary, 1.5),
        errorBorder: _border(scheme.error, 1),
        focusedErrorBorder: _border(scheme.error, 1.5),
        hintStyle: AppTextStyles.body.copyWith(color: colors.quaternaryLabel),
        labelStyle: AppTextStyles.subheadline.copyWith(color: colors.tertiaryLabel),
        floatingLabelStyle: AppTextStyles.footnote.copyWith(color: primary),
      ),
      dividerTheme: DividerThemeData(color: colors.hairline, thickness: 0.5, space: 0.5),
      textSelectionTheme: TextSelectionThemeData(cursorColor: primary),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF2C2C2E),
        contentTextStyle: AppTextStyles.subheadline.copyWith(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: AppTextStyles.headline.copyWith(color: colors.ink),
        contentTextStyle: AppTextStyles.subheadline.copyWith(color: colors.secondaryLabel),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: colors.separator,
        shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: AppTextStyles.headline,
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
    return base;
  }

  static SystemUiOverlayStyle overlayStyle(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final icons = dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarBrightness: brightness,
      statusBarIconBrightness: icons,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }

  static OutlineInputBorder _border(Color c, double w) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c, width: w),
      );
}

/// iOS-like bounce on every platform.
class BouncingScrollBehavior extends MaterialScrollBehavior {
  const BouncingScrollBehavior();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;
}

// ==============================================================================
// ALERT CATEGORY HELPERS (colors + icons; labels come from AppLocalizations)
// ==============================================================================
extension AlertCategoryTheme on String {
  Color get categoryColor {
    switch (toLowerCase()) {
      case 'road': return AppColors.road;
      case 'electricity': return AppColors.electricity;
      case 'water': return AppColors.water;
      case 'govt': return AppColors.govt;
      // community news categories
      case 'traffic': return AppColors.road;
      case 'civic': return AppColors.govt;
      case 'health': return AppColors.success;
      case 'education': return AppColors.weatherBlue;
      case 'community': return AppColors.primary;
      case 'other': return AppColors.tertiaryLabel;
      // event categories
      case 'cultural': return AppColors.weatherViolet;
      case 'sports': return AppColors.success;
      case 'religious': return AppColors.weatherRed;
      case 'government': return AppColors.govt;
      case 'business': return AppColors.primary;
      // job categories
      case 'full_time': return AppColors.primary;
      case 'part_time': return AppColors.weatherBlue;
      case 'contract': return AppColors.weatherViolet;
      case 'internship': return AppColors.success;
      case 'daily_wage': return AppColors.warning;
      default: return AppColors.primary;
    }
  }

  IconData get categoryIconData {
    switch (toLowerCase()) {
      case 'road': return Icons.traffic_rounded;
      case 'electricity': return Icons.bolt_rounded;
      case 'water': return Icons.water_drop_rounded;
      case 'govt': return Icons.account_balance_rounded;
      case 'traffic': return Icons.traffic_rounded;
      case 'civic': return Icons.account_balance_rounded;
      case 'health': return Icons.health_and_safety_rounded;
      case 'education': return Icons.school_rounded;
      case 'community': return Icons.groups_rounded;
      case 'other': return Icons.article_rounded;
      case 'cultural': return Icons.celebration_rounded;
      case 'sports': return Icons.sports_cricket_rounded;
      case 'religious': return Icons.temple_hindu_rounded;
      case 'government': return Icons.account_balance_rounded;
      case 'business': return Icons.storefront_rounded;
      case 'full_time': return Icons.work_rounded;
      case 'part_time': return Icons.schedule_rounded;
      case 'contract': return Icons.assignment_rounded;
      case 'internship': return Icons.school_rounded;
      case 'daily_wage': return Icons.construction_rounded;
      default: return Icons.campaign_rounded;
    }
  }

  /// English fallback label (used by tests and non-UI code).
  String get categoryLabel {
    switch (toLowerCase()) {
      case 'road': return 'Road';
      case 'electricity': return 'Electricity';
      case 'water': return 'Water';
      case 'govt': return 'Government';
      default: return this;
    }
  }
}
