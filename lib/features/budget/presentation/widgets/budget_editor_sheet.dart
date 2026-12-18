import 'package:flutter/material.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/features/budget/data/budget_repository.dart';
import 'package:rautrex_test/features/budget/domain/budget_models.dart';

class BudgetEditorSheet extends StatefulWidget {
  final BudgetRepository budgetRepository;
  final SmsService? smsService;

  const BudgetEditorSheet({
    super.key,
    required this.budgetRepository,
    this.smsService,
  });

  static Future<bool?> show(
    BuildContext context, {
    required BudgetRepository budgetRepository,
    SmsService? smsService,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => BudgetEditorSheet(
        budgetRepository: budgetRepository,
        smsService: smsService,
      ),
    );
  }

  @override
  State<BudgetEditorSheet> createState() => _BudgetEditorSheetState();
}

class _BudgetEditorSheetState extends State<BudgetEditorSheet> {
  final TextEditingController _amountController = TextEditingController();
  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasExistingBudget = false;
  bool _notificationsEnabled = true;
  int _alertAtPercent = 80;
  String? _errorText;
  bool _notificationPermissionMissing = false;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final settings = await widget.budgetRepository.getSettings();
    var permMissing = false;
    if (widget.smsService != null) {
      final notifPerm = await widget.smsService!.checkNotificationPermission();
      permMissing = !notifPerm.granted;
    }

    if (!mounted) return;
    setState(() {
      _hasExistingBudget = settings.hasBudget;
      if (settings.hasBudget) {
        _amountController.text = BudgetCalculator.formatCompactRupees(
          settings.monthlyBudgetPaise!,
        ).replaceFirst('₹', '');
      }
      _notificationsEnabled = settings.notificationsEnabled;
      _alertAtPercent = BudgetCalculator.alertThresholdOptions
              .contains(settings.alertAtPercent)
          ? settings.alertAtPercent
          : 80;
      _notificationPermissionMissing = permMissing;
      _isLoading = false;
    });
  }

  Future<void> _save() async {
    final paise = CurrencyUtils.parseRupeesToPaise(_amountController.text);
    if (paise == null || paise <= 0) {
      setState(() => _errorText = 'Enter a valid monthly budget greater than ₹0');
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    await widget.budgetRepository.saveBudget(
      monthlyBudgetPaise: paise,
      notificationsEnabled: _notificationsEnabled,
      alertAtPercent: _alertAtPercent,
    );

    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _remove() async {
    setState(() => _isSaving = true);
    await widget.budgetRepository.removeBudget();
    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: _isLoading
          ? const SizedBox(
              height: 160,
              child: SilverShimmer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ShimmerBox(height: 28, radius: 8),
                    SizedBox(height: 16),
                    ShimmerBox(height: 52, radius: 12),
                  ],
                ),
              ),
            )
          : SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: c.silverLight,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _hasExistingBudget ? 'Edit monthly budget' : 'Set monthly budget',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Calculated across your profile month cycle from real spending only.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('budget_amount_input'),
                    controller: _amountController,
                    enabled: !_isSaving,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: AppTypography.amount(
                      context,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Monthly budget amount',
                      prefixText: '₹ ',
                      hintText: '10,000',
                      errorText: _errorText,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'ALERT THRESHOLD',
                    style: AppTypography.sectionLabel(context),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: BudgetCalculator.alertThresholdOptions.map((pct) {
                      return RautrexFilterChip(
                        label: '$pct%',
                        selected: _alertAtPercent == pct,
                        onSelected: _isSaving
                            ? (_) {}
                            : (_) => setState(() => _alertAtPercent = pct),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: c.borderHairline, width: 1),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Budget notifications',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: c.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Live progress bar & threshold alerts',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          key: const Key('budget_notifications_switch'),
                          value: _notificationsEnabled,
                          onChanged: _isSaving
                              ? null
                              : (val) =>
                                  setState(() => _notificationsEnabled = val),
                        ),
                      ],
                    ),
                  ),
                  if (_notificationsEnabled &&
                      _notificationPermissionMissing) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Budget alerts are off because app notifications are disabled.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: c.warning,
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        key: const Key('budget_open_app_settings_button'),
                        onPressed: () async {
                          await widget.smsService?.openAppSettings();
                          if (mounted) {
                            await _loadInitial();
                          }
                        },
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Open app settings'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    key: const Key('budget_save_button'),
                    onPressed: _isSaving ? null : _save,
                    child: const Text('Save budget'),
                  ),
                  if (_hasExistingBudget) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      key: const Key('budget_remove_button'),
                      onPressed: _isSaving ? null : _remove,
                      style: TextButton.styleFrom(
                        foregroundColor: c.debit,
                      ),
                      child: const Text('Remove budget'),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
