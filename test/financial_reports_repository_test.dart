import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/features/accounting/data/financial_reports_repository.dart';

void main() {
  group('FinancialReportsRepository.amount', () {
    test('converts numeric values', () {
      expect(FinancialReportsRepository.amount(12), 12.0);
      expect(FinancialReportsRepository.amount(12.75), 12.75);
    });

    test('parses numeric strings', () {
      expect(FinancialReportsRepository.amount('45.60'), 45.6);
    });

    test('returns zero for null or invalid values', () {
      expect(FinancialReportsRepository.amount(null), 0);
      expect(FinancialReportsRepository.amount('not-a-number'), 0);
    });
  });
}
