import 'package:supabase_flutter/supabase_flutter.dart';

class FinancialReportsRepository {
  FinancialReportsRepository({SupabaseClient? client}) : _client = client ?? Supabase.instance.client;
  final SupabaseClient _client;

  Future<List<Map<String, dynamic>>> trialBalance({required String organisationId, required DateTime asOfDate}) =>
      _run('get_trial_balance', {'p_organization_id': organisationId, 'p_as_of_date': _date(asOfDate)});

  Future<List<Map<String, dynamic>>> profitAndLoss({required String organisationId, required DateTime fromDate, required DateTime toDate}) =>
      _run('get_profit_and_loss', {'p_organization_id': organisationId, 'p_from_date': _date(fromDate), 'p_to_date': _date(toDate)});

  Future<List<Map<String, dynamic>>> balanceSheet({required String organisationId, required DateTime asOfDate}) =>
      _run('get_balance_sheet', {'p_organization_id': organisationId, 'p_as_of_date': _date(asOfDate)});

  Future<List<Map<String, dynamic>>> _run(String function, Map<String, dynamic> params) async {
    final rows = await _client.rpc(function, params: params);
    return (rows as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }

  static double amount(dynamic value) => value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
  static String _date(DateTime value) => '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}
