import 'package:flutter/material.dart';

import '../../../core/widgets/bizflo_states.dart';

import '../../../core/friendly_error.dart';

import '../data/accounting_calendar_repository.dart';

class AccountingCalendarPage extends StatefulWidget {
  const AccountingCalendarPage({
    super.key,
    required this.organisationId,
    required this.permissions,
    required this.initialTab,
  });

  final String organisationId;
  final Set<String> permissions;
  final String initialTab;

  @override
  State<AccountingCalendarPage> createState() => _AccountingCalendarPageState();
}

class _AccountingCalendarPageState extends State<AccountingCalendarPage>
    with SingleTickerProviderStateMixin {
  final _repository = AccountingCalendarRepository();
  late final TabController _tabs;
  late Future<List<Map<String, dynamic>>> _years;
  late Future<List<Map<String, dynamic>>> _periods;

  bool get _canManage => widget.permissions.contains('accounting.manage');

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this,
        initialIndex: widget.initialTab == 'Accounting Period' ? 1 : 0);
    _reload();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _reload() {
    _years = _repository.fiscalYears(widget.organisationId);
    _periods = _repository.periods(widget.organisationId);
  }

  Future<void> _refresh() async {
    setState(_reload);
    await Future.wait([_years, _periods]);
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _createYear() async {
    final result = await _showDateForm('New fiscal year', 'Fiscal year name');
    if (result == null) return;
    try {
      await _repository.createFiscalYear(
        organisationId: widget.organisationId,
        name: result.name,
        startsOn: result.start,
        endsOn: result.end,
      );
      if (mounted) {
        setState(_reload);
        _message('Fiscal year created.');
      }
    } catch (error) {
      if (mounted) _message('Could not create fiscal year: ${friendlyErrorMessage(error)}');
    }
  }

  Future<void> _createPeriod(List<Map<String, dynamic>> years) async {
    final openYears = years.where((year) => year['status'] == 'open').toList();
    if (openYears.isEmpty) {
      _message('Create an open fiscal year before adding accounting periods.');
      return;
    }
    final result = await _showDateForm('New accounting period', 'Period name',
        fiscalYears: openYears);
    if (result == null || result.fiscalYearId == null) return;
    try {
      await _repository.createPeriod(
        organisationId: widget.organisationId,
        fiscalYearId: result.fiscalYearId!,
        name: result.name,
        startsOn: result.start,
        endsOn: result.end,
      );
      if (mounted) {
        setState(_reload);
        _message('Accounting period created.');
      }
    } catch (error) {
      if (mounted) _message('Could not create accounting period: ${friendlyErrorMessage(error)}');
    }
  }

  Future<_DateFormResult?> _showDateForm(String title, String nameLabel,
      {List<Map<String, dynamic>> fiscalYears = const []}) async {
    final form = GlobalKey<FormState>();
    final name = TextEditingController();
    DateTime? start;
    DateTime? end;
    String? yearId = fiscalYears.isEmpty ? null : fiscalYears.first['id'] as String;
    final result = await showDialog<_DateFormResult>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, refresh) {
        Future<void> choose(bool isStart) async {
          final picked = await showDatePicker(
            context: context,
            initialDate: isStart ? (start ?? DateTime.now()) : (end ?? start ?? DateTime.now()),
            firstDate: DateTime(1900),
            lastDate: DateTime(2200),
          );
          if (picked != null) refresh(() {
            if (isStart) {
              start = picked;
              if (end != null && end!.isBefore(picked)) end = null;
            } else {
              end = picked;
            }
          });
        }

        return AlertDialog(
    insetPadding: MediaQuery.sizeOf(context).width < 600
        ? EdgeInsets.zero
        : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    scrollable: true,
          title: Text(title),
          content: SizedBox(
            width: 420,
            child: Form(
              key: form,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextFormField(
                  controller: name,
                  autofocus: true,
                  decoration: InputDecoration(labelText: nameLabel),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a name'
                      : null,
                ),
                if (fiscalYears.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: yearId,
                    decoration: const InputDecoration(labelText: 'Fiscal year'),
                    items: fiscalYears.map((year) => DropdownMenuItem(
                      value: year['id'] as String,
                      child: Text(year['name'] as String),
                    )).toList(),
                    onChanged: (value) => refresh(() => yearId = value),
                  ),
                ],
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    onPressed: () => choose(true),
                    icon: const Icon(Icons.calendar_today, size: 16),
                    label: Text(start == null ? 'Start date' : _format(start!)),
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(
                    onPressed: () => choose(false),
                    icon: const Icon(Icons.event, size: 16),
                    label: Text(end == null ? 'End date' : _format(end!)),
                  )),
                ]),
                if (start != null && end != null && end!.isBefore(start!))
                  const Text('End date must be on or after start date.',
                      style: TextStyle(color: Colors.red)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (!form.currentState!.validate()) return;
                if (start == null || end == null || end!.isBefore(start!)) {
                  _message('Choose a valid start and end date.');
                  return;
                }
                Navigator.pop(dialogContext, _DateFormResult(
                  name: name.text.trim(), start: start!, end: end!,
                  fiscalYearId: yearId,
                ));
              },
              child: const Text('Create'),
            ),
          ],
        );
      }),
    );
    name.dispose();
    return result;
  }

  Future<void> _changeStatus({
    required String id,
    required String current,
    required bool isPeriod,
    required List<Map<String, dynamic>> periods,
  }) async {
    final next = current == 'open' ? 'closed' : 'locked';
    if (isPeriod && next == 'locked' && current != 'closed') return;
    if (!isPeriod && next == 'closed') {
      final hasOpen = periods.any((p) =>
          p['fiscal_year_id'] == id && p['status'] == 'open');
      if (hasOpen) {
        _message('Close all accounting periods before closing the fiscal year.');
        return;
      }
    }
    try {
      if (isPeriod) {
        await _repository.setPeriodStatus(id, next);
      } else {
        await _repository.setFiscalYearStatus(id, next);
      }
      if (mounted) {
        setState(_reload);
        _message('Status updated to $next.');
      }
    } catch (error) {
      if (mounted) _message('Could not update status: ${friendlyErrorMessage(error)}');
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _years,
    builder: (context, yearSnapshot) => FutureBuilder<List<Map<String, dynamic>>>(
      future: _periods,
      builder: (context, periodSnapshot) {
        if (yearSnapshot.connectionState != ConnectionState.done ||
            periodSnapshot.connectionState != ConnectionState.done) {
          return const BizFloLoadingState(rows: 4);
        }
        if (yearSnapshot.hasError || periodSnapshot.hasError) {
          return Center(child: Text('Could not load accounting calendar. '
              '${yearSnapshot.error ?? periodSnapshot.error}'));
        }
        final years = yearSnapshot.data ?? [];
        final periods = periodSnapshot.data ?? [];
        return Column(children: [
          Container(
            color: Theme.of(context).colorScheme.surface,
            child: TabBar(
              controller: _tabs,
              labelColor: const Color(0xFF1D36A8),
              unselectedLabelColor: const Color(0xFF667085),
              tabs: const [Tab(text: 'Fiscal Years'), Tab(text: 'Accounting Periods')],
            ),
          ),
          Expanded(child: TabBarView(controller: _tabs, children: [
            _list(
              title: 'Fiscal years',
              subtitle: 'Define the financial year used by your organisation.',
              empty: 'No fiscal years have been created.',
              rows: years,
              isPeriod: false,
              periods: periods,
              onAdd: _canManage ? _createYear : null,
            ),
            _list(
              title: 'Accounting periods',
              subtitle: 'Create reporting periods within an open fiscal year.',
              empty: 'No accounting periods have been created.',
              rows: periods,
              isPeriod: true,
              periods: periods,
              onAdd: _canManage ? () => _createPeriod(years) : null,
            ),
          ])),
        ]);
      },
    ),
  );

  Widget _list({
    required String title,
    required String subtitle,
    required String empty,
    required List<Map<String, dynamic>> rows,
    required bool isPeriod,
    required List<Map<String, dynamic>> periods,
    required VoidCallback? onAdd,
  }) => RefreshIndicator(
    onRefresh: _refresh,
    child: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
              const SizedBox(height: 5),
              Text(subtitle, style: const TextStyle(color: Color(0xFF667085))),
            ])),
          if (onAdd != null) FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 17),
            label: const Text('New'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1D36A8)),
          ),
        ]),
        const SizedBox(height: 20),
        if (rows.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface,
              border: Border.all(color: const Color(0xFFE5EAF2)),
              borderRadius: BorderRadius.circular(12)),
            child: Center(child: Text(empty, style: const TextStyle(color: Color(0xFF7B8496)))),
          )
        else
          ...rows.map((row) {
            final status = row['status'] as String? ?? 'open';

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface,
                border: Border.all(color: const Color(0xFFE5EAF2)),
                borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                const Icon(Icons.calendar_month_outlined, color: Color(0xFF667085)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row['name'] as String? ?? 'Unnamed',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text('${row['starts_on']}  to  ${row['ends_on']}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF667085))),
                  ])),
                _StatusChip(status: status),
                if (_canManage && status != 'locked')
                  PopupMenuButton<String>(
                    onSelected: (action) => _changeStatus(
                      id: row['id'] as String,
                      current: status,
                      isPeriod: isPeriod,
                      periods: periods,
                    ),
                    itemBuilder: (_) => [
                      if (status == 'open')
                        const PopupMenuItem(value: 'close', child: Text('Close')),
                      if (status == 'closed')
                        const PopupMenuItem(value: 'lock', child: Text('Lock')),
                    ],
                  ),
              ]),
            );
          }),
      ],
    ),
  );

  static String _format(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}

class _DateFormResult {
  const _DateFormResult({
    required this.name,
    required this.start,
    required this.end,
    this.fiscalYearId,
  });
  final String name;
  final DateTime start;
  final DateTime end;
  final String? fiscalYearId;
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(color: const Color(0xFFF1F1F1),
      borderRadius: BorderRadius.circular(20)),
    child: Text(status, style: const TextStyle(fontSize: 11)),
  );
}
