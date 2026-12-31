import 'package:flutter/material.dart';

import '../../../core/widgets/bizflo_states.dart';

import '../../../core/friendly_error.dart';

import '../data/invoice_repository.dart';

class InvoicePage extends StatefulWidget {
  const InvoicePage({
    super.key,
    required this.organisationId,
    required this.currencyCode,
    required this.permissions,
    required this.purchase,
  });

  final String organisationId;
  final String currencyCode;
  final Set<String> permissions;
  final bool purchase;

  @override
  State<InvoicePage> createState() => _InvoicePageState();
}

class _InvoicePageState extends State<InvoicePage> {
  final _repository = InvoiceRepository();
  late Future<_InvoiceData> _data;
  bool _busy = false;

  String get _permission => widget.purchase ? 'procurement.write' : 'sales.write';
  bool get _canWrite => widget.permissions.contains(_permission);
  bool get _canPost => _canWrite &&
      (widget.permissions.contains('accounting.write') ||
          widget.permissions.contains('accounting.manage'));

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _data = Future.wait([
      _repository.loadAccounts(widget.organisationId),
      _repository.loadCustomers(widget.organisationId),
      _repository.loadSuppliers(widget.organisationId),
      _repository.loadPaymentAccounts(widget.organisationId),
      widget.purchase
          ? _repository.loadSupplierBills(widget.organisationId)
          : _repository.loadSalesInvoices(widget.organisationId),
    ]).then((values) => _InvoiceData(
      values[0],
      values[1],
      values[2],
      values[3],
      values[4],
    ));
  }

  Future<void> _refresh() async {
    setState(_reload);
    await _data;
  }

  void _message(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  Future<void> _openEditor(_InvoiceData data, {String? documentId}) async {
    if (!_canWrite) return;
    Map<String, dynamic>? header;
    List<Map<String, dynamic>> lines = [];
    if (documentId != null) {
      final loaded = widget.purchase
          ? await _repository.loadSupplierBillDraft(widget.organisationId, documentId)
          : await _repository.loadSalesDraft(widget.organisationId, documentId);
      header = loaded['header'] as Map<String, dynamic>;
      lines = (loaded['lines'] as List).cast<Map<String, dynamic>>();
    }
    if (!mounted) return;
    final result = await showDialog<_InvoiceFormResult>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _InvoiceEditor(
        purchase: widget.purchase,
        canSubmit: _canPost,
        currencyCode: widget.currencyCode,
        accounts: data.accounts,
        customers: data.customers,
        suppliers: data.suppliers,
        header: header,
        lines: lines,
      ),
    );
    if (result == null) return;
    setState(() => _busy = true);
    try {
      final id = widget.purchase
          ? await _repository.saveSupplierBillDraft(
              organisationId: widget.organisationId,
              billId: documentId,
              supplierId: result.partyId!,
              billDate: result.date,
              dueDate: result.dueDate,
              currencyCode: widget.currencyCode,
              notes: result.notes,
              payableAccountId: result.controlAccountId,
              taxAccountId: result.taxAccountId,
              lines: result.lines,
            )
          : await _repository.saveSalesDraft(
              organisationId: widget.organisationId,
              invoiceId: documentId,
              customerId: result.partyId,
              issueDate: result.date,
              dueDate: result.dueDate,
              currencyCode: widget.currencyCode,
              notes: result.notes,
              receivableAccountId: result.controlAccountId,
              taxAccountId: result.taxAccountId,
              lines: result.lines,
            );
      if (result.submit) {
        if (widget.purchase) {
          await _repository.submitSupplierBill(widget.organisationId, id);
        } else {
          await _repository.submitSales(widget.organisationId, id);
        }
      }
      if (mounted) {
        setState(_reload);
        _message(result.submit ? 'Invoice submitted and posted.' : 'Draft saved.');
      }
    } catch (error) {
      _message('Could not save invoice: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit(String id) async {
    setState(() => _busy = true);
    try {
      if (widget.purchase) {
        await _repository.submitSupplierBill(widget.organisationId, id);
      } else {
        await _repository.submitSales(widget.organisationId, id);
      }
      if (mounted) {
        setState(_reload);
        _message('Invoice submitted and posted.');
      }
    } catch (error) {
      _message('Could not submit invoice: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recordPayment(_InvoiceData data, String id, Map<String, dynamic> row) async {
    final result = await showDialog<_PaymentResult>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _PaymentDialog(
        purchase: widget.purchase,
        currencyCode: row['currency_code'] as String? ?? widget.currencyCode,
        outstanding: (double.tryParse('${row['grand_total']}') ?? 0) -
            (double.tryParse('${row['amount_paid']}') ?? 0),
        accounts: data.paymentAccounts,
      ),
    );
    if (result == null) return;
    setState(() => _busy = true);
    try {
      final response = await _repository.recordPayment(
        purchase: widget.purchase,
        organisationId: widget.organisationId,
        documentId: id,
        paymentNumber: 'PAY-${DateTime.now().millisecondsSinceEpoch}',
        amount: result.amount,
        currencyCode: row['currency_code'] as String? ?? widget.currencyCode,
        method: result.method,
        accountId: result.accountId,
        reference: result.reference,
      );
      if (mounted) {
        setState(_reload);
        _message('Payment recorded. Journal: ${response['journal_id'] ?? 'posted'}');
      }
    } catch (error) {
      _message('Could not record payment: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
    insetPadding: MediaQuery.sizeOf(context).width < 600
        ? EdgeInsets.zero
        : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    scrollable: true,
        title: const Text('Cancel invoice?'),
        content: const Text(
          'Draft invoices will be cancelled. Posted invoices will be reversed in the current open accounting period. Invoices with payments must have those payments reversed first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep invoice'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel invoice'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      if (widget.purchase) {
        await _repository.cancelSupplierBill(widget.organisationId, id);
      } else {
        await _repository.cancelSales(widget.organisationId, id);
      }
      if (mounted) {
        setState(_reload);
        _message('Invoice cancelled.');
      }
    } catch (error) {
      _message('Could not cancel invoice: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_InvoiceData>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const BizFloLoadingState(rows: 4);
      }
      if (snapshot.hasError) {
        return Center(child: Text('Could not load invoices. ${friendlyErrorMessage(snapshot.error!)}'));
      }
      final data = snapshot.data!;
      final partyMap = {
        for (final party in widget.purchase ? data.suppliers : data.customers)
          party['id'] as String: party['name'] as String,
      };
      return Stack(children: [
        RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Row(children: [
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.purchase ? 'Purchase Invoices' : 'Sales Invoices',
                      style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      widget.purchase
                          ? 'Record supplier bills and post them to the ledger.'
                          : 'Create customer invoices and post them to the ledger.',
                      style: const TextStyle(color: Color(0xFF667085)),
                    ),
                  ],
                )),
                if (_canWrite)
                  FilledButton.icon(
                    onPressed: () => _openEditor(data),
                    icon: const Icon(Icons.add, size: 17),
                    label: Text(widget.purchase ? 'New purchase invoice' : 'New sales invoice'),
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1D36A8)),
                  ),
              ]),
              const SizedBox(height: 20),
              if (data.documents.isEmpty)
                _EmptyInvoices(purchase: widget.purchase)
              else
                ...data.documents.map((row) {
                  final id = row['id'] as String;
                  final status = row['status'] as String? ?? 'draft';
                  final partyId = (row[widget.purchase ? 'supplier_id' : 'customer_id']) as String?;
                  final number = row[widget.purchase ? 'bill_number' : 'invoice_number'] as String? ?? 'Invoice';
                  final date = row[widget.purchase ? 'bill_date' : 'issue_date'];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        Icon(
                          widget.purchase ? Icons.description_outlined : Icons.receipt_long_outlined,
                          color: const Color(0xFF667085),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(number, style: const TextStyle(fontWeight: FontWeight.w600)),
                            const SizedBox(height: 3),
                            Text(
                              '${partyMap[partyId] ?? (widget.purchase ? 'Supplier' : 'Walk-in customer')}  •  $date',
                              style: const TextStyle(fontSize: 12, color: Color(0xFF667085)),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${row['currency_code'] ?? widget.currencyCode} ${_money(row['grand_total'])}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        )),
                        Expanded(child: Text(
                          'Paid: ${_money(row['amount_paid'])}  •  Due: ${_money((double.tryParse('${row['grand_total']}') ?? 0) - (double.tryParse('${row['amount_paid']}') ?? 0))}',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF667085)),
                        )),
                        _InvoiceStatus(status),
                        if (_canPost && (status == 'posted' || status == 'partially_paid') &&
                            (double.tryParse('${row['grand_total']}') ?? 0) > (double.tryParse('${row['amount_paid']}') ?? 0))
                          TextButton(
                            onPressed: () => _recordPayment(data, id, row),
                            child: const Text('Record payment'),
                          ),
                        if (_canWrite && status == 'draft')
                          IconButton(
                            tooltip: 'Edit draft',
                            onPressed: () => _openEditor(data, documentId: id),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                        if (_canPost && status == 'draft')
                          TextButton(onPressed: () => _submit(id), child: const Text('Submit')),
                        if (_canWrite && status != 'cancelled' && (status == 'draft' || _canPost))
                          IconButton(
                            tooltip: 'Cancel invoice',
                            onPressed: () => _cancel(id),
                            icon: const Icon(Icons.cancel_outlined, color: Color(0xFF9B4545)),
                          ),
                      ]),
                    ),
                  );
                }),
            ],
          ),
        ),
        if (_busy)
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x22000000),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      ]);
    },
  );
}

