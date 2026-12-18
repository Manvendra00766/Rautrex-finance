import 'package:flutter/material.dart';
import 'package:rautrex_test/core/rules/category_rule.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/core/utils/date_format_utils.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';

/// Manual payment entry bottom sheet (used by the missed-payment prompt to add
/// a transaction prefilled with gap amount, date, and account hint).
class ManualTransactionSheet extends StatefulWidget {
  final TransactionRepository repository;
  final int? initialAmountPaise;
  final DateTime? initialDate;
  final String? initialAccountHint;
  final TransactionDirection initialDirection;

  const ManualTransactionSheet({
    super.key,
    required this.repository,
    this.initialAmountPaise,
    this.initialDate,
    this.initialAccountHint,
    this.initialDirection = TransactionDirection.debit,
  });

  static Future<bool?> show(
    BuildContext context, {
    required TransactionRepository repository,
    int? initialAmountPaise,
    DateTime? initialDate,
    String? initialAccountHint,
    TransactionDirection initialDirection = TransactionDirection.debit,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => ManualTransactionSheet(
        repository: repository,
        initialAmountPaise: initialAmountPaise,
        initialDate: initialDate,
        initialAccountHint: initialAccountHint,
        initialDirection: initialDirection,
      ),
    );
  }

  @override
  State<ManualTransactionSheet> createState() => _ManualTransactionSheetState();
}

class _ManualTransactionSheetState extends State<ManualTransactionSheet> {
  late final TextEditingController _amountController;
  late final TextEditingController _merchantController;
  late DateTime _selectedDate;
  TransactionDirection _direction = TransactionDirection.debit;
  String _category = CategoryRule.other;
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final initialAmount = widget.initialAmountPaise;
    final amountText = (initialAmount != null && initialAmount > 0)
        ? (initialAmount % 100 == 0
            ? (initialAmount ~/ 100).toString()
            : (initialAmount / 100.0).toStringAsFixed(2))
        : '';
    _amountController = TextEditingController(text: amountText);
    _merchantController = TextEditingController();
    _selectedDate = widget.initialDate ?? DateTime.now();
    _direction = widget.initialDirection;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _merchantController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _selectedDate.hour,
          _selectedDate.minute,
        );
      });
    }
  }

  Future<void> _save() async {
    final paise = CurrencyUtils.parseRupeesToPaise(_amountController.text);
    if (paise == null || paise <= 0) {
      setState(() => _errorText = 'Enter an amount greater than ₹0');
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    final merchant = _merchantController.text.trim().isEmpty
        ? 'Cash / Manual Payment'
        : _merchantController.text.trim();

    final tx = Transaction(
      amount: paise,
      direction: _direction,
      merchant: merchant,
      accountHint: widget.initialAccountHint,
      timestamp: _selectedDate,
      rawText: 'Manual entry',
      sourceType: TransactionSourceType.sms,
      captureSource: TransactionCaptureSource.receiver,
      category: _category,
      kind: _direction == TransactionDirection.credit
          ? TransactionKind.income
          : TransactionKind.spend,
      isManual: true,
    );

    await widget.repository.insert(tx);
    if (mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: c.silver,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Add payment',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('manual_tx_amount_field'),
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: AppTypography.amount(context, fontSize: 18),
              decoration: InputDecoration(
                labelText: 'Amount (₹)',
                prefixText: '₹ ',
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('manual_tx_merchant_field'),
              controller: _merchantController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Paid to / Merchant',
                hintText: 'e.g. Local Tea Stall',
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              key: const Key('manual_tx_date_picker'),
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Date'),
                child: Text(
                  DateFormatUtils.formatDate(_selectedDate),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<TransactionDirection>(
              segments: const [
                ButtonSegment(
                  value: TransactionDirection.debit,
                  label: Text('Debit'),
                ),
                ButtonSegment(
                  value: TransactionDirection.credit,
                  label: Text('Credit'),
                ),
              ],
              selected: <TransactionDirection>{_direction},
              onSelectionChanged: (s) {
                setState(() => _direction = s.first);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Category'),
              items: CategoryRule.defaultCategories
                  .map(
                    (cat) => DropdownMenuItem<String>(
                      value: cat,
                      child: Text(cat),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _category = v);
              },
            ),
            const SizedBox(height: 20),
            FilledButton(
              key: const Key('manual_tx_save_button'),
              onPressed: _saving ? null : _save,
              child: const Text('Save payment'),
            ),
          ],
        ),
      ),
    );
  }
}
