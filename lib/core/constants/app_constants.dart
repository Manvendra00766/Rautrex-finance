/// Feature flag controlling whether Android Notification Listener access is
/// required to use Rautrex or skippable as a recommended enhancement.
const bool kNotificationListenerRequired = true;

const String kPrivacyPolicyUrl = 'https://rautrex.app/privacy';
const String kPrivacyPolicyVersion = '1.0';
const String kSupportEmail = 'support@rautrex.app';
const String kGrievanceOfficer = 'Grievance Officer (support@rautrex.app)';
const String kPolicyLastUpdated = '16 December 2026';

class AppConstants {
  AppConstants._();

  static const String appName = 'Rautrex';
  static const String appTagline = 'Automated UPI & Payment Tracker';
  static const String emptyTransactionsTitle = 'No transactions yet';
  static const String emptyTransactionsSubtitle =
      'Transactions detected from your bank SMS alerts will automatically appear here with zero manual entry.';

  /// Default window in days for SMS inbox scan and backfill.
  static const int defaultBackfillDays = 180;
}