class _InvoiceData {
  const _InvoiceData(this.accounts, this.customers, this.suppliers, this.paymentAccounts, this.documents);
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> customers;
  final List<Map<String, dynamic>> suppliers;
  final List<Map<String, dynamic>> paymentAccounts;
  final List<Map<String, dynamic>> documents;
}

class _InvoiceFormResult {
  const _InvoiceFormResult({
    required this.partyId,
    required this.date,
    required this.dueDate,
    required this.notes,
    required this.controlAccountId,
    required this.taxAccountId,
    required this.lines,
    required this.submit,
  });
  final String? partyId;
  final DateTime date;
  final DateTime? dueDate;
  final String? notes;
  final String controlAccountId;
  final String? taxAccountId;
  final List<Map<String, dynamic>> lines;
  final bool submit;
}

class _InvoiceLineDraft {
  _InvoiceLineDraft({
    this.productId,
    this.accountId,
    String description = '',
    String quantity = '1',
    String unitPrice = '',
    String discount = '0',
    String taxRate = '0',
  })  : description = TextEditingController(text: description),
        quantity = TextEditingController(text: quantity),
        unitPrice = TextEditingController(text: unitPrice),
        discount = TextEditingController(text: discount),
        taxRate = TextEditingController(text: taxRate);

  String? productId;
  String? accountId;
  final TextEditingController description;
  final TextEditingController quantity;
  final TextEditingController unitPrice;
  final TextEditingController discount;
  final TextEditingController taxRate;

