import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rautrex_test/core/rules/account_matcher.dart';
import 'package:rautrex_test/core/rules/category_rule.dart';
import 'package:rautrex_test/core/rules/merchant_normaliser.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/utils/currency_utils.dart';
import 'package:rautrex_test/core/utils/date_format_utils.dart';
import 'package:rautrex_test/core/utils/privacy_masker.dart';
import 'package:rautrex_test/data/models/transaction_model.dart';
import 'package:rautrex_test/data/repositories/transaction_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';

class TransactionDetailSheet extends StatefulWidget {
  final Transaction transaction;
  final TransactionRepository repository;
  final VoidCallback onUpdated;
  final List<UserAccount> userAccounts;

  const TransactionDetailSheet({
    super.key,
    required this.transaction,
    required this.repository,
    required this.onUpdated,
    this.userAccounts = const <UserAccount>[],
  });

  static Future<void> show(
    BuildContext context, {
    required Transaction transaction,
    required TransactionRepository repository,
    required VoidCallback onUpdated,
    List<UserAccount> userAccounts = const <UserAccount>[],
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => TransactionDetailSheet(
        transaction: transaction,
        repository: repository,
        onUpdated: onUpdated,
        userAccounts: userAccounts,
      ),
    );
  }

  @override
  State<TransactionDetailSheet> createState() => _TransactionDetailSheetState();
}

class _TransactionDetailSheetState extends State<TransactionDetailSheet> {
  late Transaction _tx;

  @override
  void initState() {
    super.initState();
    _tx = widget.transaction;
  }

