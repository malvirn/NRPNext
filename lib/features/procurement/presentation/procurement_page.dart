import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/friendly_error.dart';

class ProcurementPage extends StatefulWidget {
  const ProcurementPage({super.key, required this.organisationId, required this.currencyCode, required this.permissions, this.initialSection = 'Purchase Orders'});
  final String organisationId;
  final String currencyCode;
  final Set<String> permissions;
  final String initialSection;
  @override State<ProcurementPage> createState() => _ProcurementPageState();
}

class _ProcurementPageState extends State<ProcurementPage> {
  static const _sections = ['Purchase Orders', 'Goods Receipts', 'Stock Adjustments', 'Customer Returns', 'Supplier Returns'];
  late String _section;
  late Future<_ProcurementData> _data;
  bool _busy = false;
  final _uuid = const Uuid();
  SupabaseClient get _db => Supabase.instance.client;
  bool get _canProcure => widget.permissions.contains('procurement.write');
  bool get _canStock => widget.permissions.contains('inventory.write');
  bool get _canSales => widget.permissions.contains('sales.write');

  @override void initState() { super.initState(); _section = _sections.contains(widget.initialSection) ? widget.initialSection : _sections.first; _data = _load(); }
  Future<_ProcurementData> _load() async {
    final rows = await Future.wait<dynamic>([
      _db.from('purchase_orders').select('id,order_number,status,order_date,expected_date,grand_total,supplier_id,notes').eq('organization_id',widget.organisationId).order('created_at',ascending:false).limit(150),
      _db.from('goods_receipts').select('id,receipt_number,status,received_at,purchase_order_id,warehouse_id').eq('organization_id',widget.organisationId).order('created_at',ascending:false).limit(150),
      _db.from('stock_adjustments').select('id,adjustment_number,status,reason,notes,warehouse_id,requested_by,created_at').eq('organization_id',widget.organisationId).order('created_at',ascending:false).limit(150),
      _db.from('sales_returns').select('id,return_number,status,reason,return_total,invoice_id,created_at,warehouse_id,journal_id').eq('organization_id',widget.organisationId).order('created_at',ascending:false).limit(150),
      _db.from('supplier_returns').select('id,return_number,status,reason,return_total,supplier_bill_id,created_at,journal_id').eq('organization_id',widget.organisationId).order('created_at',ascending:false).limit(150),
      _db.from('sales_invoices').select('id,invoice_number,status,customer_id,grand_total').eq('organization_id',widget.organisationId).inFilter('status',['posted','partially_paid','paid']).order('created_at',ascending:false).limit(150),
      _db.from('supplier_bills').select('id,bill_number,status,supplier_id,grand_total').eq('organization_id',widget.organisationId).inFilter('status',['posted','partially_paid','paid']).order('created_at',ascending:false).limit(150),
      _db.from('suppliers').select('id,code,name').eq('organization_id',widget.organisationId).eq('is_active',true).order('name'),
      _db.from('products').select('id,sku,name,cost_price,track_stock,is_active').eq('organization_id',widget.organisationId).eq('is_active',true).order('name'),
      _db.from('warehouses').select('id,code,name,is_active').eq('organization_id',widget.organisationId).eq('is_active',true).order('name'),
    ]);
    return _ProcurementData(
      orders: _maps(rows[0]), receipts: _maps(rows[1]), adjustments: _maps(rows[2]), returns: _maps(rows[3]),
      supplierReturns: _maps(rows[4]), invoices: _maps(rows[5]), supplierBills: _maps(rows[6]),
      suppliers: _maps(rows[7]), products: _maps(rows[8]), warehouses: _maps(rows[9]),
    );
  }
  List<Map<String,dynamic>> _maps(dynamic v) => List<Map<String,dynamic>>.from(v as List);
  Future<void> _refresh() async { setState(() => _data = _load()); await _data; }
  void _message(String v) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(v))); }
  String _label(List<Map<String,dynamic>> rows,String id,String field) => rows.where((e)=>e['id']==id).map((e)=>e[field]?.toString()??'').isEmpty ? 'Unknown' : rows.firstWhere((e)=>e['id']==id)[field]?.toString() ?? 'Unknown';
  double _num(dynamic v) => double.tryParse(v?.toString() ?? '') ?? 0;

  Future<void> _run(Future<dynamic> Function() action,String success) async {
    if (_busy) return; setState(()=>_busy=true);
    try { await action(); await _refresh(); _message(success); }
    catch(e) { _message(friendlyErrorMessage(e)); }
    finally { if(mounted) setState(()=>_busy=false); }
  }

  Future<void> _newOrder(_ProcurementData d) async {
    if(!_canProcure) return;
    if(d.suppliers.isEmpty || d.products.isEmpty) { _message('Add an active supplier and products before creating a purchase order.'); return; }
    String supplier=d.suppliers.first['id'] as String;
    final note=TextEditingController(); final productId=TextEditingController(text:d.products.first['id'] as String);
    final qty=TextEditingController(text:'1'), cost=TextEditingController(text:_num(d.products.first['cost_price']).toStringAsFixed(2));
    String selectedProduct=d.products.first['id'] as String;
    final form=GlobalKey<FormState>();
    final result=await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(
      title:const Text('New purchase order'),
      content:Form(key:form,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<String>(initialValue:supplier,isExpanded:true,decoration:const InputDecoration(labelText:'Supplier'),items:d.suppliers.map((s)=>DropdownMenuItem(value:s['id'] as String,child:Text('${s['name']} · ${s['code']??''}'))).toList(),onChanged:(v)=>supplier=v??supplier),
        const SizedBox(height:10),
        DropdownButtonFormField<String>(value:selectedProduct,isExpanded:true,decoration:const InputDecoration(labelText:'First product line'),items:d.products.map((p)=>DropdownMenuItem(value:p['id'] as String,child:Text('${p['sku']} · ${p['name']}',overflow:TextOverflow.ellipsis))).toList(),onChanged:(v){selectedProduct=v??selectedProduct;cost.text=_num(d.products.firstWhere((p)=>p['id']==selectedProduct)['cost_price']).toStringAsFixed(2);}),
        const SizedBox(height:10),
        TextFormField(controller:qty,decoration:const InputDecoration(labelText:'Quantity'),keyboardType:const TextInputType.numberWithOptions(decimal:true),validator:(v)=>_num(v)>0?null:'Enter a quantity above zero'),
        const SizedBox(height:10),
        TextFormField(controller:cost,decoration:InputDecoration(labelText:'Unit cost (${widget.currencyCode})'),keyboardType:const TextInputType.numberWithOptions(decimal:true),validator:(v)=>_num(v)>=0?null:'Enter a valid cost'),
        const SizedBox(height:10),
        TextField(controller:note,decoration:const InputDecoration(labelText:'Notes (optional)')),
        const SizedBox(height:6),
        const Text('This creates a draft purchase order with one product line.',style:TextStyle(fontSize:12)),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:(){if(form.currentState!.validate())Navigator.pop(c,[supplier,selectedProduct,qty.text,cost.text,note.text]);},child:const Text('Create draft'))],
    ));
    note.dispose();qty.dispose();cost.dispose();productId.dispose();
    if(result==null||!mounted)return;
    await _run(() async {
      final id=_uuid.v4(); final product=d.products.firstWhere((p)=>p['id']==result[1]);
      await _db.from('purchase_orders').insert({'id':id,'organization_id':widget.organisationId,'supplier_id':result[0],'order_number':'PO-${DateTime.now().millisecondsSinceEpoch}','status':'draft','order_date':DateTime.now().toIso8601String().substring(0,10),'currency_code':widget.currencyCode,'notes':result[4].trim().isEmpty?null:result[4].trim(),'created_by':_db.auth.currentUser?.id});
      final q=_num(result[2]), c=_num(result[3]), total=q*c;
      await _db.from('purchase_order_items').insert({'organization_id':widget.organisationId,'purchase_order_id':id,'product_id':product['id'],'description':product['name'],'quantity_ordered':q,'unit_cost':c,'discount_amount':0,'tax_rate':0,'line_total':total});
      await _db.from('purchase_orders').update({'subtotal':total,'grand_total':total}).eq('id',id).eq('organization_id',widget.organisationId);
    },'Draft purchase order created.');
  }

  Future<void> _submitOrder(Map<String,dynamic> order) async {
    if(!_canProcure)return;
    await _run(() async { await _db.from('purchase_orders').update({'status':'pending_approval','updated_at':DateTime.now().toUtc().toIso8601String()}).eq('id',order['id']).eq('organization_id',widget.organisationId); },'Purchase order submitted for approval.');
  }
  Future<void> _decideOrder(Map<String,dynamic> order,bool approve) async {
    if(!_canProcure)return;
    await _run(() async { await _db.rpc('approve_purchase_order',params:{'p_organization_id':widget.organisationId,'p_purchase_order_id':order['id'],'p_approve':approve,'p_reason':approve?'Approved':'Rejected'}); },approve?'Purchase order approved.':'Purchase order rejected.');
  }

  Future<void> _newReceipt(_ProcurementData d) async {
    if(!_canProcure||!_canStock)return;
    final orders=d.orders.where((o)=>['approved','sent','partially_received'].contains(o['status'])).toList();
    final warehouses=d.warehouses;
    if(orders.isEmpty||warehouses.isEmpty){_message('You need an approved purchase order and an active warehouse.');return;}
    String orderId=orders.first['id'] as String, warehouseId=warehouses.first['id'] as String;
    final chosen=await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(title:const Text('Receive purchase order'),content:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(initialValue:orderId,isExpanded:true,decoration:const InputDecoration(labelText:'Purchase order'),items:orders.map((o)=>DropdownMenuItem(value:o['id'] as String,child:Text(o['order_number'].toString()+' · '+o['status'].toString()))).toList(),onChanged:(v)=>orderId=v??orderId),
      const SizedBox(height:12),
      DropdownButtonFormField<String>(initialValue:warehouseId,isExpanded:true,decoration:const InputDecoration(labelText:'Receive into warehouse'),items:warehouses.map((w)=>DropdownMenuItem(value:w['id'] as String,child:Text(w['name'].toString()+' · '+w['code'].toString()))).toList(),onChanged:(v)=>warehouseId=v??warehouseId),
    ]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,[orderId,warehouseId]),child:const Text('Continue'))]));
    if(chosen==null||!mounted)return;
    final lines=await _db.from('purchase_order_items').select('id,product_id,quantity_ordered,unit_cost,description').eq('organization_id',widget.organisationId).eq('purchase_order_id',chosen[0]);
    if((lines as List).isEmpty){_message('Purchase order has no lines.');return;}
    final controllers=<TextEditingController>[];
    final remaining=<double>[];
    for(final line in lines){
      final prior=await _db.from('goods_receipt_items').select('quantity_received,goods_receipts!inner(status)').eq('organization_id',widget.organisationId).eq('purchase_order_item_id',line['id']).eq('goods_receipts.status','posted');
      final received=prior.fold<double>(0,(sum,e)=>sum+_num(e['quantity_received']));
      final left=(_num(line['quantity_ordered'])-received).clamp(0,double.infinity).toDouble();
      remaining.add(left);
      controllers.add(TextEditingController(text:left.toString()));
    }
    final form=GlobalKey<FormState>();
    final quantities=await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(title:const Text('Delivery quantities'),content:Form(key:form,child:SizedBox(width:420,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      for(var i=0;i<lines.length;i++)Padding(padding:const EdgeInsets.only(bottom:10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(lines[i]['description']?.toString()??'Purchase order line',style:const TextStyle(fontWeight:FontWeight.w600)),
        Text('Outstanding: '+remaining[i].toString()),
        TextFormField(controller:controllers[i],keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Quantity received'),validator:(v)=>_num(v)>=0&&_num(v)<=remaining[i]?null:'Enter 0 to '+remaining[i].toString()),
      ])),
    ])))),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>form.currentState!.validate()?Navigator.pop(c,controllers.map((x)=>x.text).toList()):null,child:const Text('Create receipt'))]));
    for(final controller in controllers){controller.dispose();}
    if(quantities==null||quantities.every((v)=>_num(v)<=0))return;
    await _run(() async {
      final id=_uuid.v4();
      await _db.from('goods_receipts').insert({'id':id,'organization_id':widget.organisationId,'purchase_order_id':chosen[0],'warehouse_id':chosen[1],'receipt_number':'GR-'+DateTime.now().millisecondsSinceEpoch.toString(),'status':'draft','idempotency_key':_uuid.v4(),'received_by':_db.auth.currentUser?.id});
      for(var i=0;i<lines.length;i++){
        final q=_num(quantities[i]);
        if(q>0)await _db.from('goods_receipt_items').insert({'organization_id':widget.organisationId,'goods_receipt_id':id,'purchase_order_item_id':lines[i]['id'],'product_id':lines[i]['product_id'],'quantity_received':q,'unit_cost':lines[i]['unit_cost']});
      }
    },'Goods receipt created. Review and post it to update stock.');
  }
  Future<void> _postReceipt(Map<String,dynamic> receipt) async {
    if(!_canProcure||!_canStock)return;
    await _run(() async { await _db.rpc('post_goods_receipt',params:{'p_organization_id':widget.organisationId,'p_goods_receipt_id':receipt['id']}); },'Goods receipt posted and stock updated.');
  }

  Future<void> _newAdjustment(_ProcurementData d) async {
    if(!_canStock)return;
    final stockProducts=d.products.where((p)=>p['track_stock']==true).toList();
    if(stockProducts.isEmpty||d.warehouses.isEmpty){_message('Add an active stock product and warehouse first.');return;}
    String productId=stockProducts.first['id'] as String, warehouseId=d.warehouses.first['id'] as String;
    final counted=TextEditingController(), reason=TextEditingController();
    final form=GlobalKey<FormState>();
    final result=await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(title:const Text('Physical stock count'),content:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(value:productId,isExpanded:true,decoration:const InputDecoration(labelText:'Product'),items:stockProducts.map((p)=>DropdownMenuItem(value:p['id'] as String,child:Text('${p['sku']} · ${p['name']}',overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>productId=v??productId),
      const SizedBox(height:10),
      DropdownButtonFormField<String>(value:warehouseId,isExpanded:true,decoration:const InputDecoration(labelText:'Warehouse'),items:d.warehouses.map((w)=>DropdownMenuItem(value:w['id'] as String,child:Text(w['name'] as String))).toList(),onChanged:(v)=>warehouseId=v??warehouseId),
      const SizedBox(height:10),
      TextFormField(controller:counted,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Counted quantity'),validator:(v)=>double.tryParse(v??'')!=null&&_num(v)>=0?null:'Enter a valid count'),
      const SizedBox(height:10),
      TextFormField(controller:reason,decoration:const InputDecoration(labelText:'Reason for adjustment'),validator:(v)=>(v??'').trim().isNotEmpty?null:'A reason is required'),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:(){if(form.currentState!.validate())Navigator.pop(c,[productId,warehouseId,counted.text,reason.text]);},child:const Text('Save count'))]));
    counted.dispose();reason.dispose();
    if(result==null||!mounted)return;
    await _run(() async {
      final rows=await _db.from('stock_balances').select('quantity_on_hand,average_cost').eq('organization_id',widget.organisationId).eq('warehouse_id',result[1]).eq('product_id',result[0]).limit(1);
      final current=rows.isEmpty?0.0:_num(rows.first['quantity_on_hand']), cost=rows.isEmpty?0.0:_num(rows.first['average_cost']);
      final id=_uuid.v4();
      await _db.from('stock_adjustments').insert({'id':id,'organization_id':widget.organisationId,'warehouse_id':result[1],'adjustment_number':'ADJ-${DateTime.now().millisecondsSinceEpoch}','status':'draft','reason':result[3].trim(),'requested_by':_db.auth.currentUser?.id,'idempotency_key':_uuid.v4()});
      await _db.from('stock_adjustment_items').insert({'organization_id':widget.organisationId,'adjustment_id':id,'product_id':result[0],'system_quantity':current,'counted_quantity':_num(result[2]),'unit_cost':cost,'reason':result[3].trim()});
      await _db.from('stock_adjustments').update({'status':'pending_approval'}).eq('id',id).eq('organization_id',widget.organisationId);
    },'Stock count submitted for approval.');
  }
  Future<void> _decideAdjustment(Map<String,dynamic> a,bool approve) async {
    if(!_canStock)return;
    await _run(() async { await _db.rpc('decide_stock_adjustment',params:{'p_organization_id':widget.organisationId,'p_adjustment_id':a['id'],'p_approve':approve,'p_reason':approve?'Approved':'Rejected'}); },approve?'Adjustment approved.':'Adjustment rejected.');
  }
  Future<void> _postAdjustment(Map<String,dynamic> a) async {
    if(!_canStock)return;
    await _run(() async { await _db.rpc('post_stock_adjustment',params:{'p_organization_id':widget.organisationId,'p_adjustment_id':a['id']}); },'Stock adjustment posted.');
  }

  Future<void> _newCustomerReturn(_ProcurementData d) async {
    if (!_canSales || !_canStock) return;
    if (d.invoices.isEmpty || d.warehouses.isEmpty) { _message('A posted invoice and active warehouse are required.'); return; }
    String invoiceId=d.invoices.first['id'] as String;
    String warehouseId=d.warehouses.first['id'] as String;
    final reason=TextEditingController();
    final chosen=await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(
      title:const Text('New customer return'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<String>(initialValue:invoiceId,isExpanded:true,decoration:const InputDecoration(labelText:'Original invoice'),items:d.invoices.map((i)=>DropdownMenuItem(value:i['id'] as String,child:Text(i['invoice_number'] as String))).toList(),onChanged:(v)=>invoiceId=v??invoiceId),
        const SizedBox(height:10),
        DropdownButtonFormField<String>(initialValue:warehouseId,isExpanded:true,decoration:const InputDecoration(labelText:'Restock warehouse'),items:d.warehouses.map((w)=>DropdownMenuItem(value:w['id'] as String,child:Text(w['name'] as String))).toList(),onChanged:(v)=>warehouseId=v??warehouseId),
        const SizedBox(height:10),TextField(controller:reason,decoration:const InputDecoration(labelText:'Reason for return')),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,[invoiceId,warehouseId,reason.text]),child:const Text('Continue'))]));
    reason.dispose();
    if(chosen==null)return;
    if(chosen[2].trim().length<3){_message('Enter a reason of at least 3 characters.');return;}
    await _run(() async {
      final lines=await _db.from('sales_invoice_items').select('id,product_id,quantity,unit_price,description').eq('organization_id',widget.organisationId).eq('invoice_id',chosen[0]);
      if((lines as List).isEmpty)throw Exception('The invoice has no returnable lines.');
      final line=lines.first;
      final qty=TextEditingController(text:'1');final form=GlobalKey<FormState>();
      final quantity=await showDialog<String>(context:context,builder:(c)=>AlertDialog(title:const Text('Return quantity'),content:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(line['description']?.toString()??'Invoice item'),
        TextFormField(controller:qty,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Quantity'),validator:(v)=>_num(v)>0&&_num(v)<=_num(line['quantity'])?null:'Quantity must be within the sold amount'),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>form.currentState!.validate()?Navigator.pop(c,qty.text):null,child:const Text('Add item'))]));
      qty.dispose();if(quantity==null)return;
      final id=_uuid.v4(),q=_num(quantity),unit=_num(line['unit_price']);
      await _db.from('sales_returns').insert({'id':id,'organization_id':widget.organisationId,'invoice_id':chosen[0],'warehouse_id':chosen[1],'return_number':'CR-'+DateTime.now().millisecondsSinceEpoch.toString(),'status':'draft','reason':chosen[2].trim(),'requested_by':_db.auth.currentUser?.id,'idempotency_key':_uuid.v4()});
      await _db.from('sales_return_items').insert({'organization_id':widget.organisationId,'return_id':id,'invoice_item_id':line['id'],'product_id':line['product_id'],'quantity':q,'unit_refund':unit,'line_total':q*unit});
      await _db.from('sales_returns').update({'status':'pending_approval'}).eq('id',id).eq('organization_id',widget.organisationId);
    },'Customer return submitted for approval.');
  }

  Future<void> _decideCustomerReturn(Map<String,dynamic> r,bool approve) async {
    if(!_canSales)return;
    await _run(() async {await _db.rpc('decide_sales_return',params:{'p_organization_id':widget.organisationId,'p_return_id':r['id'],'p_approve':approve,'p_reason':approve?'Approved':'Rejected'});},approve?'Customer return approved.':'Customer return rejected.');
  }
  Future<void> _postCustomerReturn(Map<String,dynamic> r) async {
    if(!_canSales||!_canStock)return;
    await _run(() async {await _db.rpc('post_sales_return',params:{'p_organization_id':widget.organisationId,'p_return_id':r['id']});},'Customer return posted. Credit journal created for accounting approval.');
  }

  Future<void> _newSupplierReturn(_ProcurementData d) async {
    if(!_canProcure||!_canStock)return;
    if(d.supplierBills.isEmpty||d.warehouses.isEmpty){_message('A posted supplier bill and active warehouse are required.');return;}
    String billId=d.supplierBills.first['id'] as String;
    String warehouseId=d.warehouses.first['id'] as String;
    final reason=TextEditingController();
    final chosen=await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(
      title:const Text('New supplier return'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<String>(initialValue:billId,isExpanded:true,decoration:const InputDecoration(labelText:'Original supplier bill'),items:d.supplierBills.map((b)=>DropdownMenuItem(value:b['id'] as String,child:Text(b['bill_number'] as String))).toList(),onChanged:(v)=>billId=v??billId),
        const SizedBox(height:10),
        DropdownButtonFormField<String>(initialValue:warehouseId,isExpanded:true,decoration:const InputDecoration(labelText:'Warehouse'),items:d.warehouses.map((w)=>DropdownMenuItem(value:w['id'] as String,child:Text(w['name'] as String))).toList(),onChanged:(v)=>warehouseId=v??warehouseId),
        const SizedBox(height:10),TextField(controller:reason,decoration:const InputDecoration(labelText:'Reason for return')),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(c,[billId,warehouseId,reason.text]),child:const Text('Continue'))]));
    reason.dispose();
    if(chosen==null)return;
    if(chosen[2].trim().length<3){_message('Enter a reason of at least 3 characters.');return;}
    await _run(() async {
      final lines=await _db.from('supplier_bill_items').select('id,product_id,quantity,unit_cost,description').eq('organization_id',widget.organisationId).eq('bill_id',chosen[0]).not('product_id','is',null);
      if((lines as List).isEmpty)throw Exception('The supplier bill has no stock product lines.');
      final line=lines.first;
      final qty=TextEditingController(text:'1');final form=GlobalKey<FormState>();
      final quantity=await showDialog<String>(context:context,builder:(c)=>AlertDialog(title:const Text('Return quantity'),content:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(line['description']?.toString()??'Supplier bill item'),
        TextFormField(controller:qty,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Quantity'),validator:(v)=>_num(v)>0&&_num(v)<=_num(line['quantity'])?null:'Quantity must be within the billed amount'),
      ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>form.currentState!.validate()?Navigator.pop(c,qty.text):null,child:const Text('Add item'))]));
      qty.dispose();if(quantity==null)return;
      final id=_uuid.v4(),q=_num(quantity),unit=_num(line['unit_cost']);
      await _db.from('supplier_returns').insert({'id':id,'organization_id':widget.organisationId,'supplier_bill_id':chosen[0],'warehouse_id':chosen[1],'return_number':'SR-'+DateTime.now().millisecondsSinceEpoch.toString(),'status':'draft','reason':chosen[2].trim(),'requested_by':_db.auth.currentUser?.id,'idempotency_key':_uuid.v4()});
      await _db.from('supplier_return_items').insert({'organization_id':widget.organisationId,'return_id':id,'supplier_bill_item_id':line['id'],'product_id':line['product_id'],'quantity':q,'unit_cost':unit,'line_total':q*unit});
      await _db.from('supplier_returns').update({'status':'pending_approval'}).eq('id',id).eq('organization_id',widget.organisationId);
    },'Supplier return submitted for approval.');
  }
  Future<void> _decideSupplierReturn(Map<String,dynamic> r,bool approve) async {
    if(!_canProcure)return;
    await _run(() async {await _db.rpc('decide_supplier_return',params:{'p_organization_id':widget.organisationId,'p_return_id':r['id'],'p_approve':approve});},approve?'Supplier return approved.':'Supplier return rejected.');
  }
  Future<void> _postSupplierReturn(Map<String,dynamic> r) async {
    if(!_canProcure||!_canStock)return;
    await _run(() async {await _db.rpc('post_supplier_return',params:{'p_organization_id':widget.organisationId,'p_return_id':r['id']});},'Supplier return posted. Debit journal created for accounting approval.');
  }

  @override Widget build(BuildContext context)=>FutureBuilder<_ProcurementData>(future:_data,builder:(context,s)=>Stack(children:[
    Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(20,24,20,10),child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_section,style:Theme.of(context).textTheme.headlineMedium),const SizedBox(height:4),const Text('Purchasing, receiving and controlled stock adjustments.') ])),if(s.hasData&&_section=='Purchase Orders'&&_canProcure)FilledButton.icon(onPressed:_busy?null:()=>_newOrder(s.data!),icon:const Icon(Icons.add),label:const Text('New order')),if(s.hasData&&_section=='Goods Receipts'&&_canProcure&&_canStock)FilledButton.icon(onPressed:_busy?null:()=>_newReceipt(s.data!),icon:const Icon(Icons.add),label:const Text('Receive order')),if(s.hasData&&_section=='Stock Adjustments'&&_canStock)FilledButton.icon(onPressed:_busy?null:()=>_newAdjustment(s.data!),icon:const Icon(Icons.add),label:const Text('New count')),if(s.hasData&&_section=='Customer Returns'&&_canSales&&_canStock)FilledButton.icon(onPressed:_busy?null:()=>_newCustomerReturn(s.data!),icon:const Icon(Icons.add),label:const Text('New return')),if(s.hasData&&_section=='Supplier Returns'&&_canProcure&&_canStock)FilledButton.icon(onPressed:_busy?null:()=>_newSupplierReturn(s.data!),icon:const Icon(Icons.add),label:const Text('New return'))])),
      SingleChildScrollView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[for(final section in _sections)Padding(padding:const EdgeInsets.only(right:8),child:ChoiceChip(label:Text(section),selected:_section==section,onSelected:(_)=>setState(()=>_section=section)))])),
      Expanded(child:s.connectionState!=ConnectionState.done?const Center(child:CircularProgressIndicator()):s.hasError?Center(child:Text('Could not load records: ${friendlyErrorMessage(s.error!)}')):_body(s.data!)),
    ]),
    if(_busy)const Positioned.fill(child:ColoredBox(color:Color(0x22000000),child:Center(child:CircularProgressIndicator()))),
  ]));
  Widget _body(_ProcurementData d) {
    final List<Map<String,dynamic>> rows=switch(_section){'Purchase Orders'=>d.orders,'Goods Receipts'=>d.receipts,'Stock Adjustments'=>d.adjustments,'Customer Returns'=>d.returns,_=>d.supplierReturns};
    if(rows.isEmpty)return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.inbox_outlined,size:44),const SizedBox(height:8),Text('No ${_section.toLowerCase()} yet'),const SizedBox(height:4),const Text('New records will appear here.')]));
    return RefreshIndicator(onRefresh:_refresh,child:ListView.builder(padding:const EdgeInsets.fromLTRB(16,8,16,28),itemCount:rows.length,itemBuilder:(c,i){
      final r=rows[i]; final status=r['status']?.toString()??'draft';
      String title,sub;
      if(_section=='Purchase Orders'){title=r['order_number']?.toString()??'Purchase order';sub='${_label(d.suppliers,r['supplier_id'] as String? ?? '', 'name')} · ${widget.currencyCode} ${_num(r['grand_total']).toStringAsFixed(2)}';}
      else if(_section=='Goods Receipts'){title=r['receipt_number']?.toString()??'Goods receipt';sub='Order: ${_label(d.orders,r['purchase_order_id'] as String? ?? '', 'order_number')}';}
      else if(_section=='Stock Adjustments'){title=r['adjustment_number']?.toString()??'Stock adjustment';sub=r['reason']?.toString()??'';}
      else if(_section=='Customer Returns'){title=r['return_number']?.toString()??'Customer return';sub=_label(d.invoices,r['invoice_id'] as String? ?? '', 'invoice_number')+' · '+widget.currencyCode+' '+_num(r['return_total']).toStringAsFixed(2)+' · '+(r['reason']?.toString()??'');}else{title=r['return_number']?.toString()??'Supplier return';sub=_label(d.supplierBills,r['supplier_bill_id'] as String? ?? '', 'bill_number')+' · '+widget.currencyCode+' '+_num(r['return_total']).toStringAsFixed(2)+' · '+(r['reason']?.toString()??'');}
      return Card(margin:const EdgeInsets.only(bottom:9),child:ListTile(leading:CircleAvatar(child:Icon(_section=='Purchase Orders'?Icons.shopping_cart_outlined:_section=='Goods Receipts'?Icons.move_to_inbox_outlined:_section=='Stock Adjustments'?Icons.fact_check_outlined:Icons.assignment_return_outlined)),title:Text(title,style:const TextStyle(fontWeight:FontWeight.w600)),subtitle:Text('$sub\nStatus: $status'),isThreeLine:true,trailing:PopupMenuButton<String>(onSelected:(v){
        if(_section=='Purchase Orders'){if(v=='submit')_submitOrder(r);if(v=='approve')_decideOrder(r,true);if(v=='reject')_decideOrder(r,false);}
        if(_section=='Goods Receipts'&&v=='post')_postReceipt(r);
        if(_section=='Stock Adjustments'){if(v=='approve')_decideAdjustment(r,true);if(v=='reject')_decideAdjustment(r,false);if(v=='post')_postAdjustment(r);}
        if(_section=='Customer Returns'){if(v=='approve')_decideCustomerReturn(r,true);if(v=='reject')_decideCustomerReturn(r,false);if(v=='post')_postCustomerReturn(r);}
        if(_section=='Supplier Returns'){if(v=='approve')_decideSupplierReturn(r,true);if(v=='reject')_decideSupplierReturn(r,false);if(v=='post')_postSupplierReturn(r);}
      },itemBuilder:(_)=>[
        if(_section=='Purchase Orders'&&status=='draft'&&_canProcure)const PopupMenuItem(value:'submit',child:Text('Submit for approval')),
        if(_section=='Purchase Orders'&&status=='pending_approval'&&_canProcure)...const [PopupMenuItem(value:'approve',child:Text('Approve')),PopupMenuItem(value:'reject',child:Text('Reject'))],
        if(_section=='Goods Receipts'&&status=='draft'&&_canProcure&&_canStock)const PopupMenuItem(value:'post',child:Text('Post receipt')),
        if(_section=='Stock Adjustments'&&status=='pending_approval'&&_canStock)...const [PopupMenuItem(value:'approve',child:Text('Approve')),PopupMenuItem(value:'reject',child:Text('Reject'))],
        if(_section=='Stock Adjustments'&&status=='approved'&&_canStock)const PopupMenuItem(value:'post',child:Text('Post adjustment')),
        if(_section=='Customer Returns'&&status=='pending_approval'&&_canSales)...const [PopupMenuItem(value:'approve',child:Text('Approve')),PopupMenuItem(value:'reject',child:Text('Reject'))],
        if(_section=='Customer Returns'&&status=='approved'&&_canSales&&_canStock)const PopupMenuItem(value:'post',child:Text('Post return')),
        if(_section=='Supplier Returns'&&status=='pending_approval'&&_canProcure)...const [PopupMenuItem(value:'approve',child:Text('Approve')),PopupMenuItem(value:'reject',child:Text('Reject'))],
        if(_section=='Supplier Returns'&&status=='approved'&&_canProcure&&_canStock)const PopupMenuItem(value:'post',child:Text('Post return')),
      ],),));
    }));
  }
}

class _ProcurementData {
  const _ProcurementData({required this.orders,required this.receipts,required this.adjustments,required this.returns,required this.supplierReturns,required this.invoices,required this.supplierBills,required this.suppliers,required this.products,required this.warehouses});
  final List<Map<String,dynamic>> orders,receipts,adjustments,returns,supplierReturns,invoices,supplierBills,suppliers,products,warehouses;
}