  void dispose() {
    description.dispose();
    quantity.dispose();
    unitPrice.dispose();
    discount.dispose();
    taxRate.dispose();
  }
}

class _InvoiceEditor extends StatefulWidget {
  const _InvoiceEditor({
    required this.purchase,
    required this.canSubmit,
    required this.currencyCode,
    required this.accounts,
    required this.customers,
    required this.suppliers,
    required this.lines,
    this.header,
  });

  final bool purchase;
  final bool canSubmit;
  final String currencyCode;
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> customers;
  final List<Map<String, dynamic>> suppliers;
  final Map<String, dynamic>? header;
  final List<Map<String, dynamic>> lines;

  @override
  State<_InvoiceEditor> createState() => _InvoiceEditorState();
}

class _InvoiceEditorState extends State<_InvoiceEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _notes;
  late DateTime _date;
  DateTime? _dueDate;
  String? _partyId;
  String? _controlAccountId;
  String? _taxAccountId;
  late final List<_InvoiceLineDraft> _lines;

  List<Map<String, dynamic>> get _parties => widget.purchase ? widget.suppliers : widget.customers;
  List<Map<String, dynamic>> get _controlAccounts => widget.accounts.where((a) =>
      a['account_type'] == (widget.purchase ? 'liability' : 'asset') && a['is_control_account'] == true).toList();
  List<Map<String, dynamic>> get _taxAccounts => widget.accounts.where((a) =>
      a['account_type'] == (widget.purchase ? 'asset' : 'liability') && a['is_control_account'] != true).toList();
  List<Map<String, dynamic>> get _lineAccounts => widget.accounts.where((a) =>
      widget.purchase ? ((a['account_type'] == 'expense' || a['account_type'] == 'asset') && a['is_control_account'] != true)
          : a['account_type'] == 'income' && a['is_control_account'] != true).toList();

  @override
  void initState() {
    super.initState();
    _notes = TextEditingController(text: widget.header?['notes'] as String? ?? '');
    _date = DateTime.tryParse(
      widget.header?[widget.purchase ? 'bill_date' : 'issue_date'] as String? ?? '',
    ) ?? DateTime.now();
    _dueDate = DateTime.tryParse(widget.header?['due_date'] as String? ?? '');
    _partyId = widget.header?[widget.purchase ? 'supplier_id' : 'customer_id'] as String?;
    _controlAccountId = widget.header?[widget.purchase ? 'payable_account_id' : 'receivable_account_id'] as String?;
    _taxAccountId = widget.header?['tax_account_id'] as String?;
    _lines = widget.lines.isEmpty
        ? [_InvoiceLineDraft()]
        : widget.lines.map((row) => _InvoiceLineDraft(
            productId: row['product_id'] as String?,
            accountId: row['account_id'] as String?,
            description: row['description'] as String? ?? '',
            quantity: '${row['quantity'] ?? 1}',
            unitPrice: '${row[widget.purchase ? 'unit_cost' : 'unit_price'] ?? 0}',
            discount: '${row['discount_amount'] ?? 0}',
            taxRate: '${row['tax_rate'] ?? 0}',
          )).toList();
  }

  @override
  void dispose() {
    _notes.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  double _number(TextEditingController controller) => double.tryParse(controller.text.trim()) ?? 0;
  double get _total => _lines.fold(0.0, (sum, line) {
    final raw = _number(line.quantity) * _number(line.unitPrice) - _number(line.discount);
    final net = raw < 0 ? 0.0 : raw;
    return sum + net + net * _number(line.taxRate) / 100;
  });

  Future<void> _pickDate({required bool due}) async {
    final initial = due ? (_dueDate ?? _date) : _date;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2200),
    );
    if (picked != null) {
      setState(() {
        if (due) {
          _dueDate = picked;
        } else {
          _date = picked;
        }
      });
    }
  }

  void _finish(bool submit) {
    if (!_formKey.currentState!.validate()) return;
    if (_controlAccountId == null) {
      _error('Choose a ${widget.purchase ? 'payable' : 'receivable'} account.');
      return;
    }
    if (widget.purchase && _partyId == null) {
      _error('Choose a supplier.');
      return;
    }
    if (_dueDate != null && _dueDate!.isBefore(_date)) {
      _error('Due date cannot be earlier than invoice date.');
      return;
    }
    if (_lines.isEmpty || _lines.any((line) =>
        line.accountId == null ||
        line.description.text.trim().isEmpty ||
        _number(line.quantity) <= 0 ||
        _number(line.unitPrice) < 0 ||
        _number(line.discount) < 0 ||
        _number(line.taxRate) < 0 ||
        _number(line.taxRate) > 100 ||
        _number(line.discount) > _number(line.quantity) * _number(line.unitPrice))) {
      _error('Complete each line with a valid account, description, quantity, price and tax rate.');
      return;
    }
    final lines = _lines.map((line) => <String, dynamic>{
      'product_id': line.productId,
      'account_id': line.accountId,
      'description': line.description.text.trim(),
      'quantity': _number(line.quantity),
      if (widget.purchase) 'unit_cost': _number(line.unitPrice) else 'unit_price': _number(line.unitPrice),
      'discount_amount': _number(line.discount),
      'tax_rate': _number(line.taxRate),
    }).toList();
    if (submit && _total <= 0) {
      _error('Invoice total must be greater than zero.');
      return;
    }
    final result = _InvoiceFormResult(
      partyId: _partyId,
      date: _date,
      dueDate: _dueDate,
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      controlAccountId: _controlAccountId!,
      taxAccountId: _taxAccountId,
      lines: lines,
      submit: submit,
    );
    Navigator.pop(context, result);
  }

  void _error(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  String _accountLabel(Map<String, dynamic> row) => '${row['code']} · ${row['name']}';

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: MediaQuery.sizeOf(context).width < 600
        ? EdgeInsets.zero
        : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    scrollable: true,
    title: Text('${widget.header == null ? 'New' : 'Edit'} ${widget.purchase ? 'purchase invoice' : 'sales invoice'}'),
    content: SizedBox(
      width: MediaQuery.sizeOf(context).width > 900 ? 760 : MediaQuery.sizeOf(context).width * 0.88,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _partyId ?? '',
                decoration: InputDecoration(labelText: widget.purchase ? 'Supplier *' : 'Customer'),
                items: [
                  if (!widget.purchase) const DropdownMenuItem(value: '', child: Text('Walk-in customer')),
                  ..._parties.map((p) => DropdownMenuItem(
                    value: p['id'] as String,
                    child: Text('${p['name']}'),
                  )),
                ],
                onChanged: (value) => setState(() => _partyId = value == '' ? null : value),
                validator: (value) => widget.purchase && (value == null || value.isEmpty) ? 'Select a supplier' : null,
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 12, runSpacing: 8, children: [
                OutlinedButton.icon(
                  onPressed: () => _pickDate(due: false),
                  icon: const Icon(Icons.calendar_today, size: 15),
                  label: Text('${widget.purchase ? 'Bill' : 'Issue'} date: ${_date.toIso8601String().substring(0, 10)}'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _pickDate(due: true),
                  icon: const Icon(Icons.event, size: 15),
                  label: Text(_dueDate == null ? 'Set due date' : 'Due: ${_dueDate!.toIso8601String().substring(0, 10)}'),
                ),
                if (_dueDate != null)
                  TextButton(onPressed: () => setState(() => _dueDate = null), child: const Text('Clear due date')),
              ]),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _controlAccountId,
                decoration: InputDecoration(labelText: widget.purchase ? 'Accounts payable account *' : 'Accounts receivable account *'),
                items: _controlAccounts.map((a) => DropdownMenuItem(value: a['id'] as String, child: Text(_accountLabel(a)))).toList(),
                onChanged: (value) => setState(() => _controlAccountId = value),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _taxAccountId,
                decoration: InputDecoration(labelText: widget.purchase ? 'Input tax account (if applicable)' : 'Sales tax account (if applicable)'),
                items: [
                  const DropdownMenuItem<String>(value: null, child: Text('No tax account')),
                  ..._taxAccounts.map((a) => DropdownMenuItem(value: a['id'] as String, child: Text(_accountLabel(a)))),
                ],
                onChanged: (value) => setState(() => _taxAccountId = value),
              ),
              const SizedBox(height: 16),
              Row(children: [
                const Expanded(child: Text('Invoice lines', style: TextStyle(fontWeight: FontWeight.w600))),
                TextButton.icon(
                  onPressed: () => setState(() => _lines.add(_InvoiceLineDraft())),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add line'),
                ),
              ]),
              for (var index = 0; index < _lines.length; index++)
                _lineEditor(index),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Estimated total: ${widget.currencyCode} ${_money(_total)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      OutlinedButton(onPressed: () => _finish(false), child: const Text('Save draft')),
      if (widget.canSubmit)
        FilledButton(onPressed: () => _finish(true), child: const Text('Save and submit')),
    ],
  );

  Widget _lineEditor(int index) {
    final line = _lines[index];
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border.all(color: const Color(0xFFE5EAF2)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(children: [
        Row(children: [
          Expanded(
            child: TextFormField(
              controller: line.description,
              decoration: const InputDecoration(labelText: 'Description', isDense: true),
              validator: (value) => value == null || value.trim().isEmpty ? 'Required' : null,
            ),
          ),
          IconButton(
            tooltip: 'Remove line',
            onPressed: _lines.length <= 1 ? null : () => setState(() {
              _lines.removeAt(index).dispose();
            }),
            icon: const Icon(Icons.close, size: 18),
          ),
        ]),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: line.accountId,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: widget.purchase ? 'Expense or inventory account *' : 'Revenue account *',
            isDense: true,
          ),
          items: _lineAccounts.map((a) => DropdownMenuItem(
            value: a['id'] as String,
            child: Text(_accountLabel(a), overflow: TextOverflow.ellipsis),
          )).toList(),
          onChanged: (value) => setState(() => line.accountId = value),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, constraints) {
          final width = (constraints.maxWidth - 24) / 4;
          return Wrap(spacing: 8, runSpacing: 8, children: [
            SizedBox(width: width, child: TextFormField(
              controller: line.quantity,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Quantity', isDense: true),
              validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0 ? 'Invalid' : null,
            )),
            SizedBox(width: width, child: TextFormField(
              controller: line.unitPrice,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: widget.purchase ? 'Unit cost' : 'Unit price', isDense: true),
              validator: (v) => (double.tryParse(v ?? '') ?? -1) < 0 ? 'Invalid' : null,
            )),
            SizedBox(width: width, child: TextFormField(
              controller: line.discount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Discount', isDense: true),
              validator: (v) => (double.tryParse(v ?? '') ?? -1) < 0 ? 'Invalid' : null,
            )),
            SizedBox(width: width, child: TextFormField(
              controller: line.taxRate,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Tax %', isDense: true),
              validator: (v) {
                final value = double.tryParse(v ?? '') ?? -1;
                return value < 0 || value > 100 ? '0–100' : null;
              },
            )),
          ]);
        }),
      ]),
    );
  }
}


