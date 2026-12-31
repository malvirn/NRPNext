import 'package:flutter/material.dart';

import '../../../core/widgets/bizflo_states.dart';

import '../../../core/friendly_error.dart';

import '../data/journal_repository.dart';

class JournalEntryPage extends StatefulWidget {
  const JournalEntryPage({super.key, required this.organisationId, required this.permissions});
  final String organisationId;
  final Set<String> permissions;

  @override
  State<JournalEntryPage> createState() => _JournalEntryPageState();
}

class _JournalEntryPageState extends State<JournalEntryPage> {
  final _repository = JournalRepository();
  late Future<_JournalData> _data;
  bool _busy = false;
  bool get _canWrite => widget.permissions.contains('accounting.write') || _canManage;
  bool get _canManage => widget.permissions.contains('accounting.manage');

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _data = Future.wait([
      _repository.loadAccounts(widget.organisationId),
      _repository.loadPeriods(widget.organisationId),
      _repository.loadJournals(widget.organisationId),
    ]).then((v) => _JournalData(v[0], v[1], v[2]));
  }

  Future<void> _refresh() async {
    setState(_reload);
    await _data;
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _openEditor(_JournalData data, {String? journalId}) async {
    if (!_canWrite) return;
    Map<String, dynamic>? journal;
    List<Map<String, dynamic>> initialLines = [];
    if (journalId != null) {
      final loaded = await _repository.loadDraft(widget.organisationId, journalId);
      journal = loaded['journal'] as Map<String, dynamic>;
      initialLines = (loaded['lines'] as List).cast<Map<String, dynamic>>();
    }
    if (!mounted) return;
    final result = await showDialog<_JournalFormResult>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _JournalEditor(
        accounts: data.accounts,
        periods: data.periods,
        journal: journal,
        initialLines: initialLines,
      ),
    );
    if (result == null) return;
    setState(() => _busy = true);
    try {
      final id = await _repository.saveDraft(
        organisationId: widget.organisationId,
        journalId: journalId,
        periodId: result.periodId,
        journalDate: result.date,
        description: result.description,
        reference: result.reference,
        lines: result.lines,
      );
      if (result.submit) await _repository.submit(widget.organisationId, id);
      if (mounted) {
        setState(_reload);
        _message(result.submit ? 'Journal submitted for approval.' : 'Draft saved.');
      }
    } catch (error) {
      _message('Could not save journal: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _act(String id, String action) async {
    setState(() => _busy = true);
    try {
      if (action == 'approve') {
        await _repository.approve(widget.organisationId, id);
      } else {
        await _repository.post(widget.organisationId, id);
      }
      if (mounted) {
        setState(_reload);
        _message(action == 'approve' ? 'Journal approved.' : 'Journal posted.');
      }
    } catch (error) {
      _message('Could not $action journal: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_JournalData>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const BizFloLoadingState(rows: 4);
      }
      if (snapshot.hasError) return Center(child: Text('Could not load journals. ${friendlyErrorMessage(snapshot.error!)}'));
      final data = snapshot.data!;
      return Stack(children: [
        RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Row(children: [
                const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Journal Entry', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w600)),
                  SizedBox(height: 5),
                  Text('Record, submit and post balanced journal entries.', style: TextStyle(color: Color(0xFF667085))),
                ])),
                if (_canWrite) FilledButton.icon(
                  onPressed: () => _openEditor(data),
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('New journal'),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1D36A8)),
                ),
              ]),
              const SizedBox(height: 20),
              if (data.journals.isEmpty)
                const _EmptyJournalState()
              else
                ...data.journals.map((row) => _JournalCard(
                  row: row,
                  canWrite: _canWrite,
                  canManage: _canManage,
                  onEdit: () => _openEditor(data, journalId: row['id'] as String),
                  onApprove: () => _act(row['id'] as String, 'approve'),
                  onPost: () => _act(row['id'] as String, 'post'),
                )),
            ],
          ),
        ),
        if (_busy) const Positioned.fill(
          child: ColoredBox(color: Color(0x22000000), child: Center(child: CircularProgressIndicator())),
        ),
      ]);
    },
  );
}

class _JournalData {
  const _JournalData(this.accounts, this.periods, this.journals);
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> periods;
  final List<Map<String, dynamic>> journals;
}

