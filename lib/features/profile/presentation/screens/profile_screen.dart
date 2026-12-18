import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:flutter/services.dart';
import 'package:rautrex_test/core/services/notification_service.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/budget/data/budget_repository.dart';
import 'package:rautrex_test/features/budget/domain/budget_models.dart';
import 'package:rautrex_test/features/budget/presentation/widgets/budget_editor_sheet.dart';
import 'package:rautrex_test/features/diagnostics/presentation/screens/notification_diagnostics_screen.dart';
import 'package:rautrex_test/features/diagnostics/presentation/screens/parser_diagnostics_screen.dart';
import 'package:rautrex_test/features/permissions/data/consent_service.dart';
import 'package:rautrex_test/features/permissions/data/onboarding_service.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/background_reliability_screen.dart';
import 'package:rautrex_test/features/permissions/presentation/screens/permissions_status_screen.dart';
import 'package:rautrex_test/features/profile/data/app_lock_service.dart';
import 'package:rautrex_test/features/profile/data/privacy_data_service.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/profile/data/user_profile.dart';
import 'package:rautrex_test/features/profile/domain/profile_validators.dart';
import 'package:rautrex_test/features/profile/presentation/screens/accounts_screen.dart';
import 'package:rautrex_test/features/profile/presentation/screens/capture_coverage_screen.dart';
import 'package:rautrex_test/features/profile/presentation/screens/privacy_data_screen.dart';
import 'package:rautrex_test/features/profile/presentation/widgets/pin_dialogs.dart';

class ProfileScreen extends StatefulWidget {
  final ProfileRepository profileRepository;
  final TransactionRepository transactionRepository;
  final SmsService smsService;
  final NotificationService? notificationService;
  final AppLockService appLockService;
  final OnboardingService? onboardingService;
  final ConsentService? consentService;
  final PrivacyDataService? privacyDataService;
  final BudgetRepository? budgetRepository;
  final Future<BackfillResult?> Function()? onRunInitialBackfill;
  final Future<void> Function({bool reclassifyTransactions})? onProfileUpdated;
  final VoidCallback? onConsentChanged;
  final VoidCallback? onAllDataDeleted;