class _PaymentResult {
  const _PaymentResult(this.amount, this.accountId, this.method, this.reference);
  final double amount;
  final String accountId;
  final String method;
  final String? reference;
}

class _PaymentDialog extends StatefulWidget {
  const _PaymentDialog({
    required this.purchase,
    required this.currencyCode,
    required this.outstanding,
    required this.accounts,
  });
  final bool purchase;
  final String currencyCode;
  final double outstanding;
  final List<Map<String, dynamic>> accounts;

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  String? _accountId;
  String _method = 'cash';

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: MediaQuery.sizeOf(context).width < 600
        ? EdgeInsets.zero
        : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    scrollable: true,
    title: Text(widget.purchase ? 'Record supplier payment' : 'Record customer receipt'),
    content: SizedBox(
      width: 420,
      child: Form(
        key: _formKey,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text('Outstanding: ${widget.currencyCode} ${widget.outstanding.toStringAsFixed(2)}'),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Amount', border: OutlineInputBorder()),
            validator: (value) {
              final amount = double.tryParse(value ?? '');
              if (amount == null || amount <= 0 || amount > widget.outstanding) return 'Enter an amount within the outstanding balance';
              return null;
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _accountId,
            decoration: const InputDecoration(labelText: 'Cash or bank account', border: OutlineInputBorder()),
            items: widget.accounts.map((a) => DropdownMenuItem(
              value: a['id'] as String,
              child: Text('${a['code']} · ${a['name']}'),
            )).toList(),
            onChanged: (value) => setState(() => _accountId = value),
            validator: (value) => value == null ? 'Select an account' : null,
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _method,
            decoration: const InputDecoration(labelText: 'Payment method', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'cash', child: Text('Cash')),
              DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
              DropdownMenuItem(value: 'card', child: Text('Card')),
              DropdownMenuItem(value: 'mobile_money', child: Text('Mobile money')),
              DropdownMenuItem(value: 'other', child: Text('Other')),
            ],
            onChanged: (value) => setState(() => _method = value ?? 'cash'),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _reference,
            decoration: const InputDecoration(labelText: 'Reference number (optional)', border: OutlineInputBorder()),
          ),
        ]),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          Navigator.pop(context, _PaymentResult(
            double.parse(_amount.text.trim()), _accountId!, _method,
            _reference.text.trim().isEmpty ? null : _reference.text.trim(),
          ));
        },
        child: const Text('Post payment'),
      ),
    ],
  );
}

class _InvoiceStatus extends StatelessWidget {
  const _InvoiceStatus(this.status);
  final String status;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: const Color(0xFFEAF0FF),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(status.replaceAll('_', ' '), style: const TextStyle(fontSize: 11)),
  );
}

class _EmptyInvoices extends StatelessWidget {
  const _EmptyInvoices({required this.purchase});
  final bool purchase;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(36),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      border: Border.all(color: const Color(0xFFE5EAF2)),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(children: [
      Icon(purchase ? Icons.description_outlined : Icons.receipt_long_outlined,
        size: 34, color: const Color(0xFF98A2B3)),
      const SizedBox(height: 10),
      Text(
        purchase ? 'No purchase invoices yet' : 'No sales invoices yet',
        style: const TextStyle(color: Color(0xFF667085)),
      ),
    ]),
  );
}

String _money(dynamic value) {
  final number = value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
  return number.toStringAsFixed(2);
}