class _JournalCard extends StatelessWidget {
  const _JournalCard({required this.row, required this.canWrite, required this.canManage,
    required this.onEdit, required this.onApprove, required this.onPost});
  final Map<String, dynamic> row;
  final bool canWrite, canManage;
  final VoidCallback onEdit, onApprove, onPost;

  @override
  Widget build(BuildContext context) {
    final status = row['status'] as String? ?? 'draft';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          const Icon(Icons.article_outlined, color: Color(0xFF667085)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(row['journal_number'] as String? ?? 'Journal', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text('${row['journal_date']}  •  ${row['description']}', style: const TextStyle(fontSize: 12, color: Color(0xFF667085))),
            const SizedBox(height: 5),
            Text('Debit ${row['total_debit'] ?? 0}  |  Credit ${row['total_credit'] ?? 0}',
              style: const TextStyle(fontSize: 12)),
          ])),
          _StatusPill(status),
          if (canWrite && status == 'draft')
            IconButton(tooltip: 'Edit draft', onPressed: onEdit, icon: const Icon(Icons.edit_outlined)),
          if (canManage && status == 'pending_approval')
            TextButton(onPressed: onApprove, child: const Text('Approve')),
          if (canManage && status == 'approved')
            FilledButton(onPressed: onPost, child: const Text('Post')),
        ]),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.status);
  final String status;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(color: const Color(0xFFEAF0FF), borderRadius: BorderRadius.circular(20)),
    child: Text(status.replaceAll('_', ' '), style: const TextStyle(fontSize: 11)),
  );
}

class _EmptyJournalState extends StatelessWidget {
  const _EmptyJournalState();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(36),
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, border: Border.all(color: const Color(0xFFE5EAF2)), borderRadius: BorderRadius.circular(12)),
    child: const Column(children: [
      Icon(Icons.receipt_long_outlined, size: 34, color: Color(0xFF98A2B3)),
      SizedBox(height: 10),
      Text('No journal entries yet', style: TextStyle(color: Color(0xFF667085))),
    ]),
  );
}

class _JournalFormResult {
  const _JournalFormResult({required this.periodId, required this.date, required this.description,
    required this.reference, required this.lines, required this.submit});
  final String? periodId;
  final DateTime date;
  final String description;
  final String? reference;
  final List<Map<String, dynamic>> lines;
  final bool submit;
}

class _LineDraft {
  _LineDraft({this.accountId, this.description = '', this.debit = '', this.credit = ''});
  String? accountId;
  String description;
  String debit;
  String credit;
}

class _JournalEditor extends StatefulWidget {
  const _JournalEditor({required this.accounts, required this.periods, this.journal, required this.initialLines});
  final List<Map<String, dynamic>> accounts, periods;
  final Map<String, dynamic>? journal;
  final List<Map<String, dynamic>> initialLines;
  @override
  State<_JournalEditor> createState() => _JournalEditorState();
}

