import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class InvoiceRepository {
  InvoiceRepository({SupabaseClient? client}) : _client = client ?? Supabase.instance.client;
  final SupabaseClient _client;
  static const _uuid = Uuid();

  Future<List<Map<String, dynamic>>> loadAccounts(String organisationId) async {
    final rows = await _client.from('accounts')
        .select('id, code, name, account_type, is_active, is_control_account')
        .eq('organization_id', organisationId)
        .eq('is_active', true).order('code');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> loadCustomers(String organisationId) async {
    final rows = await _client.from('customers')
        .select('id, customer_code, name')
        .eq('organization_id', organisationId).eq('is_active', true).order('name');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> loadSuppliers(String organisationId) async {
    final rows = await _client.from('suppliers')
        .select('id, supplier_code, name')
        .eq('organization_id', organisationId).eq('is_active', true).order('name');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> loadSalesInvoices(String organisationId) async {
    final rows = await _client.from('sales_invoices')
        .select('id, invoice_number, customer_id, status, issue_date, due_date, grand_total, amount_paid, currency_code')
        .eq('organization_id', organisationId)
        .order('created_at', ascending: false).limit(100);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> loadSupplierBills(String organisationId) async {
    final rows = await _client.from('supplier_bills')
        .select('id, bill_number, supplier_id, status, bill_date, due_date, grand_total, amount_paid, currency_code')
        .eq('organization_id', organisationId)
        .order('created_at', ascending: false).limit(100);
    return rows.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> loadSalesDraft(String organisationId, String id) async {
    final header = await _client.from('sales_invoices').select()
        .eq('id', id).eq('organization_id', organisationId).single();
    final lines = await _client.from('sales_invoice_items').select()
        .eq('invoice_id', id).eq('organization_id', organisationId).order('line_number');
    return {'header': header, 'lines': lines};
  }

  Future<Map<String, dynamic>> loadSupplierBillDraft(String organisationId, String id) async {
    final header = await _client.from('supplier_bills').select()
        .eq('id', id).eq('organization_id', organisationId).single();
    final lines = await _client.from('supplier_bill_items').select()
        .eq('bill_id', id).eq('organization_id', organisationId).order('line_number');
    return {'header': header, 'lines': lines};
  }

  Future<String> saveSalesDraft({
    required String organisationId,
    String? invoiceId,
    required String? customerId,
    required DateTime issueDate,
    DateTime? dueDate,
    required String currencyCode,
    String? notes,
    required String receivableAccountId,
    String? taxAccountId,
    required List<Map<String, dynamic>> lines,
  }) async {
    final result = await _client.rpc('save_sales_invoice_draft', params: {
      'p_organization_id': organisationId,
      'p_invoice_id': invoiceId,
      'p_customer_id': customerId,
      'p_issue_date': _date(issueDate),
      'p_due_date': dueDate == null ? null : _date(dueDate),
      'p_currency_code': currencyCode,
      'p_notes': notes,
      'p_receivable_account_id': receivableAccountId,
      'p_tax_account_id': taxAccountId,
      'p_lines': lines,
      'p_idempotency_key': invoiceId == null ? _uuid.v4() : null,
    });
    return result as String;
  }

  Future<String> saveSupplierBillDraft({
    required String organisationId,
    String? billId,
    required String supplierId,
    required DateTime billDate,
    DateTime? dueDate,
    required String currencyCode,
    String? notes,
    required String payableAccountId,
    String? taxAccountId,
    required List<Map<String, dynamic>> lines,
  }) async {
    final result = await _client.rpc('save_supplier_bill_draft', params: {
      'p_organization_id': organisationId,
      'p_bill_id': billId,
      'p_supplier_id': supplierId,
      'p_bill_date': _date(billDate),
      'p_due_date': dueDate == null ? null : _date(dueDate),
      'p_currency_code': currencyCode,
      'p_notes': notes,
      'p_payable_account_id': payableAccountId,
      'p_tax_account_id': taxAccountId,
      'p_lines': lines,
      'p_idempotency_key': billId == null ? _uuid.v4() : null,
    });
    return result as String;
  }

  Future<void> submitSales(String organisationId, String id) async {
    await _client.rpc('submit_sales_invoice', params: {
      'p_organization_id': organisationId, 'p_invoice_id': id,
    });
  }

  Future<void> submitSupplierBill(String organisationId, String id) async {
    await _client.rpc('submit_supplier_bill', params: {
      'p_organization_id': organisationId, 'p_bill_id': id,
    });
  }

  Future<void> cancelSales(String organisationId, String id) async {
    await _client.rpc('cancel_sales_invoice', params: {
      'p_organization_id': organisationId, 'p_invoice_id': id,
    });
  }

  Future<void> cancelSupplierBill(String organisationId, String id) async {
    await _client.rpc('cancel_supplier_bill', params: {
      'p_organization_id': organisationId, 'p_bill_id': id,
    });
  }


  Future<List<Map<String, dynamic>>> loadPaymentAccounts(String organisationId) async {
    final rows = await _client.from('accounts')
        .select('id, code, name, account_type, is_active, is_control_account')
        .eq('organization_id', organisationId)
        .eq('account_type', 'asset')
        .eq('is_active', true)
        .eq('is_control_account', false)
        .order('code');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> recordPayment({
    required bool purchase,
    required String organisationId,
    required String documentId,
    required String paymentNumber,
    required double amount,
    required String currencyCode,
    required String method,
    required String accountId,
    String? reference,
    String? notes,
  }) async {
    final result = await _client.rpc(
      purchase ? 'record_supplier_payment' : 'record_customer_payment',
      params: {
        'p_organization_id': organisationId,
        if (purchase) 'p_supplier_bill_id': documentId else 'p_invoice_id': documentId,
        'p_payment_number': paymentNumber,
        'p_amount': amount,
        'p_currency_code': currencyCode,
        'p_payment_method': method,
        'p_idempotency_key': _uuid.v4(),
        'p_account_id': accountId,
        'p_reference_number': reference,
        'p_notes': notes,
      },
    );
    return Map<String, dynamic>.from(result as Map);
  }

  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}
