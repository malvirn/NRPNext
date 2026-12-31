import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/friendly_error.dart';

class BudgetPage extends StatefulWidget {
  const BudgetPage({
    super.key,
    required this.organisationId,
    required this.currencyCode,
    required this.permissions,
  });

  final String organisationId;
  final String currencyCode;
  final Set<String> permissions;

  @override
  State<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends State<BudgetPage> {
  late Future<_BudgetData> _data;
  bool _busy = false;

  bool get _canManage => widget.permissions.contains('accounting.manage');

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<_BudgetData> _load() async {
    final client = Supabase.instance.client;
    final result = await Future.wait<dynamic>([
      client.from('budgets').select('id,name,status,fiscal_year_id,created_at')
          .eq('organization_id', widget.organisationId).order('created_at', ascending: false),
      client.from('fiscal_years').select('id,name,starts_on,ends_on,status')
          .eq('organization_id', widget.organisationId).order('starts_on', ascending: false),
      client.from('accounting_periods').select('id,fiscal_year_id,name,starts_on,ends_on,status')
          .eq('organization_id', widget.organisationId).order('starts_on'),
      client.from('accounts').select('id,code,name,is_active')
          .eq('organization_id', widget.organisationId).eq('is_active', true).order('code'),
      client.from('budget_lines').select('id,budget_id,account_id,period_id,amount,notes')
          .eq('organization_id', widget.organisationId),
    ]);
    return _BudgetData(
      budgets: List<Map<String, dynamic>>.from(result[0]),
      years: List<Map<String, dynamic>>.from(result[1]),
      periods: List<Map<String, dynamic>>.from(result[2]),
      accounts: List<Map<String, dynamic>>.from(result[3]),
      lines: List<Map<String, dynamic>>.from(result[4]),
    );
  }

  Future<void> _refresh() async {
    setState(() => _data = _load());
    await _data;
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _createBudget(_BudgetData data) async {
    if (!_canManage) return;
    if (data.years.isEmpty) {
      _message('Create a fiscal year in Setup before creating a budget.');
      return;
    }
    final name = TextEditingController();
    String? yearId = data.years.first['id'] as String;
    final key = GlobalKey<FormState>();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('New budget'),
        content: Form(
          key: key,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              controller: name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Budget name'),
              validator: (v) => v == null || v.trim().length < 2 ? 'Enter at least 2 characters' : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: yearId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Fiscal year'),
              items: data.years.map((y) => DropdownMenuItem<String>(
                value: y['id'] as String,
                child: Text(y['name'] as String? ?? 'Fiscal year'),
              )).toList(),
              onChanged: (v) => yearId = v,
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate() && yearId != null) {
                Navigator.pop(dialogContext, [name.text.trim(), yearId!]);
              }
            },
            child: const Text('Create draft'),
          ),
        ],
      ),
    );
    name.dispose();
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('budgets').insert({
        'organization_id': widget.organisationId,
        'fiscal_year_id': values[1],
        'name': values[0],
        'status': 'draft',
        'created_by': Supabase.instance.client.auth.currentUser?.id,
      });
      await _refresh();
      _message('Budget draft created.');
    } catch (e) {
      _message(friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addLine(Map<String, dynamic> budget, _BudgetData data) async {
    if (!_canManage) return;
    final yearId = budget['fiscal_year_id'] as String;
    final periods = data.periods.where((p) => p['fiscal_year_id'] == yearId && p['status'] == 'open').toList();
    if (periods.isEmpty || data.accounts.isEmpty) {
      _message('Add open accounting periods and active accounts before entering budget lines.');
      return;
    }
    String? accountId = data.accounts.first['id'] as String;
    String? periodId = periods.first['id'] as String;
    final amount = TextEditingController();
    final notes = TextEditingController();
    final key = GlobalKey<FormState>();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add budget line'),
        content: Form(
          key: key,
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              value: accountId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Account'),
              items: data.accounts.map((a) => DropdownMenuItem<String>(
                value: a['id'] as String,
                child: Text((a['code'] as String) + ' · ' + (a['name'] as String), overflow: TextOverflow.ellipsis),
              )).toList(),
              onChanged: (v) => accountId = v,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: periodId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Accounting period'),
              items: periods.map((p) => DropdownMenuItem<String>(
                value: p['id'] as String,
                child: Text(p['name'] as String? ?? 'Period'),
              )).toList(),
              onChanged: (v) => periodId = v,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Budget amount (' + widget.currencyCode + ')'),
              validator: (v) {
                final n = double.tryParse((v ?? '').trim());
                return n == null || !n.isFinite || n < 0 ? 'Enter a valid non-negative amount' : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ])),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate() && accountId != null && periodId != null) {
                Navigator.pop(dialogContext, [accountId!, periodId!, double.parse(amount.text).toStringAsFixed(2), notes.text.trim()]);
              }
            },
            child: const Text('Add line'),
          ),
        ],
      ),
    );
    amount.dispose();
    notes.dispose();
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('budget_lines').insert({
        'organization_id': widget.organisationId,
        'budget_id': budget['id'],
        'account_id': values[0],
        'period_id': values[1],
        'amount': values[2],
        'notes': values[3].isEmpty ? null : values[3],
      });
      await _refresh();
      _message('Budget line added.');
    } catch (e) {
      _message(friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editLine(Map<String, dynamic> line) async {
    if (!_canManage) return;
    final amount = TextEditingController(text: _number(line['amount']).toStringAsFixed(2));
    final notes = TextEditingController(text: line['notes'] as String? ?? '');
    final key = GlobalKey<FormState>();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit budget line'),
        content: Form(
          key: key,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Budget amount (' + widget.currencyCode + ')'),
              validator: (v) {
                final n = double.tryParse((v ?? '').trim());
                return n == null || !n.isFinite || n < 0 ? 'Enter a valid non-negative amount' : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) {
                Navigator.pop(dialogContext, [double.parse(amount.text).toStringAsFixed(2), notes.text.trim()]);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    amount.dispose();
    notes.dispose();
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated = await Supabase.instance.client.from('budget_lines')
          .update({'amount': values[0], 'notes': values[1].isEmpty ? null : values[1]})
          .eq('id', line['id'] as String).eq('organization_id', widget.organisationId).select('id');
      if (updated.isEmpty) throw StateError('The budget line could not be updated. Refresh and try again.');
      await _refresh();
      _message('Budget line updated.');
    } catch (e) {
      _message(friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeStatus(Map<String, dynamic> budget, String status, _BudgetData data) async {
    if (!_canManage) return;
    final id = budget['id'] as String;
    final lines = data.lines.where((l) => l['budget_id'] == id);
    if (status == 'approved' && lines.isEmpty) {
      _message('Add at least one budget line before approval.');
      return;
    }
    setState(() => _busy = true);
    try {
      final payload = <String, dynamic>{'status': status};
      if (status == 'approved') payload['approved_by'] = Supabase.instance.client.auth.currentUser?.id;
      final updated = await Supabase.instance.client.from('budgets').update(payload)
          .eq('id', id).eq('organization_id', widget.organisationId).eq('status', budget['status'] as String).select('id');
      if (updated.isEmpty) throw StateError('The budget status changed or you no longer have permission. Refresh and try again.');
      await _refresh();
      _message(status == 'approved' ? 'Budget approved.' : 'Budget closed.');
    } catch (e) {
      _message(friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _money(num n) => widget.currencyCode + ' ' + n.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) => FutureBuilder<_BudgetData>(
    future: _data,
    builder: (context, snapshot) {
      return Stack(children: [
        RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 28, 20, 36), children: [
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Budgeting', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 4),
                Text('Plan spending by account and accounting period.', style: Theme.of(context).textTheme.bodyMedium),
              ])),
              if (_canManage && snapshot.hasData)
                FilledButton.icon(onPressed: _busy ? null : () => _createBudget(snapshot.data!), icon: const Icon(Icons.add), label: const Text('New budget')),
            ]),
            const SizedBox(height: 20),
            if (snapshot.connectionState != ConnectionState.done)
              const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
            else if (snapshot.hasError)
              _BudgetStateCard(title: 'Budgets could not be loaded', message: friendlyErrorMessage(snapshot.error!), icon: Icons.cloud_off_outlined, action: TextButton(onPressed: _refresh, child: const Text('Try again')))
            else if (snapshot.data!.years.isEmpty)
              const _BudgetStateCard(title: 'Set up a fiscal year first', message: 'Budgets use your organisation fiscal years and accounting periods. Create those in Setup before adding a budget.', icon: Icons.calendar_month_outlined)
            else if (snapshot.data!.budgets.isEmpty)
              _BudgetStateCard(title: 'No budgets yet', message: _canManage ? 'Create a draft budget, then add account amounts for each open accounting period.' : 'No budgets have been created for this organisation.', icon: Icons.pie_chart_outline)
            else
              ...snapshot.data!.budgets.map((b) => _budgetCard(b, snapshot.data!)),
          ]),
        ),
        if (_busy) const Positioned.fill(child: ColoredBox(color: Color(0x22000000), child: Center(child: CircularProgressIndicator()))),
      ]);
    },
  );

  Widget _budgetCard(Map<String, dynamic> budget, _BudgetData data) {
    final id = budget['id'] as String;
    final lines = data.lines.where((l) => l['budget_id'] == id).toList();
    final years = data.years.where((y) => y['id'] == budget['fiscal_year_id']).toList();
    final yearName = years.isEmpty ? 'Fiscal year' : years.first['name'] as String;
    final total = lines.fold<double>(0, (sum, line) => sum + _number(line['amount']));
    final status = budget['status'] as String? ?? 'draft';
    final accounts = {for (final a in data.accounts) a['id']: a};
    final periods = {for (final p in data.periods) p['id']: p};
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: ExpansionTile(
        title: Text(budget['name'] as String? ?? 'Budget', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(yearName + ' · ' + lines.length.toString() + ' lines · ' + _money(total)),
        trailing: _BudgetStatus(status: status),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          if (lines.isEmpty)
            const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('No budget lines have been added.'))
          else
            for (final line in lines)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(() {
                  final a = accounts[line['account_id']];
                  return a == null ? 'Account' : (a['code'] as String) + ' · ' + (a['name'] as String);
                }()),
                subtitle: Text(() {
                  final p = periods[line['period_id']];
                  final periodName = p == null ? 'Accounting period' : p['name'] as String;
                  final note = line['notes'] as String? ?? '';
                  return note.isEmpty ? periodName : periodName + ' · ' + note;
                }()),
                trailing: Text(_money(_number(line['amount'])), style: const TextStyle(fontWeight: FontWeight.w600)),
                onTap: status == 'draft' && _canManage ? () => _editLine(line) : null,
              ),
          if (_canManage && status == 'draft')
            Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 8, children: [
              OutlinedButton.icon(onPressed: _busy ? null : () => _addLine(budget, data), icon: const Icon(Icons.add, size: 17), label: const Text('Add line')),
              FilledButton(onPressed: _busy ? null : () => _changeStatus(budget, 'approved', data), child: const Text('Approve budget')),
            ])),
          if (_canManage && status == 'approved')
            Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: _busy ? null : () => _changeStatus(budget, 'closed', data), child: const Text('Close budget'))),
        ],
      ),
    );
  }
}

class _BudgetData {
  const _BudgetData({required this.budgets, required this.years, required this.periods, required this.accounts, required this.lines});
  final List<Map<String, dynamic>> budgets;
  final List<Map<String, dynamic>> years;
  final List<Map<String, dynamic>> periods;
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> lines;
}

class _BudgetStateCard extends StatelessWidget {
  const _BudgetStateCard({required this.title, required this.message, required this.icon, this.action});
  final String title;
  final String message;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Card(child: Padding(
    padding: const EdgeInsets.all(24),
    child: Column(children: [
      Icon(icon, size: 36, color: Theme.of(context).colorScheme.onSurfaceVariant),
      const SizedBox(height: 12),
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
      if (action != null) ...[const SizedBox(height: 12), action!],
    ]),
  ));
}

class _BudgetStatus extends StatelessWidget {
  const _BudgetStatus({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final color = status == 'approved'
        ? const Color(0xFF16845B)
        : status == 'closed'
            ? Theme.of(context).colorScheme.onSurfaceVariant
            : const Color(0xFFB7791F);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: .10), borderRadius: BorderRadius.circular(20)),
      child: Text(status.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
    );
  }
}

double _number(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? 0;
}
