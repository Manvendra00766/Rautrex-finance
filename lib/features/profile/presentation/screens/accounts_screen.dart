import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rautrex_test/features/profile/data/profile_repository.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';
import 'package:rautrex_test/features/profile/domain/profile_validators.dart';

class AccountsScreen extends StatefulWidget {
  final ProfileRepository profileRepository;
  final VoidCallback? onAccountsChanged;

  const AccountsScreen({
    super.key,
    required this.profileRepository,
    this.onAccountsChanged,
  });

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  List<UserAccount> _accounts = <UserAccount>[];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  @override
  void didUpdateWidget(covariant AccountsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profileRepository != widget.profileRepository) {
      _loadAccounts();
    }
  }

  Future<void> _loadAccounts() async {
    setState(() => _isLoading = true);
    final list = await widget.profileRepository.listAccounts();
    if (mounted) {
      setState(() {
        _accounts = list;
        _isLoading = false;
      });
    }
  }

  Future<void> _showAccountForm({UserAccount? existing}) async {
    final formKey = GlobalKey<FormState>();
    final bankController = TextEditingController(text: existing?.bankName ?? '');
    final suffixController = TextEditingController(text: existing?.suffix ?? '');
    final nicknameController =
        TextEditingController(text: existing?.nickname ?? '');
    var selectedType = existing?.type ?? UserAccountType.savings;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text(existing == null ? 'Add Account' : 'Edit Account'),
              content: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: bankController,
                        decoration: const InputDecoration(
                          labelText: 'Bank / Provider Name',
                          hintText: 'e.g. HDFC Bank',
                        ),
                        textCapitalization: TextCapitalization.words,
                        validator: ProfileValidators.validateBankName,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: suffixController,
                        decoration: const InputDecoration(
                          labelText: 'Last 4 Digits',
                          hintText: 'e.g. 8910',
                          counterText: '',
                        ),
                        maxLength: 4,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        validator: ProfileValidators.validateSuffix,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: nicknameController,
                        decoration: const InputDecoration(
                          labelText: 'Nickname (optional)',
                          hintText: 'e.g. Salary Account',
                        ),
                        textCapitalization: TextCapitalization.words,
                        maxLength: 30,
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<UserAccountType>(
                        initialValue: selectedType,
                        decoration: const InputDecoration(
                          labelText: 'Account Type',
                        ),
                        items: UserAccountType.values.map((t) {
                          return DropdownMenuItem(
                            value: t,
                            child: Text(t.label),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => selectedType = val);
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
                  onPressed: () async {
                    if (!formKey.currentState!.validate()) return;
                    final nicknameText = nicknameController.text.trim();
                    final account = UserAccount(
                      id: existing?.id,
                      bankName: bankController.text.trim(),
                      suffix: suffixController.text.trim().toUpperCase(),
                      nickname: nicknameText.isEmpty ? null : nicknameText,
                      type: selectedType,
                      createdAt: existing?.createdAt,
                    );

                    try {
                      if (existing == null) {
                        await widget.profileRepository.addAccount(account);
                      } else {
                        await widget.profileRepository.updateAccount(account);
                      }
                      if (ctx.mounted) {
                        Navigator.pop(ctx, true);
                      }
                    } catch (_) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'An account with this bank and last 4 digits already exists.',
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    }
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
      await _loadAccounts();
      widget.onAccountsChanged?.call();
    }
  }

  Future<void> _deleteAccount(UserAccount account) async {
    if (account.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Account?'),
        content: Text(
          'Remove ${account.maskedLabel}? Stored transactions will not be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await widget.profileRepository.deleteAccount(account.id!);
      await _loadAccounts();
      widget.onAccountsChanged?.call();
    }
  }

  IconData _iconForType(UserAccountType type) {
    switch (type) {
      case UserAccountType.savings:
        return Icons.account_balance_rounded;
      case UserAccountType.creditCard:
        return Icons.credit_card_rounded;
      case UserAccountType.wallet:
        return Icons.account_balance_wallet_rounded;
      case UserAccountType.other:
        return Icons.savings_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('My accounts'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAccountForm(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add account'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _accounts.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.account_balance_rounded,
                            size: 36,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'No accounts linked',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Add your accounts so Rautrex can recognise transfers between them.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: () => _showAccountForm(),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Add account'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                  itemCount: _accounts.length,
                  itemBuilder: (context, index) {
                    final account = _accounts[index];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: colorScheme.primaryContainer,
                              child: Icon(
                                _iconForType(account.type),
                                size: 20,
                                color: colorScheme.onPrimaryContainer,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    account.displayLabel,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${account.maskedLabel} • ${account.type.label}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            PopupMenuButton<String>(
                              onSelected: (action) {
                                if (action == 'edit') {
                                  _showAccountForm(existing: account);
                                } else if (action == 'delete') {
                                  _deleteAccount(account);
                                }
                              },
                              itemBuilder: (ctx) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
