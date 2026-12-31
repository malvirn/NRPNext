import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class JournalRepository {
  JournalRepository({SupabaseClient? client}) : _client = client ?? Supabase.instance.client;
  final SupabaseClient _client;
  static const _uuid = Uuid();

  Future<List<Map<String, dynamic>>> loadAccounts(String organisationId) async {
    final rows = await _client.from('accounts')
        .select('id, code, name, normal_balance, is_active, allow_manual_entries')
        .eq('organization_id', organisationId)
        .eq('is_active', true).eq('allow_manual_entries', true).order('code');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> loadAllAccounts(String organisationId) async {
    final rows = await _client.from('accounts')
        .select('id, code, name, normal_balance')
        .eq('organization_id', organisationId).order('code');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> loadPeriods(String organisationId) async {
    final rows = await _client.from('accounting_periods')
        .select('id, name, starts_on, ends_on, status')
        .eq('organization_id', organisationId).eq('status', 'open')
        .order('starts_on', ascending: false);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> loadJournals(String organisationId) async {
    final rows = await _client.from('journals')
        .select('id, journal_number, journal_date, description, reference, status, total_debit, total_credit, created_at')
        .eq('organization_id', organisationId)
        .order('created_at', ascending: false).limit(100);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> loadDraft(String organisationId, String journalId) async {
    final journal = await _client.from('journals').select()
        .eq('id', journalId).eq('organization_id', organisationId).single();
    final lines = await _client.from('journal_lines')
        .select('id, account_id, description, debit, credit')
        .eq('journal_id', journalId).eq('organization_id', organisationId)
        .order('line_number');
    return {'journal': journal, 'lines': lines};
  }

  Future<String> saveDraft({
    required String organisationId,
    String? journalId,
    required String? periodId,
    required DateTime journalDate,
    required String description,
    String? reference,
    required List<Map<String, dynamic>> lines,
  }) async {
    final result = await _client.rpc('save_journal_draft', params: {
      'p_organization_id': organisationId,
      'p_journal_id': journalId,
      'p_period_id': periodId,
      'p_journal_date': _date(journalDate),
      'p_description': description.trim(),
      'p_reference': reference?.trim(),
      'p_lines': lines,
      'p_idempotency_key': journalId == null ? _uuid.v4() : null,
    });
    return result as String;
  }

  Future<void> submit(String organisationId, String journalId) async {
    await _client.rpc('submit_journal_for_approval', params: {
      'p_organization_id': organisationId, 'p_journal_id': journalId,
    });
  }

  Future<void> approve(String organisationId, String journalId) async {
    await _client.rpc('approve_journal', params: {
      'p_organization_id': organisationId, 'p_journal_id': journalId,
    });
  }

  Future<void> post(String organisationId, String journalId) async {
    await _client.rpc('post_journal', params: {
      'p_organization_id': organisationId, 'p_journal_id': journalId,
    });
  }

  Future<List<Map<String, dynamic>>> generalLedger({
    required String organisationId,
    required DateTime from,
    required DateTime to,
    String? accountId,
  }) async {
    final headers = await _client.from('journals')
        .select('id, journal_number, journal_date, description, reference')
        .eq('organization_id', organisationId).eq('status', 'posted')
        .gte('journal_date', _date(from)).lte('journal_date', _date(to))
        .order('journal_date').order('journal_number');
    if (headers.isEmpty) return [];
    final headerRows = headers.cast<Map<String, dynamic>>();
    final ids = headerRows.map((row) => row['id'] as String).toList();
    var lineQuery = _client.from('journal_lines')
        .select('id, journal_id, account_id, description, debit, credit, line_number')
        .eq('organization_id', organisationId).inFilter('journal_id', ids);
    if (accountId != null) lineQuery = lineQuery.eq('account_id', accountId);
    final lineRows = (await lineQuery.order('line_number')).cast<Map<String, dynamic>>();
    lineRows.sort((a, b) {
      final aHeader = headerById[a['journal_id']] as Map<String, dynamic>;
      final bHeader = headerById[b['journal_id']] as Map<String, dynamic>;
      final byDate = (aHeader['journal_date'] as String).compareTo(bHeader['journal_date'] as String);
      if (byDate != 0) return byDate;
      final byNumber = (aHeader['journal_number'] as String).compareTo(bHeader['journal_number'] as String);
      if (byNumber != 0) return byNumber;
      return (a['line_number'] as int).compareTo(b['line_number'] as int);
    });
    final accounts = await _client.from('accounts')
        .select('id, code, name, normal_balance')
        .eq('organization_id', organisationId);
    final accountById = {for (final row in accounts) row['id']: row};
    final headerById = {for (final row in headerRows) row['id']: row};
    final result = <Map<String, dynamic>>[];
    final balances = <String, double>{};
    final priorHeaders = await _client.from('journals')
        .select('id')
        .eq('organization_id', organisationId).eq('status', 'posted')
        .lt('journal_date', _date(from));
    final priorIds = priorHeaders.map((row) => row['id'] as String).toList();
    if (priorIds.isNotEmpty) {
      var priorQuery = _client.from('journal_lines')
          .select('account_id, debit, credit')
          .eq('organization_id', organisationId).inFilter('journal_id', priorIds);
      if (accountId != null) priorQuery = priorQuery.eq('account_id', accountId);
      final priorRows = await priorQuery;
      for (final prior in priorRows) {
        final priorAccountId = prior['account_id'] as String;
        final account = accountById[priorAccountId] as Map<String, dynamic>?;
        if (account == null) continue;
        final normal = account['normal_balance'] == 'credit' ? -1.0 : 1.0;
        balances[priorAccountId] = (balances[priorAccountId] ?? 0) +
            (_number(prior['debit']) - _number(prior['credit'])) * normal;
      }
    }
    for (final line in lineRows) {
      final accountIdValue = line['account_id'] as String;
      final account = accountById[accountIdValue] as Map<String, dynamic>?;
      final journal = headerById[line['journal_id']] as Map<String, dynamic>?;
      if (account == null || journal == null) continue;
      final debit = _number(line['debit']);
      final credit = _number(line['credit']);
      final normal = account['normal_balance'] == 'credit' ? -1.0 : 1.0;
      final balance = (balances[accountIdValue] ?? 0) + (debit - credit) * normal;
      balances[accountIdValue] = balance;
      result.add({
        ...line,
        'account_code': account['code'],
        'account_name': account['name'],
        'journal_number': journal['journal_number'],
        'journal_date': journal['journal_date'],
        'journal_description': journal['description'],
        'journal_reference': journal['reference'],
        'running_balance': balance,
      });
    }
    return result;
  }

  static double _number(dynamic value) => value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}
