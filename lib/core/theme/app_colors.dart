import 'package:flutter/material.dart';

/// Centralized color tokens for Rautrex's off-white + silver fintech palette.
/// No UI screen or widget should hardcode hex colors or `Colors.*`; read via
/// `context.colors` or `AppColors` constants.
class AppColors {
  AppColors._();

  // Light palette
  static const Color lightBackground = Color(0xFFF7F5F0);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceSoft = Color(0xFFFBFAF7);
  static const Color lightSurfaceSubtle = Color(0xFFEFEDE7);

  static const Color silverBase = Color(0xFFC0C0C0);
  static const Color silverDark = Color(0xFFA9ADB3);
  static const Color silverLight = Color(0xFFE4E4E6);
  static const Color summaryGradientEnd = Color(0xFFE9E9EC);

  static const Color lightTextPrimary = Color(0xFF1B1B1F);
  static const Color lightTextSecondary = Color(0xFF6B6E76);
  static const Color lightAccent = Color(0xFF22252B);

  static const Color lightDebit = Color(0xFF8E3B46);
  static const Color lightCredit = Color(0xFF2F7D5B);
  static const Color lightTransfer = Color(0xFF5B6B7F);
  static const Color lightWarning = Color(0xFF8B6220);
  static const Color lightWarningBg = Color(0xFFF2ECE0);
  static const Color lightWarningBorder = Color(0xFFC8B89A);

  static const Color lightCardShadow = Color(0x0A000000); // 4% black
  static const Color lightShimmerBase = Color(0xFFEAE8E2);
  static const Color lightShimmerHighlight = Color(0xFFF6F5F1);

  // Dark palette
  static const Color darkBackground = Color(0xFF121316);
  static const Color darkSurface = Color(0xFF1A1C20);
  static const Color darkSurfaceSoft = Color(0xFF1E2025);
  static const Color darkSurfaceSubtle = Color(0xFF22252B);

  static const Color darkSilverBase = Color(0xFFA9ADB3);
  static const Color darkSilverDark = Color(0xFF7D828A);
  static const Color darkSilverLight = Color(0xFF2D3038);
  static const Color darkSummaryGradientStart = Color(0xFF1A1C20);
  static const Color darkSummaryGradientEnd = Color(0xFF262930);

  static const Color darkTextPrimary = Color(0xFFF0EEE9);
  static const Color darkTextSecondary = Color(0xFFA3A7AF);
  static const Color darkAccent = Color(0xFFE4E4E6);

  static const Color darkDebit = Color(0xFFD17A85);
  static const Color darkCredit = Color(0xFF5CB48D);
  static const Color darkTransfer = Color(0xFF8FA3BA);
  static const Color darkWarning = Color(0xFFD4AE6A);
  static const Color darkWarningBg = Color(0xFF262118);
  static const Color darkWarningBorder = Color(0xFF5E4D2E);

  static const Color darkCardShadow = Color(0x33000000);
  static const Color darkShimmerBase = Color(0xFF23262C);
  static const Color darkShimmerHighlight = Color(0xFF2F333B);

  static const Color transparent = Color(0x00000000);

  // Restrained 10-tone category palette (silver / slate / sand / sage / burgundy)
  static const Color catBurgundy = Color(0xFF8E3B46);
  static const Color catSage = Color(0xFF4F7865);
  static const Color catSlate = Color(0xFF5B6B7F);
  static const Color catCharcoal = Color(0xFF3B3F47);
  static const Color catWarmSand = Color(0xFF9A8464);
  static const Color catStone = Color(0xFF7A766E);
  static const Color catEmerald = Color(0xFF2F7D5B);
  static const Color catPlumSlate = Color(0xFF6D5968);
  static const Color catPewter = Color(0xFF6C7680);
  static const Color catSilverMuted = Color(0xFF8E9299);

  // Brightened equivalents for dark surfaces so charts maintain clean contrast
  static const Color catDarkBurgundy = Color(0xFFC46D78);
  static const Color catDarkSage = Color(0xFF72A18B);
  static const Color catDarkSlate = Color(0xFF8598B0);
  static const Color catDarkCharcoal = Color(0xFF9297A1);
  static const Color catDarkWarmSand = Color(0xFFBEA784);
  static const Color catDarkStone = Color(0xFFA49F96);
  static const Color catDarkEmerald = Color(0xFF58A885);
  static const Color catDarkPlumSlate = Color(0xFFA38A9D);
  static const Color catDarkPewter = Color(0xFF97A2AD);
  static const Color catDarkSilverMuted = Color(0xFF7B8088);
}