  const ProfileScreen({
    super.key,
    required this.profileRepository,
    required this.transactionRepository,
    required this.smsService,
    this.notificationService,
    required this.appLockService,
    this.onboardingService,
    this.consentService,
    this.privacyDataService,
    this.budgetRepository,
    this.onRunInitialBackfill,
    this.onProfileUpdated,
    this.onConsentChanged,
    this.onAllDataDeleted,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  UserProfile _profile = UserProfile.empty;
  List<UserAccount> _accounts = <UserAccount>[];
  BudgetSettings _budgetSettings = BudgetSettings.empty;
  bool _biometricSupported = false;
  bool _biometricEnabled = false;
  bool _captureFromPaymentApps = true;
  bool _debugFlagSecure = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final profile = await widget.profileRepository.getProfile();
    final accounts = await widget.profileRepository.listAccounts();
    final bioSupported = await widget.appLockService.isBiometricSupported();
    final bioEnabled = await widget.appLockService.isBiometricEnabled();
    final captureEnabled = widget.notificationService != null
        ? await widget.notificationService!.getCaptureEnabled()
        : true;
    final budgetSettings = widget.budgetRepository != null
        ? await widget.budgetRepository!.getSettings()
        : BudgetSettings.empty;

    if (mounted) {
      setState(() {
        _profile = profile;
        _accounts = accounts;
        _budgetSettings = budgetSettings;
        _biometricSupported = bioSupported;
        _biometricEnabled = bioEnabled;
        _captureFromPaymentApps = captureEnabled;
        _isLoading = false;
      });
    }
  }

  Future<void> _editName() async {
    final formKey = GlobalKey<FormState>();
    final controller =
        TextEditingController(text: _profile.displayName ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Edit Name'),
          content: Form(
            key: formKey,
            child: TextFormField(
              controller: controller,
              maxLength: ProfileValidators.maxNameLength,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Display name',
                hintText: 'e.g. Manvendra',
              ),
              validator: ProfileValidators.validateName,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    if (saved == true) {
      final normalized = ProfileValidators.normalizeName(controller.text);
      final updated = _profile.copyWith(displayName: normalized);
      await widget.profileRepository.saveProfile(updated);
      await _loadData();
      if (widget.onProfileUpdated != null) {
        await widget.onProfileUpdated!(reclassifyTransactions: true);
      }
    }
  }

  Future<void> _editMoneySettings() async {
    final formKey = GlobalKey<FormState>();
    final initialRupees = _profile.monthlyIncomePaise != null
        ? (_profile.monthlyIncomePaise! ~/ 100).toString()
        : '';
    final incomeController = TextEditingController(text: initialRupees);
    final salaryDayController = TextEditingController(
      text: _profile.salaryDay?.toString() ?? '',
    );
    int monthStartDay = _profile.monthStartDay;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Money & Budget Cycle'),
              content: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: incomeController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Monthly income (₹, optional)',
                          hintText: 'e.g. 75000',
                        ),
                        validator: ProfileValidators.validateIncomeText,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: salaryDayController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Salary day (1-31, optional)',
                          hintText: 'e.g. 1 or 31',
                        ),
                        validator: ProfileValidators.validateSalaryDayText,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: monthStartDay,
                        decoration: const InputDecoration(
                          labelText: 'Month start day (1-28)',
                        ),
                        items: List<int>.generate(28, (i) => i + 1).map((day) {
                          return DropdownMenuItem<int>(
                            value: day,
                            child: Text('Day $day'),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => monthStartDay = val);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    if (!formKey.currentState!.validate()) return;
                    Navigator.pop(ctx, true);
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved == true) {
      final incomePaise =
          ProfileValidators.parseIncomeToPaise(incomeController.text);
      final salaryText = salaryDayController.text.trim();
      final salaryDay = salaryText.isEmpty ? null : int.parse(salaryText);

      final updated = _profile.copyWith(
        monthlyIncomePaise: incomePaise,
        salaryDay: salaryDay,
        monthStartDay: monthStartDay,
      );
      await widget.profileRepository.saveProfile(updated);
      await _loadData();
      if (widget.onProfileUpdated != null) {
        await widget.onProfileUpdated!(reclassifyTransactions: false);
      }
    }
  }

  Future<void> _toggleAppLock(bool enable) async {
    if (enable) {
      final setupResult = await PinDialogs.showPinSetupDialog(
        context,
        biometricSupported: _biometricSupported,
      );
      if (setupResult == null) return;

      await widget.appLockService.setPin(setupResult.pin);
      await widget.appLockService.setBiometricEnabled(setupResult.enableBiometrics);
      await widget.appLockService.setFlagSecure(true);

      final updated = _profile.copyWith(appLockEnabled: true);
      await widget.profileRepository.saveProfile(updated);
      await _loadData();
      if (widget.onProfileUpdated != null) {
        await widget.onProfileUpdated!(reclassifyTransactions: false);
      }
    } else {
      final verified = await PinDialogs.showVerifyCurrentPinDialog(
        context,
        appLockService: widget.appLockService,
      );
      if (!verified) return;

      await widget.appLockService.clearSecurityData();
      // Keep FLAG_SECURE always ON in release builds; debug builds allow off for screenshots.
      await widget.appLockService.setFlagSecure(!kDebugMode);

      final updated = _profile.copyWith(appLockEnabled: false);
      await widget.profileRepository.saveProfile(updated);
      await _loadData();
      if (widget.onProfileUpdated != null) {
        await widget.onProfileUpdated!(reclassifyTransactions: false);
      }
    }
  }

  Future<void> _changePin() async {
    final verified = await PinDialogs.showVerifyCurrentPinDialog(
      context,
      appLockService: widget.appLockService,
      subtitle: 'Verify your current PIN to set a new one.',
    );
    if (!verified || !mounted) return;

    final setupResult = await PinDialogs.showPinSetupDialog(
      context,
      biometricSupported: _biometricSupported,
      initialBiometricChoice: _biometricEnabled,
    );
    if (setupResult == null) return;

    await widget.appLockService.setPin(setupResult.pin);
    await widget.appLockService.setBiometricEnabled(setupResult.enableBiometrics);
    await _loadData();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('PIN updated successfully.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _toggleBiometrics(bool value) async {
    await widget.appLockService.setBiometricEnabled(value);
    setState(() => _biometricEnabled = value);
  }

  Future<void> _toggleCaptureFromPaymentApps(bool value) async {
    if (widget.notificationService == null) return;
    await widget.notificationService!.setCaptureEnabled(value);
    if (mounted) {
      setState(() => _captureFromPaymentApps = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
              children: [
                // 1. Header Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: colorScheme.primaryContainer,
                          child: _profile.hasName
                              ? Text(
                                  _profile.initials,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colorScheme.onPrimaryContainer,
                                  ),
                                )
                              : Icon(
                                  Icons.person_outline_rounded,
                                  size: 28,
                                  color: colorScheme.onPrimaryContainer,
                                ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _profile.hasName
                                    ? _profile.displayName!
                                    : 'Set your name',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Local profile • on-device only',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Edit name',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: _editName,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 2. Money Section
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Money',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            TextButton(
                              onPressed: _editMoneySettings,
                              child: const Text('Edit'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        _buildInfoRow(
                          context,
                          'Monthly income',
                          _profile.monthlyIncomePaise != null
                              ? CurrencyUtils.formatPaiseToRupees(
                                  _profile.monthlyIncomePaise!,
                                )
                              : 'Not set',
                        ),
                        _buildInfoRow(
                          context,
                          'Salary day',
                          _profile.salaryDay != null
                              ? 'Day ${_profile.salaryDay}'
                              : 'Not set',
                        ),
                        _buildInfoRow(
                          context,
                          'Month start day',
                          'Day ${_profile.monthStartDay}',
                        ),
                        const Divider(height: 16),
                        InkWell(
                          key: const Key('profile_monthly_budget_row'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: widget.budgetRepository == null
                              ? null
                              : () async {
                                  final changed = await BudgetEditorSheet.show(
                                    context,
                                    budgetRepository: widget.budgetRepository!,
                                    smsService: widget.smsService,
                                  );
                                  if (changed == true) {
                                    await _loadData();
                                    if (widget.onProfileUpdated != null) {
                                      await widget.onProfileUpdated!(
                                        reclassifyTransactions: false,
                                      );
                                    }
                                  }
                                },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Monthly budget',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                Text(
                                  _budgetSettings.hasBudget
                                      ? BudgetCalculator.formatCompactRupees(
                                          _budgetSettings.monthlyBudgetPaise!,
                                        )
                                      : 'Not set',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (widget.budgetRepository != null) ...[
                                  const SizedBox(width: 4),
                                  const Icon(Icons.chevron_right_rounded,
                                      size: 18),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 3. My accounts Section
                Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => AccountsScreen(
                            profileRepository: widget.profileRepository,
                            onAccountsChanged: () async {
                              await _loadData();
                              if (widget.onProfileUpdated != null) {
                                await widget.onProfileUpdated!(
                                  reclassifyTransactions: true,
                                );
                              }
                            },
                          ),
                        ),
                      );
                      await _loadData();
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'My accounts',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _accounts.isEmpty
                                ? 'No accounts added yet'
                                : '${_accounts.length} account${_accounts.length == 1 ? '' : 's'} configured',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (_accounts.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: _accounts.map((acct) {
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    acct.displayLabel,
                                    style: theme.textTheme.labelSmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 4. Security Section
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                          child: Text(
                            'Security',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        SwitchListTile(
                          title: const Text('App lock'),
                          subtitle: const Text(
                            'Protect with PIN and prevent screenshots',
                          ),
                          value: _profile.appLockEnabled,
                          onChanged: _toggleAppLock,
                        ),
                        if (_profile.appLockEnabled) ...[
                          if (_biometricSupported)
                            SwitchListTile(
                              title: const Text('Biometric unlock'),
                              subtitle: const Text('Use fingerprint or face'),
                              value: _biometricEnabled,
                              onChanged: _toggleBiometrics,
                            ),
                          ListTile(
                            leading: const Icon(Icons.pin_outlined),
                            title: const Text('Change PIN'),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: _changePin,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 5. Permissions & data sources
                Card(
                  child: Column(
                    children: [
                      if (widget.notificationService != null) ...[
                        SwitchListTile(
                          title: const Text('Capture from payment apps'),
                          subtitle: const Text(
                            'Reads GPay, PhonePe, Paytm, super.money & BHIM notifications',
                          ),
                          value: _captureFromPaymentApps,
                          onChanged: _toggleCaptureFromPaymentApps,
                        ),
                        const Divider(height: 1),
                      ],
                      ListTile(
                        leading: Icon(
                          Icons.verified_user_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Permissions & data sources'),
                        subtitle: const Text(
                          'Check SMS read, receive, and notification permissions',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => PermissionsStatusScreen(
                                smsService: widget.smsService,
                                notificationService: widget.notificationService,
                                repository: widget.transactionRepository,
                                onboardingService: widget.onboardingService,
                                onRunInitialBackfill:
                                    widget.onRunInitialBackfill,
                                onPermissionsUpdated: () {
                                  widget.onProfileUpdated?.call(
                                    reclassifyTransactions: false,
                                  );
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),

                // 5b. Help
                const SizedBox(height: 14),
                Card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text(
                          'Help',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      ListTile(
                        key: const Key('profile_help_reliability_tile'),
                        leading: Icon(
                          Icons.help_outline,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Improve background reliability'),
                        subtitle: const Text(
                          'Device tips to prevent missed or delayed SMS capture',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => BackgroundReliabilityScreen(
                                smsService: widget.smsService,
                              ),
                            ),
                          );
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        key: const Key('profile_help_coverage_tile'),
                        leading: Icon(
                          Icons.pie_chart_outline_rounded,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Capture coverage'),
                        subtitle: const Text(
                          'Last 30 days per bank: SMS vs payment notifications',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => CaptureCoverageScreen(
                                transactionRepository:
                                    widget.transactionRepository,
                                profileRepository: widget.profileRepository,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),

                // 5c. Privacy & Data
                const SizedBox(height: 14),
                Card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text(
                          'Privacy',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      ListTile(
                        key: const Key('profile_privacy_data_tile'),
                        leading: Icon(
                          Icons.privacy_tip_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Privacy & Data'),
                        subtitle: const Text(
                          'Privacy policy, withdraw consent & delete all data',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          final consentSvc = widget.consentService ??
                              (widget.transactionRepository
                                      is InMemoryTransactionRepository
                                  ? InMemoryConsentService(accepted: true)
                                  : SqliteConsentService());
                          final onboardingSvc = widget.onboardingService ??
                              (widget.transactionRepository
                                      is InMemoryTransactionRepository
                                  ? InMemoryOnboardingService(completed: true)
                                  : SqliteOnboardingService());
                          final privacySvc = widget.privacyDataService ??
                              PrivacyDataService(
                                transactionRepository:
                                    widget.transactionRepository,
                                profileRepository: widget.profileRepository,
                                budgetRepository: widget.budgetRepository ??
                                    InMemoryBudgetRepository(
                                      transactionRepository:
                                          widget.transactionRepository,
                                      profileRepository:
                                          widget.profileRepository,
                                    ),
                                appLockService: widget.appLockService,
                                onboardingService: onboardingSvc,
                                consentService: consentSvc,
                                smsService: widget.smsService,
                                notificationService: widget.notificationService,
                              );
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => PrivacyDataScreen(
                                consentService: consentSvc,
                                privacyDataService: privacySvc,
                                smsService: widget.smsService,
                                onConsentChanged: widget.onConsentChanged,
                                onAllDataDeleted: widget.onAllDataDeleted,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),

                // 6. Developer (debug builds only)
                if (kDebugMode) ...[
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                            child: Text(
                              'Developer',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          ListTile(
                            leading: Icon(
                              Icons.analytics_outlined,
                              color: context.colors.transfer,
                            ),
                            title: const Text('Parser Diagnostics'),
                            subtitle: const Text(
                              'View scanned, bank, unparsed counts and merged migration log',
                            ),
                            trailing: const Icon(Icons.chevron_right_outlined),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => ParserDiagnosticsScreen(
                                    smsService: widget.smsService,
                                    repository: widget.transactionRepository,
                                  ),
                                ),
                              );
                            },
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: Icon(
                              Icons.notifications_active_outlined,
                              color: context.colors.accent,
                            ),
                            title: const Text('Notification Diagnostics'),
                            subtitle: const Text(
                              'View last 50 allowlisted payment notifications (masked)',
                            ),
                            trailing: const Icon(Icons.chevron_right_outlined),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => NotificationDiagnosticsScreen(
                                    notificationService:
                                        widget.notificationService ??
                                            NotificationService(
                                              bindChannel: false,
                                            ),
                                  ),
                                ),
                              );
                            },
                          ),
                          const Divider(height: 1),
                          SwitchListTile(
                            key: const Key('dev_flag_secure_switch'),
                            title: const Text('Screenshot block (FLAG_SECURE)'),
                            subtitle: const Text(
                              'Debug-only override; always enabled in release builds',
                            ),
                            value: _debugFlagSecure || _profile.appLockEnabled,
                            onChanged: (enabled) async {
                              await widget.appLockService.setFlagSecure(enabled);
                              if (!mounted) return;
                              setState(() => _debugFlagSecure = enabled);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildInfoRow(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
