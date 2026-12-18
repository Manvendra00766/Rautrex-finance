import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/rules/account_matcher.dart';
import 'package:rautrex_test/features/profile/data/user_account.dart';

void main() {
  group('AccountMatcher unit tests', () {
    const hdfcAccount = UserAccount(
      id: 1,
      bankName: 'HDFC Bank',
      suffix: '8910',
      nickname: 'HDFC Salary',
      type: UserAccountType.savings,
    );
    const sbiSameSuffixAccount = UserAccount(
      id: 2,
      bankName: 'SBI',
      suffix: '8910',
      nickname: 'SBI Savings',
      type: UserAccountType.savings,
    );
    const iciciCard = UserAccount(
      id: 3,
      bankName: 'ICICI Bank',
      suffix: '6014',
      type: UserAccountType.creditCard,
    );

    test('XX8910 and 8910 match suffix 8910', () {
      final match1 = AccountMatcher.match('XX8910', [hdfcAccount, iciciCard]);
      expect(match1, hdfcAccount);

      final match2 = AccountMatcher.match('8910', [hdfcAccount, iciciCard]);
      expect(match2, hdfcAccount);

      final match3 = AccountMatcher.match('**6014', [hdfcAccount, iciciCard]);
      expect(match3, iciciCard);
    });

    test('returns null when hint is absent or no account matches', () {
      expect(AccountMatcher.match(null, [hdfcAccount]), isNull);
      expect(AccountMatcher.match('', [hdfcAccount]), isNull);
      expect(AccountMatcher.match('XX9999', [hdfcAccount, iciciCard]), isNull);
      expect(AccountMatcher.match('891', [hdfcAccount]), isNull);
      expect(AccountMatcher.match('XX8910', const []), isNull);
    });

    test('uses bank name as tiebreaker when two banks share the same suffix', () {
      final accounts = [hdfcAccount, sbiSameSuffixAccount];

      final matchedSbi = AccountMatcher.match(
        'XX8910',
        accounts,
        rawText: 'Dear SBI User, A/c XX8910 debited by Rs 500.00.',
      );
      expect(matchedSbi, sbiSameSuffixAccount);

      final matchedHdfc = AccountMatcher.match(
        'XX8910',
        accounts,
        rawText: 'HDFC Bank: Rs 450.00 debited from A/c XX8910.',
      );
      expect(matchedHdfc, hdfcAccount);
    });
  });
}
