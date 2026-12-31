import 'package:flutter/material.dart';

import '../../../core/widgets/bizflo_states.dart';

import '../../../core/friendly_error.dart';
import '../data/financial_reports_repository.dart';

enum FinancialReportType { trialBalance, profitAndLoss, balanceSheet }

class FinancialReportPage extends StatefulWidget {
  const FinancialReportPage({super.key, required this.organisationId, required this.currencyCode, required this.type});
  final String organisationId;
  final String currencyCode;
  final FinancialReportType type;
  @override
  State<FinancialReportPage> createState() => _FinancialReportPageState();
}

class _FinancialReportPageState extends State<FinancialReportPage> {
  final _repository = FinancialReportsRepository();
  DateTime _from = DateTime(DateTime.now().year, 1, 1);
  DateTime _to = DateTime.now();
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _rows = [];

  String get _title => switch (widget.type) {
    FinancialReportType.trialBalance => 'Trial Balance',
    FinancialReportType.profitAndLoss => 'Profit and Loss',
    FinancialReportType.balanceSheet => 'Balance Sheet',
  };

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = switch (widget.type) {
        FinancialReportType.trialBalance => await _repository.trialBalance(organisationId: widget.organisationId, asOfDate: _to),
        FinancialReportType.profitAndLoss => await _repository.profitAndLoss(organisationId: widget.organisationId, fromDate: _from, toDate: _to),
        FinancialReportType.balanceSheet => await _repository.balanceSheet(organisationId: widget.organisationId, asOfDate: _to),
      };
      if (!mounted) return;
      setState(() { _rows = rows; _loading = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = friendlyErrorMessage(error); _loading = false; });
    }
  }

  Future<void> _pickDate(bool from) async {
    final selected = await showDatePicker(context: context, initialDate: from ? _from : _to, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (selected == null) return;
    setState(() {
      if (from) { _from = selected; if (_from.isAfter(_to)) _to = _from; }
      else { _to = selected; if (_to.isBefore(_from)) _from = _to; }
    });
    await _load();
  }

  double _sum(String type) => _rows.where((r) => r['account_type'] == type).fold(0, (s, r) => s + FinancialReportsRepository.amount(r['balance']));
  double get _debit => _rows.fold(0, (s, r) => s + FinancialReportsRepository.amount(r['debit']));
  double get _credit => _rows.fold(0, (s, r) => s + FinancialReportsRepository.amount(r['credit']));
  String _money(dynamic value) => '${widget.currencyCode} ${FinancialReportsRepository.amount(value).toStringAsFixed(2)}';
  String _date(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final range = widget.type == FinancialReportType.profitAndLoss;
    return ListView(padding: const EdgeInsets.all(24), children: [
      Row(children: [Expanded(child: Text(_title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600))), IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh), tooltip: 'Refresh')]),
      const SizedBox(height: 6),
      Text(range ? 'Posted activity: ${_date(_from)} to ${_date(_to)}' : 'Balances as at ${_date(_to)}', style: const TextStyle(color: Color(0xFF667085))),
      const SizedBox(height: 14),
      Wrap(spacing: 10, children: [
        if (range) OutlinedButton(onPressed: _loading ? null : () => _pickDate(true), child: Text('From: ${_date(_from)}')),
        OutlinedButton(onPressed: _loading ? null : () => _pickDate(false), child: Text('${range ? 'To' : 'As at'}: ${_date(_to)}')),
      ]),
      const SizedBox(height: 16),
      if (_loading) const BizFloLoadingState(rows: 5)
      else if (_error != null) _ReportMessage(_error!)
      else ...[
        Wrap(spacing: 12, runSpacing: 12, children: [
          if (widget.type == FinancialReportType.trialBalance) ...[
            _ReportMetric('Total debits', _money(_debit)),
            _ReportMetric('Total credits', _money(_credit)),
            _ReportMetric('Difference', _money(_debit - _credit)),
          ],
          if (widget.type == FinancialReportType.profitAndLoss) ...[
            _ReportMetric('Income', _money(_sum('income'))),
            _ReportMetric('Expenses', _money(_sum('expense'))),
            _ReportMetric('Net profit / (loss)', _money(_sum('income') - _sum('expense'))),
          ],
          if (widget.type == FinancialReportType.balanceSheet) ...[
            _ReportMetric('Assets', _money(_sum('asset'))),
            _ReportMetric('Liabilities + equity', _money(_sum('liability') + _sum('equity'))),
            _ReportMetric('Difference', _money(_sum('asset') - _sum('liability') - _sum('equity'))),
          ],
        ]),
        const SizedBox(height: 16),
        if (_rows.isEmpty) const _ReportMessage('No accounts are available for this report.')
        else Card(elevation: 0, clipBehavior: Clip.antiAlias, child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: DataTable(
          columns: const [DataColumn(label: Text('Account')), DataColumn(label: Text('Type')), DataColumn(numeric: true, label: Text('Debit')), DataColumn(numeric: true, label: Text('Credit')), DataColumn(numeric: true, label: Text('Balance'))],
          rows: _rows.map((r) => DataRow(cells: [
            DataCell(SizedBox(width: 240, child: Text('${r['account_code']}  ${r['account_name']}'))),
            DataCell(Text('${r['account_type']}')),
            DataCell(Text(_money(r['debit']))),
            DataCell(Text(_money(r['credit']))),
            DataCell(Text(_money(r['balance']), style: const TextStyle(fontWeight: FontWeight.w600))),
          ])).toList(),
        ))),
      ],
    ]);
  }
}

class _ReportMetric extends StatelessWidget {
  const _ReportMetric(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Container(width: 220, padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, border: Border.all(color: const Color(0xFFE5EAF2)), borderRadius: BorderRadius.circular(10)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF667085))), const SizedBox(height: 8), Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))]));
}

class _ReportMessage extends StatelessWidget {
  const _ReportMessage(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor, borderRadius: BorderRadius.circular(10)), child: Text(message));
}
