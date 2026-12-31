import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/friendly_error.dart';
import '../../../core/widgets/bizflo_states.dart';

class CustomerSupplierPage extends StatefulWidget {
  const CustomerSupplierPage({super.key, required this.organisationId, required this.purchase, required this.permissions});
  final String organisationId;
  final bool purchase;
  final Set<String> permissions;
  @override
  State<CustomerSupplierPage> createState() => _CustomerSupplierPageState();
}
class _CustomerSupplierPageState extends State<CustomerSupplierPage> {
  final db = Supabase.instance.client;
  final search = TextEditingController();
  Timer? timer;
  Future<List<Map<String, dynamic>>>? rows;
  bool inactive = false, busy = false;
  String get table => widget.purchase ? 'suppliers' : 'customers';
  String get code => widget.purchase ? 'supplier_code' : 'customer_code';
  String get label => widget.purchase ? 'supplier' : 'customer';
  bool get writable => widget.permissions.contains(widget.purchase ? 'procurement.write' : 'sales.write');
  @override
  void initState() { super.initState(); load(); }
  @override
  void dispose() { timer?.cancel(); search.dispose(); super.dispose(); }
  void load() {
    var q = db.from(table).select().eq('organization_id', widget.organisationId);
    if (!inactive) q = q.eq('is_active', true);
    final term = search.text.trim().replaceAll(RegExp(r'[%_,()]'), ' ');
    if (term.isNotEmpty) q = q.or('name.ilike.%' + term + '%,' + code + '.ilike.%' + term + '%');
    rows = q.order('name').limit(200).then((v) => v.cast<Map<String, dynamic>>());
  }
  void refresh() => setState(load);
  void changed(String _) { timer?.cancel(); timer = Timer(const Duration(milliseconds: 350), refresh); }
  String? clean(String? s) { final v = s?.trim() ?? ''; return v.isEmpty ? null : v; }
  void message(String s) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s))); }

  Future<void> edit({Map<String, dynamic>? row}) async {
    if (!writable || busy) return;
    final form = GlobalKey<FormState>();
    final names = ['name', 'contact_person', 'phone', 'email', 'address', 'tax_number', 'credit_limit'];
    final fields = <String, TextEditingController>{};
    for (final n in names) {
      fields[n] = TextEditingController(text: n == 'credit_limit' ? (row == null ? '0' : (row['credit_limit'] ?? 0).toString()) : (row?[n] as String? ?? ''));
    }
    final values = await showDialog<Map<String,String>>(context: context, builder: (ctx) => AlertDialog(
      title: Text((row == null ? 'Add ' : 'Edit ') + label),
      content: SizedBox(width: 420, child: Form(key: form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(controller: fields['name'], autofocus: true, decoration: const InputDecoration(labelText: 'Name *'), validator: (v) => v == null || v.trim().isEmpty ? 'Name is required' : null),
        if (widget.purchase) TextFormField(controller: fields['contact_person'], decoration: const InputDecoration(labelText: 'Contact person')),
        TextFormField(controller: fields['phone'], decoration: const InputDecoration(labelText: 'Phone')),
        TextFormField(controller: fields['email'], keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
        TextFormField(controller: fields['address'], maxLines: 2, decoration: const InputDecoration(labelText: 'Address')),
        TextFormField(controller: fields['tax_number'], decoration: const InputDecoration(labelText: 'Tax number')),
        if (!widget.purchase) TextFormField(controller: fields['credit_limit'], keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Credit limit'), validator: (v) { final d = double.tryParse(v ?? ''); return d == null || d < 0 ? 'Enter a valid amount' : null; }),
      ])))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () { if (form.currentState!.validate()) Navigator.pop(ctx, fields.map((k,v) => MapEntry(k,v.text.trim()))); }, child: const Text('Save')),
      ],
    ));
    for (final c in fields.values) { c.dispose(); }
    if (values == null || !mounted) return;
    setState(() => busy = true);
    try {
      final payload = <String,dynamic>{
        'name': values['name'], 'phone': clean(values['phone']), 'email': clean(values['email']),
        'address': clean(values['address']), 'tax_number': clean(values['tax_number']),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (widget.purchase) { payload['contact_person'] = clean(values['contact_person']); }
      else { payload['credit_limit'] = double.parse(values['credit_limit']!); }
      if (row == null) {
        payload.addAll({'organization_id': widget.organisationId, code: (widget.purchase ? 'SUP-' : 'CUS-') + const Uuid().v4().substring(0,8).toUpperCase(), 'created_by': db.auth.currentUser?.id});
        await db.from(table).insert(payload);
      } else {
        await db.from(table).update(payload).eq('organization_id', widget.organisationId).eq('id', row['id']);
      }
      if (mounted) { setState(load); message(label + (row == null ? ' added.' : ' updated.')); }
    } catch (e) { message('Could not save ' + label + ': ' + friendlyErrorMessage(e)); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> toggle(Map<String,dynamic> row, bool active) async {
    if (!writable || busy) return;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text((active ? 'Reactivate ' : 'Deactivate ') + label + '?'),
      content: Text(active ? 'This record will be available for new transactions.' : 'Existing invoices remain. This record will be hidden from new transactions.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx,true), child: Text(active ? 'Reactivate' : 'Deactivate'))],
    ));
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      await db.from(table).update({'is_active': active, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('organization_id', widget.organisationId).eq('id', row['id']);
      if (mounted) { setState(load); message(label + (active ? ' reactivated.' : ' deactivated.')); }
    } catch (e) { message('Could not update status: ' + friendlyErrorMessage(e)); }
    finally { if (mounted) setState(() => busy = false); }
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
    Column(children: [
      Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.purchase ? 'Suppliers' : 'Customers', style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w600)),
          Text(widget.purchase ? 'Manage suppliers for purchase invoices.' : 'Manage customers for sales invoices.', style: const TextStyle(color: Color(0xFF667085))),
        ])), if (writable) FilledButton.icon(onPressed: busy ? null : () => edit(), icon: const Icon(Icons.add), label: Text('Add ' + label))]),
        const SizedBox(height: 14),
        TextField(controller: search, onChanged: changed, decoration: InputDecoration(hintText: 'Search by name or code', prefixIcon: const Icon(Icons.search), border: const OutlineInputBorder(), suffixIcon: search.text.isEmpty ? null : IconButton(onPressed: () { search.clear(); refresh(); }, icon: const Icon(Icons.close)))),
        SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, title: const Text('Show inactive records'), value: inactive, onChanged: (v) => setState(() { inactive = v; load(); })),
      ])),
      Expanded(child: FutureBuilder<List<Map<String,dynamic>>>(future: rows, builder: (ctx,s) {
        if (s.connectionState != ConnectionState.done) return const BizFloLoadingState(rows: 4);
        if (s.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off), Text('Could not load ' + label + 's.'), Text(friendlyErrorMessage(s.error!)), TextButton(onPressed: refresh, child: const Text('Retry'))]));
        final data = s.data ?? [];
        if (data.isEmpty) return Center(child: Text('No ' + label + 's found.'));
        return RefreshIndicator(onRefresh: () async { refresh(); await rows; }, child: ListView.separated(padding: const EdgeInsets.all(20), itemCount: data.length, separatorBuilder: (_,__) => const SizedBox(height: 8), itemBuilder: (ctx,i) {
          final r = data[i], active = r['is_active'] == true;
          return Card(child: ListTile(
            leading: CircleAvatar(child: Icon(widget.purchase ? Icons.local_shipping_outlined : Icons.person_outline)),
            title: Text(r['name'] as String? ?? 'Unnamed'),
            subtitle: Text([r[code] as String? ?? '', if ((r['phone'] as String? ?? '').isNotEmpty) r['phone'] as String, if (!active) 'Inactive'].where((v) => v.isNotEmpty).join(' · ')),
            onTap: writable ? () => edit(row: r) : null,
            trailing: writable ? PopupMenuButton<String>(onSelected: (v) { if (v == 'edit') edit(row:r); if (v == 'status') toggle(r,!active); }, itemBuilder: (_) => [const PopupMenuItem(value:'edit',child:Text('Edit')), PopupMenuItem(value:'status',child:Text(active ? 'Deactivate' : 'Reactivate'))]) : null,
          ));
        }));
      })),
    ]),
    if (busy) const Positioned.fill(child: ColoredBox(color: Color(0x22000000), child: Center(child: CircularProgressIndicator()))),
  ]);
}
