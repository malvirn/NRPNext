import 'package:supabase_flutter/supabase_flutter.dart';

class AccountingCalendarRepository {
  AccountingCalendarRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<List<Map<String, dynamic>>> fiscalYears(String organisationId) async {
    final rows = await _client.from('fiscal_years').select()
        .eq('organization_id', organisationId).order('starts_on', ascending: false);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> periods(String organisationId) async {
    final rows = await _client.from('accounting_periods').select()
        .eq('organization_id', organisationId).order('starts_on');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> createFiscalYear({
    required String organisationId,
    required String name,
    required DateTime startsOn,
    required DateTime endsOn,
  }) async {
    await _client.from('fiscal_years').insert({
      'organization_id': organisationId,
      'name': name.trim(),
      'starts_on': _date(startsOn),
      'ends_on': _date(endsOn),
    });
  }

  Future<void> createPeriod({
    required String organisationId,
    required String fiscalYearId,
    required String name,
    required DateTime startsOn,
    required DateTime endsOn,
  }) async {
    await _client.from('accounting_periods').insert({
      'organization_id': organisationId,
      'fiscal_year_id': fiscalYearId,
      'name': name.trim(),
      'starts_on': _date(startsOn),
      'ends_on': _date(endsOn),
    });
  }

  Future<void> setPeriodStatus(String id, String status) async {
    await _client.from('accounting_periods').update({
      'status': status,
      'closed_by': status == 'closed' ? _client.auth.currentUser?.id : null,
      'closed_at': status == 'closed' ? DateTime.now().toUtc().toIso8601String() : null,
    }).eq('id', id);
  }

  Future<void> setFiscalYearStatus(String id, String status) async {
    await _client.from('fiscal_years').update({'status': status}).eq('id', id);
  }

  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}
