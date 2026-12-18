/// Pure Dart utilities for custom month-cycle period boundaries, salary countdown,
/// and time-of-day greetings. All dates use device local timezone.
class PeriodUtils {
  PeriodUtils._();

  /// Returns the inclusive start [DateTime] (midnight local time) of the billing/budget
  /// month containing [date], where months start on [monthStartDay] (1-28).
  static DateTime periodStartFor(DateTime date, int monthStartDay) {
    final startDay = monthStartDay.clamp(1, 28);
    final local = date.toLocal();
    if (local.day >= startDay) {
      return DateTime(local.year, local.month, startDay);
    }
    return DateTime(local.year, local.month - 1, startDay);
  }

  /// Returns the exclusive end [DateTime] (midnight local time of the next period start)
  /// for the period containing [date], forming a half-open range `[start, nextStart)`.
  static DateTime periodEndFor(DateTime date, int monthStartDay) {
    final start = periodStartFor(date, monthStartDay);
    return DateTime(start.year, start.month + 1, start.day);
  }

  /// Returns the start [DateTime] of the immediately preceding period given [currentPeriodStart].
  static DateTime previousPeriodStartFor(
    DateTime currentPeriodStart,
    int monthStartDay,
  ) {
    final startDay = monthStartDay.clamp(1, 28);
    return DateTime(
      currentPeriodStart.year,
      currentPeriodStart.month - 1,
      startDay,
    );
  }

  /// Returns the number of calendar days from [today] until the next salary date
  /// for [salaryDay] (1-31). If a month has fewer days than [salaryDay] (e.g. Feb
  /// or a 30-day month with salaryDay 31), clamps to the last day of that month.
  static int daysUntilSalary(DateTime today, int salaryDay) {
    final clampedDay = salaryDay.clamp(1, 31);
    final local = today.toLocal();
    final localToday = DateTime(local.year, local.month, local.day);

    final thisMonthMax = _daysInMonth(localToday.year, localToday.month);
    final thisMonthSalaryDay = clampedDay.clamp(1, thisMonthMax);

    late final DateTime target;
    if (localToday.day <= thisMonthSalaryDay) {
      target = DateTime(localToday.year, localToday.month, thisMonthSalaryDay);
    } else {
      final nextMonthFirst = DateTime(localToday.year, localToday.month + 1, 1);
      final nextMonthMax = _daysInMonth(nextMonthFirst.year, nextMonthFirst.month);
      final nextMonthSalaryDay = clampedDay.clamp(1, nextMonthMax);
      target = DateTime(
        nextMonthFirst.year,
        nextMonthFirst.month,
        nextMonthSalaryDay,
      );
    }

    return DateTime.utc(target.year, target.month, target.day)
        .difference(DateTime.utc(localToday.year, localToday.month, localToday.day))
        .inDays;
  }

  /// Returns a time-of-day greeting, personalized when [displayName] is non-empty.
  static String greetingForTime(DateTime now, [String? displayName]) {
    final hour = now.toLocal().hour;
    final String salutation;
    if (hour >= 5 && hour < 12) {
      salutation = 'Good morning';
    } else if (hour >= 12 && hour < 17) {
      salutation = 'Good afternoon';
    } else {
      salutation = 'Good evening';
    }

    final trimmed = displayName?.trim() ?? '';
    if (trimmed.isEmpty) {
      return salutation;
    }
    return '$salutation, $trimmed';
  }

  static int _daysInMonth(int year, int month) {
    return DateTime(year, month + 1, 0).day;
  }

  /// Computes the half-open budget period `[start, end)` containing [date] in
  /// device local time, supporting [monthStartDay] 1-31 by clamping to each month's length
  /// (e.g., 31 becomes Feb 28/29 in February and 30 in April).
  static ({DateTime start, DateTime end, String periodKey}) budgetPeriodWindowFor(
    DateTime date,
    int monthStartDay,
  ) {
    final targetDay = monthStartDay.clamp(1, 31);
    final local = date.toLocal();
    final thisMonthMax = _daysInMonth(local.year, local.month);
    final thisMonthBoundaryDay = targetDay.clamp(1, thisMonthMax);

    late final DateTime start;
    late final DateTime end;

    if (local.day >= thisMonthBoundaryDay) {
      start = DateTime(local.year, local.month, thisMonthBoundaryDay);
      final nextFirst = DateTime(local.year, local.month + 1, 1);
      final nextMax = _daysInMonth(nextFirst.year, nextFirst.month);
      final nextBoundaryDay = targetDay.clamp(1, nextMax);
      end = DateTime(nextFirst.year, nextFirst.month, nextBoundaryDay);
    } else {
      final prevFirst = DateTime(local.year, local.month - 1, 1);
      final prevMax = _daysInMonth(prevFirst.year, prevFirst.month);
      final prevBoundaryDay = targetDay.clamp(1, prevMax);
      start = DateTime(prevFirst.year, prevFirst.month, prevBoundaryDay);
      end = DateTime(local.year, local.month, thisMonthBoundaryDay);
    }

    final key =
        '${start.year.toString().padLeft(4, '0')}-${start.month.toString().padLeft(2, '0')}';
    return (start: start, end: end, periodKey: key);
  }

  /// Calendar days remaining from local today (inclusive) until exclusive [periodEnd].
  static int budgetDaysLeft(DateTime now, DateTime periodEnd) {
    final localNow = now.toLocal();
    final localEnd = periodEnd.toLocal();
    final todayUtc = DateTime.utc(localNow.year, localNow.month, localNow.day);
    final endUtc = DateTime.utc(localEnd.year, localEnd.month, localEnd.day);
    final diff = endUtc.difference(todayUtc).inDays;
    return diff < 1 ? 1 : diff;
  }
}

/// Top-level convenience wrappers matching spec naming.
DateTime periodStartFor(DateTime date, int monthStartDay) =>
    PeriodUtils.periodStartFor(date, monthStartDay);

DateTime periodEndFor(DateTime date, int monthStartDay) =>
    PeriodUtils.periodEndFor(date, monthStartDay);

int daysUntilSalary(DateTime today, int salaryDay) =>
    PeriodUtils.daysUntilSalary(today, salaryDay);
