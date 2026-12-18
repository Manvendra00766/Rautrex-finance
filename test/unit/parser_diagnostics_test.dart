import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/diagnostics/parser_diagnostics.dart';

void main() {
  group('ParserDiagnostics maskDiagnosticText', () {
    test('masks account and reference digits while keeping amount pattern visible', () {
      const input = 'HDFC Bank: Rs 450.00 debited from A/c XX4589 to SWIGGY UPI:429811223344 on 25-OCT-26.';
      final masked = ParserDiagnostics.maskDiagnosticText(input);

      expect(masked.contains('Rs 450.00'), isTrue);
      expect(masked.contains('4589'), isFalse);
      expect(masked.contains('429811223344'), isFalse);
      expect(masked.contains('XXXX'), isTrue);
    });

    test('preserves INR and Rupee symbol amounts while masking OTP numbers', () {
      const input = 'Your OTP for INR 1,299.50 on card ending 8811 is 987654. Valid for 10 mins.';
      final masked = ParserDiagnostics.maskDiagnosticText(input);

      expect(masked.contains('INR 1,299.50'), isTrue);
      expect(masked.contains('8811'), isFalse);
      expect(masked.contains('987654'), isFalse);
    });
  });
}