  Future<void> _changeCategory() async {
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return SimpleDialog(
          title: const Text('Select Category'),
          children: CategoryRule.defaultCategories.map((cat) {
            return SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, cat),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      _tx.category == cat
                          ? Icons.check_circle_outlined
                          : Icons.circle_outlined,
                      size: 20,
                      color: _tx.category == cat
                          ? context.colors.accent
                          : context.colors.silverDark,
                    ),
                    const SizedBox(width: 12),
                    Text(cat, style: const TextStyle(fontSize: 16)),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );

    if (selected != null && selected != _tx.category && _tx.id != null) {
      await widget.repository.updateCategory(_tx.id!, selected);
      setState(() {
        _tx = _tx.copyWith(category: selected, isManual: true);
      });
      widget.onUpdated();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Category updated to $selected (saved).'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _editPayeeAndCategory() async {
    if (_tx.id == null) return;
    final rawExtractedVpa =
        _tx.vpa ?? MerchantNormaliser.extractVpa(_tx.merchant, _tx.rawText);
    final vpa = (rawExtractedVpa != null && !rawExtractedVpa.startsWith('•'))
        ? rawExtractedVpa
        : null;
    final initialCategory = CategoryRule.defaultCategories.contains(_tx.category)
        ? _tx.category!
        : CategoryRule.other;

    final result = await showDialog<({String name, String category})>(
      context: context,
      builder: (_) => _EditPayeeDialog(
        currentMerchant: _tx.merchant,
        vpa: vpa,
        initialCategory: initialCategory,
      ),
    );

    if (result != null) {
      final updatedCount = await widget.repository.saveMerchantAlias(
        transactionId: _tx.id!,
        vpa: vpa,
        displayName: result.name,
        category: result.category,
      );
      setState(() {
        _tx = _tx.copyWith(
          merchant: result.name,
          category: result.category,
          isManual: true,
        );
      });
      widget.onUpdated();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              vpa != null && updatedCount > 1
                  ? 'Saved payee alias (${result.name}) & updated $updatedCount transactions.'
                  : 'Payee & category saved.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _toggleTransfer() async {
    if (_tx.id == null) return;
    final newKind = _tx.isTransfer
        ? (_tx.isCredit ? TransactionKind.income : TransactionKind.spend)
        : TransactionKind.transfer;

    await widget.repository.updateKind(_tx.id!, newKind);
    setState(() {
      _tx = _tx.copyWith(kind: newKind, isManual: true);
    });
    widget.onUpdated();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            newKind == TransactionKind.transfer
                ? 'Marked as self-transfer (excluded from spend totals).'
                : 'Marked as ${_tx.isCredit ? "Income" : "Spend"}.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied to clipboard.'),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    final maskedRawText = PrivacyMasker.maskRawText(_tx.rawText);
    final matchedAccount = AccountMatcher.match(
      _tx.accountHint,
      widget.userAccounts,
      rawText: _tx.rawText,
    );
    final amountColor = _tx.isTransfer
        ? c.transfer
        : (_tx.isDebit ? c.debit : c.credit);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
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
            // Header: Amount & Direction
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          CurrencyUtils.formatPaiseToRupees(
                            _tx.amount,
                            showPositiveSign: _tx.isCredit,
                          ),
                          style: AppTypography.heroAmount(
                            context,
                            color: amountColor,
                          ).copyWith(fontSize: 30),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_tx.direction.value.toUpperCase()} · ${_tx.kind.value.toUpperCase()}',
                        style: AppTypography.sectionLabel(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: c.surfaceSubtle,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: c.borderHairline, width: 1),
                  ),
                  child: Text(
                    _tx.category ?? 'Other',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Divider(color: c.borderHairline, height: 1),
            const SizedBox(height: 12),
            _buildDetailRow(
              'Merchant / Payee',
              _tx.displayMerchant,
              onEdit: _tx.id != null ? _editPayeeAndCategory : null,
            ),
            if (matchedAccount != null)
              _buildDetailRow('Account', matchedAccount.displayLabel),
            if (_tx.accountHint != null)
              _buildDetailRow('Account / Card', _tx.accountHint!),
            _buildDetailRow('Date & Time', DateFormatUtils.formatDateTime(_tx.timestamp)),
            if (_tx.upiRef != null)
              _buildDetailRow('UPI Reference', _tx.upiRef!),
            _buildDetailRow('Source', _tx.sourceType.value.toUpperCase()),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'MASKED SMS TEXT',
                  style: AppTypography.sectionLabel(context),
                ),
                IconButton(
                  tooltip: 'Copy Masked Text',
                  icon: Icon(Icons.copy_outlined, size: 18, color: c.textSecondary),
                  onPressed: () => _copyToClipboard(maskedRawText),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.borderHairline, width: 1),
              ),
              child: SelectableText(
                maskedRawText,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: c.textPrimary,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 20),
            // Actions
            if (_tx.id != null) ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _editPayeeAndCategory,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit Payee & Category'),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _changeCategory,
                    icon: const Icon(Icons.category_outlined, size: 18),
                    label: const Text('Category'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _toggleTransfer,
                    icon: Icon(
                      _tx.isTransfer ? Icons.undo_outlined : Icons.swap_horiz_outlined,
                      size: 18,
                    ),
                    label: Text(_tx.isTransfer ? 'Unmark Transfer' : 'Mark Transfer'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(
    String label,
    String value, {
    VoidCallback? onEdit,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    value,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (onEdit != null) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Rename Payee',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    onPressed: onEdit,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EditPayeeDialog extends StatefulWidget {
  final String currentMerchant;
  final String? vpa;
  final String initialCategory;

  const _EditPayeeDialog({
    required this.currentMerchant,
    required this.vpa,
    required this.initialCategory,
  });

  @override
  State<_EditPayeeDialog> createState() => _EditPayeeDialogState();
}

class _EditPayeeDialogState extends State<_EditPayeeDialog> {
  late final TextEditingController _controller;
  late String _selectedCategory;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: MerchantNormaliser.isVpa(widget.currentMerchant)
          ? ''
          : widget.currentMerchant,
    );
    _selectedCategory = widget.initialCategory;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vpa = widget.vpa;
    return AlertDialog(
      title: Text(vpa != null ? 'Edit Payee & VPA Alias' : 'Edit Payee'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (vpa != null) ...[
              Text(
                'VPA: $vpa\nSaved alias applies to existing and future transactions from this VPA.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _controller,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Payee name',
                hintText: MerchantNormaliser.isVpa(widget.currentMerchant)
                    ? 'e.g. Anamika Store'
                    : widget.currentMerchant,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _selectedCategory,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Category',
                border: OutlineInputBorder(),
              ),
              items: CategoryRule.defaultCategories
                  .map(
                    (cat) => DropdownMenuItem<String>(
                      value: cat,
                      child: Text(cat),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedCategory = val);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final typed = _controller.text.trim();
            final resolvedName = typed.isNotEmpty
                ? typed
                : (!MerchantNormaliser.isVpa(widget.currentMerchant)
                    ? widget.currentMerchant.trim()
                    : '');
            if (resolvedName.isEmpty) return;
            Navigator.pop(
              context,
              (name: resolvedName, category: _selectedCategory),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