@immutable
class RautrexColors extends ThemeExtension<RautrexColors> {
  final Color background;
  final Color surface;
  final Color surfaceSoft;
  final Color surfaceSubtle;
  final Color silver;
  final Color silverDark;
  final Color silverLight;
  final Color borderHairline;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color onAccent;
  final Color debit;
  final Color credit;
  final Color transfer;
  final Color warning;
  final Color warningBg;
  final Color warningBorder;
  final Color summaryGradientStart;
  final Color summaryGradientEnd;
  final Color cardShadow;
  final Color shimmerBase;
  final Color shimmerHighlight;
  final List<Color> categoryPalette;

  const RautrexColors({
    required this.background,
    required this.surface,
    required this.surfaceSoft,
    required this.surfaceSubtle,
    required this.silver,
    required this.silverDark,
    required this.silverLight,
    required this.borderHairline,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.onAccent,
    required this.debit,
    required this.credit,
    required this.transfer,
    required this.warning,
    required this.warningBg,
    required this.warningBorder,
    required this.summaryGradientStart,
    required this.summaryGradientEnd,
    required this.cardShadow,
    required this.shimmerBase,
    required this.shimmerHighlight,
    required this.categoryPalette,
  });

  static const RautrexColors light = RautrexColors(
    background: AppColors.lightBackground,
    surface: AppColors.lightSurface,
    surfaceSoft: AppColors.lightSurfaceSoft,
    surfaceSubtle: AppColors.lightSurfaceSubtle,
    silver: AppColors.silverBase,
    silverDark: AppColors.silverDark,
    silverLight: AppColors.silverLight,
    borderHairline: AppColors.silverLight,
    textPrimary: AppColors.lightTextPrimary,
    textSecondary: AppColors.lightTextSecondary,
    accent: AppColors.lightAccent,
    onAccent: AppColors.lightBackground,
    debit: AppColors.lightDebit,
    credit: AppColors.lightCredit,
    transfer: AppColors.lightTransfer,
    warning: AppColors.lightWarning,
    warningBg: AppColors.lightWarningBg,
    warningBorder: AppColors.lightWarningBorder,
    summaryGradientStart: AppColors.lightBackground,
    summaryGradientEnd: AppColors.summaryGradientEnd,
    cardShadow: AppColors.lightCardShadow,
    shimmerBase: AppColors.lightShimmerBase,
    shimmerHighlight: AppColors.lightShimmerHighlight,
    categoryPalette: <Color>[
      AppColors.catBurgundy,
      AppColors.catSage,
      AppColors.catSlate,
      AppColors.catCharcoal,
      AppColors.catWarmSand,
      AppColors.catStone,
      AppColors.catEmerald,
      AppColors.catPlumSlate,
      AppColors.catPewter,
      AppColors.catSilverMuted,
    ],
  );

  static const RautrexColors dark = RautrexColors(
    background: AppColors.darkBackground,
    surface: AppColors.darkSurface,
    surfaceSoft: AppColors.darkSurfaceSoft,
    surfaceSubtle: AppColors.darkSurfaceSubtle,
    silver: AppColors.darkSilverBase,
    silverDark: AppColors.darkSilverDark,
    silverLight: AppColors.darkSilverLight,
    borderHairline: AppColors.darkSilverLight,
    textPrimary: AppColors.darkTextPrimary,
    textSecondary: AppColors.darkTextSecondary,
    accent: AppColors.darkAccent,
    onAccent: AppColors.darkBackground,
    debit: AppColors.darkDebit,
    credit: AppColors.darkCredit,
    transfer: AppColors.darkTransfer,
    warning: AppColors.darkWarning,
    warningBg: AppColors.darkWarningBg,
    warningBorder: AppColors.darkWarningBorder,
    summaryGradientStart: AppColors.darkSummaryGradientStart,
    summaryGradientEnd: AppColors.darkSummaryGradientEnd,
    cardShadow: AppColors.darkCardShadow,
    shimmerBase: AppColors.darkShimmerBase,
    shimmerHighlight: AppColors.darkShimmerHighlight,
    categoryPalette: <Color>[
      AppColors.catDarkBurgundy,
      AppColors.catDarkSage,
      AppColors.catDarkSlate,
      AppColors.catDarkCharcoal,
      AppColors.catDarkWarmSand,
      AppColors.catDarkStone,
      AppColors.catDarkEmerald,
      AppColors.catDarkPlumSlate,
      AppColors.catDarkPewter,
      AppColors.catDarkSilverMuted,
    ],
  );

