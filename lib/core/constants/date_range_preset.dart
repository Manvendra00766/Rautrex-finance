import 'package:flutter/material.dart';
import 'package:rautrex_test/core/utils/period_utils.dart';

enum DateRangePreset {
  today,
  sevenDays,
  thirtyDays,
  thisMonth,
  custom;

  String get label {
    switch (this) {
      case DateRangePreset.today:
        return 'Today';
      case DateRangePreset.sevenDays:
        return '7D';
      case DateRangePreset.thirtyDays:
        return '30D';
      case DateRangePreset.thisMonth:
        return 'This month';
      case DateRangePreset.custom:
        return 'Custom';
    }
  }

  /// Calculates inclusive start and exclusive end in device local timezone.
  /// [monthStartDay] (1-28, default 1) controls the cycle boundaries for [thisMonth].
  DateTimeRange calculateRange(
    DateTime now, {
    DateTimeRange? customRange,
    int monthStartDay = 1,
  }) {
    final startOfToday = DateTime(now.year, now.month, now.day);
    final endOfToday = startOfToday.add(const Duration(days: 1));

    switch (this) {
      case DateRangePreset.today:
        return DateTimeRange(start: startOfToday, end: endOfToday);
      case DateRangePreset.sevenDays:
        return DateTimeRange(
          start: startOfToday.subtract(const Duration(days: 6)),
          end: endOfToday,
        );
      case DateRangePreset.thirtyDays:
        return DateTimeRange(
          start: startOfToday.subtract(const Duration(days: 29)),
          end: endOfToday,
        );
      case DateRangePreset.thisMonth:
        final startOfMonth = PeriodUtils.periodStartFor(now, monthStartDay);
        final startOfNextMonth = PeriodUtils.periodEndFor(now, monthStartDay);
        return DateTimeRange(start: startOfMonth, end: startOfNextMonth);
      case DateRangePreset.custom:
        if (customRange != null) {
          final cStart = DateTime(
            customRange.start.year,
            customRange.start.month,
            customRange.start.day,
          );
          final cEnd = DateTime(
            customRange.end.year,
            customRange.end.month,
            customRange.end.day,
          ).add(const Duration(days: 1));
          return DateTimeRange(start: cStart, end: cEnd);
        }
        return DateTimeRange(
          start: startOfToday.subtract(const Duration(days: 29)),
          end: endOfToday,
        );
    }
  }
}
