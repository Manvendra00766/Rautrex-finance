import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';

/// Typography scale built on the locally bundled `Inter` font family.
/// Enforces tabular figures (`FontFeature.tabularFigures()`) on all financial amounts
/// and uppercase letter-spaced section headers.
class AppTypography {
  AppTypography._();

  static const String fontFamily = 'Inter';
  static const List<FontFeature> tabularFeatures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static TextTheme buildTextTheme({
    required Color primary,
    required Color secondary,
  }) {
    return TextTheme(
      displayLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 38,
        fontWeight: FontWeight.w300,
        letterSpacing: -1.2,
        height: 1.15,
        color: primary,
        fontFeatures: tabularFeatures,
      ),
      headlineLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 32,
        fontWeight: FontWeight.w300,
        letterSpacing: -0.9,
        height: 1.15,
        color: primary,
        fontFeatures: tabularFeatures,
      ),
      headlineMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 24,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.5,
        height: 1.2,
        color: primary,
        fontFeatures: tabularFeatures,
      ),
      titleLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 19,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        color: primary,
      ),
      titleMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: primary,
      ),
      titleSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: primary,
      ),
      bodyLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: primary,
      ),
      bodyMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: primary,
      ),
      bodySmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w400,
        height: 1.35,
        color: secondary,
      ),
      labelLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: primary,
      ),
      labelMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.2,
        color: secondary,
      ),
      labelSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.3,
        color: secondary,
      ),
    );
  }

  /// Light-weight large hero total with tabular digits.
  static TextStyle heroAmount(BuildContext context, {Color? color}) {
    final c = context.colors;
    return TextStyle(
      fontFamily: fontFamily,
      fontSize: 36,
      fontWeight: FontWeight.w300,
      letterSpacing: -1.1,
      height: 1.12,
      color: color ?? c.textPrimary,
      fontFeatures: tabularFeatures,
    );
  }

  /// Standard tabular financial amount style.
  static TextStyle amount(
    BuildContext context, {
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w600,
    Color? color,
  }) {
    final c = context.colors;
    return TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      fontWeight: fontWeight,
      letterSpacing: -0.2,
      color: color ?? c.textPrimary,
      fontFeatures: tabularFeatures,
    );
  }

  /// Small uppercase letter-spaced section label in secondary text color.
  static TextStyle sectionLabel(BuildContext context) {
    final c = context.colors;
    return TextStyle(
      fontFamily: fontFamily,
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.15,
      color: c.textSecondary,
    );
  }
}