class _JournalEditorState extends State<_JournalEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _description;
  late final TextEditingController _reference;
  late DateTime _date;
  String? _periodId;
  late List<_LineDraft> _lines;

  @override
  void initState() {
    super.initState();
    _description = TextEditingController(text: widget.journal?['description'] as String? ?? '');
    _reference = TextEditingController(text: widget.journal?['reference'] as String? ?? '');
    _date = DateTime.tryParse(widget.journal?['journal_date'] as String? ?? '') ?? DateTime.now();
    _periodId = widget.journal?['period_id'] as String?;
    _lines = widget.initialLines.isEmpty
        ? [_LineDraft(), _LineDraft()]
        : widget.initialLines.map((line) => _LineDraft(
            accountId: line['account_id'] as String?,
            description: line['description'] as String? ?? '',
            debit: '${line['debit'] ?? 0}' == '0' ? '' : '${line['debit']}',
            credit: '${line['credit'] ?? 0}' == '0' ? '' : '${line['credit']}',
          )).toList();
  }

  @override
  void dispose() {
    _description.dispose();
    _reference.dispose();
    super.dispose();
  }

  double _amount(String value) => double.tryParse(value.trim()) ?? 0;
  double get _debits => _lines.fold(0, (sum, line) => sum + _amount(line.debit));
  double get _credits => _lines.fold(0, (sum, line) => sum + _amount(line.credit));

  Future<void> _pickDate() async {
    final picked = await showDatePicker(context: context, initialDate: _date,
      firstDate: DateTime(1900), lastDate: DateTime(2200));
    if (picked != null) setState(() => _date = picked);
  }

  void _finish(bool submit) {
    if (!_form.currentState!.validate()) return;
    if (_lines.length < 2 || _lines.any((l) => l.accountId == null ||
        (_amount(l.debit) > 0) == (_amount(l.credit) > 0))) {
      _showError('Choose an account and enter either a debit or a credit on every line.');
      return;
    }
    if (submit && (_debits <= 0 || (_debits - _credits).abs() > 0.0001)) {
      _showError('The journal must balance before it can be submitted.');
      return;
    }
    Navigator.pop(context, _JournalFormResult(
      periodId: _periodId, date: _date, description: _description.text.trim(),
      reference: _reference.text.trim().isEmpty ? null : _reference.text.trim(),
      lines: _lines.map((line) => {
        'account_id': line.accountId,
        'description': line.description.trim(),
        'debit': _amount(line.debit),
        'credit': _amount(line.credit),
      }).toList(),
      submit: submit,
    ));
  }

  void _showError(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: MediaQuery.sizeOf(context).width < 600
        ? EdgeInsets.zero
        : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    scrollable: true,
    title: Text(widget.journal == null ? 'New journal entry' : 'Edit journal draft'),
    content: SizedBox(
      width: 820,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 12, runSpacing: 10, children: [
              SizedBox(width: 220, child: OutlinedButton.icon(onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today, size: 16), label: Text(_date.toIso8601String().substring(0, 10)))),
              SizedBox(width: 260, child: DropdownButtonFormField<String>(
                value: _periodId,
                decoration: const InputDecoration(labelText: 'Accounting period'),
                items: widget.periods.map((p) => DropdownMenuItem<String>(
                  value: p['id'] as String,
                  child: Text('${p['name']} (${p['starts_on']} to ${p['ends_on']})', overflow: TextOverflow.ellipsis),
                )).toList(),
                onChanged: (value) => setState(() => _periodId = value),
                validator: (value) => value == null ? 'Select an open period' : null,
              )),
            ]),
            const SizedBox(height: 10),
            TextFormField(controller: _description, decoration: const InputDecoration(labelText: 'Description'),
              validator: (v) => v == null || v.trim().isEmpty ? 'Description is required' : null),
            const SizedBox(height: 10),
            TextFormField(controller: _reference, decoration: const InputDecoration(labelText: 'Reference (optional)')),
            const SizedBox(height: 18),
            Row(children: [
              const Expanded(child: Text('Journal lines', style: TextStyle(fontWeight: FontWeight.w600))),
              TextButton.icon(onPressed: () => setState(() => _lines.add(_LineDraft())),
                icon: const Icon(Icons.add, size: 16), label: const Text('Add line')),
            ]),
            for (var i = 0; i < _lines.length; i++) _lineEditor(i),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFF6F6F6), borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text('Debits: ${_debits.toStringAsFixed(2)}'),
                Text('Credits: ${_credits.toStringAsFixed(2)}'),
                Text('Difference: ${(_debits - _credits).abs().toStringAsFixed(2)}',
                  style: TextStyle(fontWeight: FontWeight.w600,
                    color: (_debits - _credits).abs() < 0.0001 ? Colors.green : Colors.red)),
              ]),
            ),
          ]),
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      OutlinedButton(onPressed: () => _finish(false), child: const Text('Save draft')),
      FilledButton(onPressed: () => _finish(true), child: const Text('Submit for approval')),
    ],
  );

  Widget _lineEditor(int index) {
    final line = _lines[index];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE5EAF2)), borderRadius: BorderRadius.circular(8)),
      child: Column(children: [
        Row(children: [
          Expanded(child: DropdownButtonFormField<String>(
            value: line.accountId,
            isExpanded: true,
            decoration: InputDecoration(labelText: 'Account ${index + 1}'),
            items: widget.accounts.map((a) => DropdownMenuItem<String>(
              value: a['id'] as String, child: Text('${a['code']} · ${a['name']}', overflow: TextOverflow.ellipsis),
            )).toList(),
            onChanged: (value) => setState(() => line.accountId = value),
          )),
          IconButton(tooltip: 'Remove line', onPressed: _lines.length <= 2 ? null :
            () => setState(() => _lines.removeAt(index)), icon: const Icon(Icons.delete_outline, size: 18)),
        ]),
        const SizedBox(height: 5),
        Row(children: [
          Expanded(child: TextFormField(initialValue: line.description, decoration: const InputDecoration(labelText: 'Line description'),
            onChanged: (v) => line.description = v)),
          const SizedBox(width: 8),
          Expanded(child: TextFormField(initialValue: line.debit, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Debit'), onChanged: (v) => setState(() { line.debit = v; if (_amount(v) > 0) line.credit = ''; }))),
          const SizedBox(width: 8),
          Expanded(child: TextFormField(initialValue: line.credit, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Credit'), onChanged: (v) => setState(() { line.credit = v; if (_amount(v) > 0) line.debit = ''; }))),
        ]),
      ]),
    );
  }
}

class GeneralLedgerPage extends StatefulWidget {
  const GeneralLedgerPage({super.key, required this.organisationId});
  final String organisationId;
  @override
  State<GeneralLedgerPage> createState() => _GeneralLedgerPageState();
}

class _GeneralLedgerPageState extends State<GeneralLedgerPage> {
  final _repository = JournalRepository();
  late DateTime _from, _to;
  String? _accountId;
  late Future<_LedgerData> _data;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _from = DateTime(now.year, 1, 1);
    _to = now;
    _reload();
  }

  void _reload() {
    _data = Future.wait([
      _repository.loadAllAccounts(widget.organisationId),
      _repository.generalLedger(organisationId: widget.organisationId, from: _from, to: _to, accountId: _accountId),
    ]).then((v) => _LedgerData(v[0], v[1]));
  }

  Future<void> _refresh() async { setState(_reload); await _data; }

  Future<void> _pickDate(bool from) async {
    final value = await showDatePicker(context: context, initialDate: from ? _from : _to,
      firstDate: DateTime(1900), lastDate: DateTime(2200));
    if (value != null) setState(() {
      if (from) _from = value; else _to = value;
      _reload();
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_LedgerData>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const BizFloLoadingState(rows: 4);
      if (snapshot.hasError) return Center(child: Text('Could not load general ledger. ${friendlyErrorMessage(snapshot.error!)}'));
      final data = snapshot.data!;
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const Text('General Ledger', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w600)),
          const SizedBox(height: 5),
          const Text('Posted journal activity by account.', style: TextStyle(color: Color(0xFF667085))),
          const SizedBox(height: 18),
          Wrap(spacing: 10, runSpacing: 10, children: [
            OutlinedButton.icon(onPressed: () => _pickDate(true), icon: const Icon(Icons.calendar_today, size: 16),
              label: Text('From ${_from.toIso8601String().substring(0, 10)}')),
            OutlinedButton.icon(onPressed: () => _pickDate(false), icon: const Icon(Icons.event, size: 16),
              label: Text('To ${_to.toIso8601String().substring(0, 10)}')),
            SizedBox(width: 280, child: DropdownButtonFormField<String>(
              value: _accountId,
              decoration: const InputDecoration(labelText: 'Account', border: OutlineInputBorder()),
              items: [const DropdownMenuItem<String>(value: null, child: Text('All accounts')),
                ...data.accounts.map((a) => DropdownMenuItem<String>(value: a['id'] as String,
                  child: Text('${a['code']} · ${a['name']}', overflow: TextOverflow.ellipsis)))],
              onChanged: (value) => setState(() { _accountId = value; _reload(); }),
            )),
          ]),
          const SizedBox(height: 16),
          if (data.rows.isEmpty)
            const _EmptyJournalState()
          else
            ...data.rows.map((row) => Card(
              margin: const EdgeInsets.only(bottom: 7),
              child: ListTile(
                dense: true,
                title: Text('${row['account_code']} · ${row['account_name']}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${row['journal_date']}  •  ${row['journal_number']}\n${row['journal_description']}'),
                isThreeLine: true,
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('Dr ${row['debit']}  Cr ${row['credit']}', style: const TextStyle(fontSize: 12)),
                  Text('Balance ${(row['running_balance'] as num).toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              ),
            )),
        ]),
      );
    },
  );
}

class _LedgerData {
  const _LedgerData(this.accounts, this.rows);
  final List<Map<String, dynamic>> accounts, rows;
}