  /// Deterministic category color lookup so a category's color never changes across renders.
  Color colorForCategory(String category) {
    switch (category) {
      case 'Food':
        return categoryPalette[0];
      case 'Groceries':
        return categoryPalette[1];
      case 'Transport':
        return categoryPalette[2];
      case 'Shopping':
        return categoryPalette[3];
      case 'Bills':
        return categoryPalette[4];
      case 'Rent':
        return categoryPalette[5];
      case 'Health':
        return categoryPalette[6];
      case 'Entertainment':
        return categoryPalette[7];
      case 'Education':
        return categoryPalette[8];
      case 'Transfers':
        return transfer;
      case 'Cash':
        return categoryPalette[4];
      case 'Other':
      default:
        return categoryPalette[9];
    }
  }

  @override
  RautrexColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceSoft,
    Color? surfaceSubtle,
    Color? silver,
    Color? silverDark,
    Color? silverLight,
    Color? borderHairline,
    Color? textPrimary,
    Color? textSecondary,
    Color? accent,
    Color? onAccent,
    Color? debit,
    Color? credit,
    Color? transfer,
    Color? warning,
    Color? warningBg,
    Color? warningBorder,
    Color? summaryGradientStart,
    Color? summaryGradientEnd,
    Color? cardShadow,
    Color? shimmerBase,
    Color? shimmerHighlight,
    List<Color>? categoryPalette,
  }) {
    return RautrexColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceSoft: surfaceSoft ?? this.surfaceSoft,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      silver: silver ?? this.silver,
      silverDark: silverDark ?? this.silverDark,
      silverLight: silverLight ?? this.silverLight,
      borderHairline: borderHairline ?? this.borderHairline,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      debit: debit ?? this.debit,
      credit: credit ?? this.credit,
      transfer: transfer ?? this.transfer,
      warning: warning ?? this.warning,
      warningBg: warningBg ?? this.warningBg,
      warningBorder: warningBorder ?? this.warningBorder,
      summaryGradientStart: summaryGradientStart ?? this.summaryGradientStart,
      summaryGradientEnd: summaryGradientEnd ?? this.summaryGradientEnd,
      cardShadow: cardShadow ?? this.cardShadow,
      shimmerBase: shimmerBase ?? this.shimmerBase,
      shimmerHighlight: shimmerHighlight ?? this.shimmerHighlight,
      categoryPalette: categoryPalette ?? this.categoryPalette,
    );
  }

  @override
  RautrexColors lerp(ThemeExtension<RautrexColors>? other, double t) {
    if (other is! RautrexColors) return this;
    return RautrexColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSoft: Color.lerp(surfaceSoft, other.surfaceSoft, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      silver: Color.lerp(silver, other.silver, t)!,
      silverDark: Color.lerp(silverDark, other.silverDark, t)!,
      silverLight: Color.lerp(silverLight, other.silverLight, t)!,
      borderHairline: Color.lerp(borderHairline, other.borderHairline, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      debit: Color.lerp(debit, other.debit, t)!,
      credit: Color.lerp(credit, other.credit, t)!,
      transfer: Color.lerp(transfer, other.transfer, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningBg: Color.lerp(warningBg, other.warningBg, t)!,
      warningBorder: Color.lerp(warningBorder, other.warningBorder, t)!,
      summaryGradientStart:
          Color.lerp(summaryGradientStart, other.summaryGradientStart, t)!,
      summaryGradientEnd:
          Color.lerp(summaryGradientEnd, other.summaryGradientEnd, t)!,
      cardShadow: Color.lerp(cardShadow, other.cardShadow, t)!,
      shimmerBase: Color.lerp(shimmerBase, other.shimmerBase, t)!,
      shimmerHighlight:
          Color.lerp(shimmerHighlight, other.shimmerHighlight, t)!,
      categoryPalette: categoryPalette,
    );
  }
}

extension RautrexThemeExtension on BuildContext {
  RautrexColors get colors {
    final ext = Theme.of(this).extension<RautrexColors>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? RautrexColors.dark
        : RautrexColors.light;
  }
}
