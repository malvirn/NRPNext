import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/friendly_error.dart';
import 'quick_add.dart';

class SalesOperationsPage extends StatefulWidget {
  const SalesOperationsPage({super.key,required this.organisationId,required this.currencyCode,required this.permissions,required this.onOpenInvoices,this.initialTab=0});
  final String organisationId,currencyCode;
  final Set<String> permissions;
  final VoidCallback onOpenInvoices;
  final int initialTab;
  @override State<SalesOperationsPage> createState()=>_SalesOperationsPageState();
}

class _SalesOperationsPageState extends State<SalesOperationsPage> with SingleTickerProviderStateMixin {
  static const _uuid=Uuid();
  late final TabController _tabs;
  late Future<_SalesData> _data;
  final _search=TextEditingController(),_payment=TextEditingController(text:'0');
  final Map<String,int> _cart={};
  String _query='',_method='cash';
  String? _warehouseId,_customerId,_salesAccountId,_receivableAccountId,_paymentAccountId;
  bool _busy=false;
  String? _quoteDraftKey,_posRequestKey;
  bool get _canQuote=>widget.permissions.contains('sales.write');
  bool get _canPos=>widget.permissions.contains('sales.pos');

  @override void initState(){super.initState();_tabs=TabController(length:3,vsync:this,initialIndex:widget.initialTab);_data=_load();}
  @override void dispose(){_tabs.dispose();_search.dispose();_payment.dispose();super.dispose();}

  Future<_SalesData> _load() async {
    final db=Supabase.instance.client;
    final r=await Future.wait<dynamic>([
      db.from('products').select('id,sku,barcode,name,description,selling_price,track_stock,is_active').eq('organization_id',widget.organisationId).eq('is_active',true).order('name'),
      db.from('warehouses').select('id,code,name,branch_id,is_default,is_active').eq('organization_id',widget.organisationId).eq('is_active',true).order('name'),
      db.from('stock_balances').select('product_id,warehouse_id,quantity_on_hand,quantity_reserved').eq('organization_id',widget.organisationId),
      db.from('accounts').select('id,code,name,account_type,is_control_account,is_active').eq('organization_id',widget.organisationId).eq('is_active',true).order('code'),
      db.from('customers').select('id,name,customer_code,is_active').eq('organization_id',widget.organisationId).eq('is_active',true).order('name'),
      db.from('sales_invoices').select('id,invoice_number,customer_id,status,grand_total,amount_paid,currency_code').eq('organization_id',widget.organisationId).order('created_at',ascending:false).limit(150),
      db.from('customer_payments').select('id,payment_number,invoice_id,amount,currency_code,payment_method,reference_number,status,paid_at').eq('organization_id',widget.organisationId).order('paid_at',ascending:false).limit(150),
    ]);
    var ready=true;
    List<Map<String,dynamic>> quotes=[],jobs=[];
    try{
      final q=await db.from('quotations').select('id,quotation_number,customer_id,job_card_id,status,issue_date,valid_until,currency_code,subtotal,discount_total,tax_total,grand_total,notes,tax_account_id').eq('organization_id',widget.organisationId).order('created_at',ascending:false).limit(150);
      quotes=List<Map<String,dynamic>>.from(q);
      final j=await db.from('workshop_job_cards').select('id,job_number,customer_id,status').eq('organization_id',widget.organisationId).order('created_at',ascending:false).limit(200);
      jobs=List<Map<String,dynamic>>.from(j);
      await db.from('sales_invoices').select('id,is_pos_sale').limit(1);
    }catch(_){ready=false;}
    return _SalesData(products:List<Map<String,dynamic>>.from(r[0]),warehouses:List<Map<String,dynamic>>.from(r[1]),balances:List<Map<String,dynamic>>.from(r[2]),accounts:List<Map<String,dynamic>>.from(r[3]),customers:List<Map<String,dynamic>>.from(r[4]),invoices:List<Map<String,dynamic>>.from(r[5]),receipts:List<Map<String,dynamic>>.from(r[6]),quotes:quotes,jobs:jobs,ready:ready);
  }

  Future<void> _refresh()async{setState(()=>_data=_load());await _data;}
  void _message(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  List<Map<String,dynamic>> _accounts(_SalesData d,String type,bool control)=>d.accounts.where((a)=>a['account_type']==type&&a['is_control_account']==control).toList();
  String _accountName(Map<String,dynamic> a)=>a['code'].toString()+' · '+a['name'].toString();
  double _available(_SalesData d,String p,String w){
    final b=d.balances.where((x)=>x['product_id']==p&&x['warehouse_id']==w).firstOrNull;
    return b==null?0:_n(b['quantity_on_hand'])-_n(b['quantity_reserved']);
  }

  Future<void> _editQuote(_SalesData d,{Map<String,dynamic>? quote})async{
    if(!_canQuote||!d.ready||_busy)return;
    List<Map<String,dynamic>> lines=[];
    if(quote!=null){
      try{
        final rows=await Supabase.instance.client.from('quotation_items').select('product_id,account_id,description,quantity,unit_price,discount_amount,tax_rate').eq('organization_id',widget.organisationId).eq('quotation_id',quote['id']).order('line_number');
        lines=List<Map<String,dynamic>>.from(rows);
      }catch(e){_message(friendlyErrorMessage(e));return;}
    }
    if(!mounted)return;
    final result=await showDialog<_QuoteResult>(context:context,barrierDismissible:false,builder:(_)=>_QuoteEditor(
      organisationId:widget.organisationId,
      currency:widget.currencyCode,customers:d.customers,jobs:d.jobs.where((j)=>!['cancelled','collected'].contains(j['status'])).toList(),
      products:d.products,income:_accounts(d,'income',false),tax:_accounts(d,'liability',false),quote:quote,lines:lines,
    ));
    if(result==null)return;
    setState(()=>_busy=true);
    try{
      await Supabase.instance.client.rpc('save_quotation_draft',params:{
        'p_organization_id':widget.organisationId,'p_quotation_id':quote==null?null:quote['id'],
        'p_customer_id':result.customer,'p_job_card_id':result.job,
        'p_issue_date':_date(result.issue),'p_valid_until':result.valid==null?null:_date(result.valid!),
        'p_currency_code':widget.currencyCode,'p_notes':result.notes,
        'p_sales_account_id':result.salesAccount,'p_tax_account_id':result.taxAccount,
        'p_lines':result.lines,'p_idempotency_key':quote==null?(_quoteDraftKey??=_uuid.v4()):null,
      });
      await _refresh();
      _quoteDraftKey=null;
      _message('Quotation draft saved.');
    }catch(e){_message('Could not save quotation: '+friendlyErrorMessage(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  Future<void> _quoteStatus(Map<String,dynamic> q,String status)async{
    if(!_canQuote||_busy)return;
    setState(()=>_busy=true);
    try{
      await Supabase.instance.client.rpc('set_quotation_status',params:{'p_organization_id':widget.organisationId,'p_quotation_id':q['id'],'p_status':status});
      await _refresh();_message('Quotation '+status.replaceAll('_',' ')+'.');
    }catch(e){_message('Could not update quotation: '+friendlyErrorMessage(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  Future<void> _convertQuote(_SalesData d,Map<String,dynamic> q)async{
    final accounts=_accounts(d,'asset',true);
    if(accounts.isEmpty){_message('Add an active receivable control account first.');return;}
    String chosen=accounts.first['id'] as String;
    final selected=await showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      title:const Text('Create invoice from quotation'),
      content:DropdownButtonFormField<String>(value:chosen,isExpanded:true,decoration:const InputDecoration(labelText:'Receivable account'),
        items:accounts.map((a)=>DropdownMenuItem(value:a['id'] as String,child:Text(_accountName(a)))).toList(),onChanged:(v)=>refresh(()=>chosen=v??chosen)),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,chosen),child:const Text('Create draft invoice'))],
    )));
    if(selected==null)return;
    setState(()=>_busy=true);
    try{
      final result=await Supabase.instance.client.rpc('convert_quotation_to_invoice',params:{
        'p_organization_id':widget.organisationId,'p_quotation_id':q['id'],'p_receivable_account_id':selected,
        'p_issue_date':_date(DateTime.now()),'p_due_date':null,
      });
      await _refresh();_message('Draft invoice created.');
      if(mounted){
        final open=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
          title:const Text('Invoice draft created'),content:Text('Invoice ID: '+(result as Map)['invoice_id'].toString()),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Stay here')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Open invoices'))],
        ));
        if(open==true)widget.onOpenInvoices();
      }
    }catch(e){_message('Could not convert quotation: '+friendlyErrorMessage(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  bool _quoteExpired(Object? value){
    final date=DateTime.tryParse(value?.toString()??'');
    if(date==null)return false;
    final today=DateTime.now();
    return DateTime(date.year,date.month,date.day).isBefore(DateTime(today.year,today.month,today.day));
  }

  Future<void> _showQuote(_SalesData d,Map<String,dynamic> q)async{
    List<Map<String,dynamic>> lines=[];
    try{
      final rows=await Supabase.instance.client.from('quotation_items').select('description,quantity,line_total').eq('organization_id',widget.organisationId).eq('quotation_id',q['id']).order('line_number');
      lines=List<Map<String,dynamic>>.from(rows);
    }catch(e){_message(friendlyErrorMessage(e));return;}
    if(!mounted)return;
    final customer=d.customers.where((c)=>c['id']==q['customer_id']).firstOrNull;
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(q['quotation_number'] as String? ??'Quotation'),
      content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(customer?['name'] as String? ?? 'Walk-in customer'),
        Text('Issued '+q['issue_date'].toString()+' · Valid until '+(q['valid_until']?.toString()??'No expiry')),
        const Divider(),
        ...lines.map((l)=>Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Row(children:[
          Expanded(child:Text(l['description'].toString()+' × '+l['quantity'].toString())),
          Text(widget.currencyCode+' '+_money(l['line_total'])),
        ]))),
        const Divider(),_row('Total',widget.currencyCode+' '+_money(q['grand_total']),strong:true),
      ]))),
      actions:[
        if(_canQuote&&q['status']=='draft')TextButton(onPressed:(){Navigator.pop(ctx);_editQuote(d,quote:q);},child:const Text('Edit')),
        if(_canQuote&&q['status']=='draft')TextButton(onPressed:(){Navigator.pop(ctx);_quoteStatus(q,'sent');},child:const Text('Mark sent')),
        if(_canQuote&&q['status']=='sent')TextButton(onPressed:(){Navigator.pop(ctx);_quoteStatus(q,'rejected');},child:const Text('Reject')),
        if(_canQuote&&q['status']=='sent'&&_quoteExpired(q['valid_until']))TextButton(onPressed:(){Navigator.pop(ctx);_quoteStatus(q,'expired');},child:const Text('Mark expired')),
        if(_canQuote&&q['status']=='sent')FilledButton(onPressed:(){Navigator.pop(ctx);_quoteStatus(q,'accepted');},child:const Text('Accept')),
        if(_canQuote&&q['status']=='accepted')FilledButton(onPressed:(){Navigator.pop(ctx);_convertQuote(d,q);},child:const Text('Convert to invoice')),
        if(_canQuote&&['draft','sent','accepted'].contains(q['status']))TextButton(onPressed:(){Navigator.pop(ctx);_quoteStatus(q,'cancelled');},child:const Text('Cancel quote')),
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close')),
      ],
    ));
  }

  Widget _quotes(_SalesData d){
    if(!d.ready)return const _SetupNotice();
    if(!_canQuote)return const _PermissionNotice('Sales Write permission is required to manage quotations.');
    final customers={for(final c in d.customers)c['id']:c};
    return RefreshIndicator(onRefresh:_refresh,child:ListView(padding:const EdgeInsets.fromLTRB(16,12,16,100),children:[
      Row(children:[const Expanded(child:Text('Parts, labour and workshop estimates')),FilledButton.icon(onPressed:_busy?null:()=>_editQuote(d),icon:const Icon(Icons.add),label:const Text('New quote'))]),
      const SizedBox(height:12),
      if(d.quotes.isEmpty)const _Empty(title:'No quotations yet',message:'Create a quotation for a customer or workshop job card.')
      else ...d.quotes.map((q)=>Card(child:ListTile(
        leading:const CircleAvatar(child:Icon(Icons.request_quote_outlined)),
        title:Text(q['quotation_number'] as String? ??'Quotation'),
        subtitle:Text((customers[q['customer_id']]?['name']??'Walk-in customer').toString()+' · '+q['issue_date'].toString()+'\n'+widget.currencyCode+' '+_money(q['grand_total'])),
        isThreeLine:true,trailing:_Status(q['status'] as String? ??'draft'),onTap:()=>_showQuote(d,q),
      ))),
    ]));
  }

  double get _cartTotal=>_cart.entries.fold(0.0,(s,e){
    final p=_productCache[e.key];return s+(p==null?0:_n(p['selling_price'])*e.value);
  });
  Map<String,Map<String,dynamic>> _productCache={};
  void _changeCart(_SalesData d,Map<String,dynamic> p,int delta,String warehouse){
    if(_posRequestKey!=null){_message('A checkout retry is pending. Retry the same cart before changing it.');return;}
    final id=p['id'] as String,old=_cartTotal,next=(_cart[id]??0)+delta;
    if(next<0)return;
    if(p['track_stock']==true&&next>_available(d,id,warehouse)){_message('Insufficient stock for '+p['name'].toString()+'.');return;}
    setState((){
      if(next==0){_cart.remove(id);}else{_cart[id]=next;}
      final paid=double.tryParse(_payment.text.trim());
      if(_payment.text.trim().isEmpty||paid==null||paid==old)_payment.text=_cartTotal.toStringAsFixed(2);
    });
  }

  Future<void> _checkout(_SalesData d,String warehouse,String sales,String receivable,String paymentAccount)async{
    if(!_canPos||!d.ready||_busy)return;
    if(_cart.isEmpty){_message('Add at least one product.');return;}
    final paid=double.tryParse(_payment.text.trim());
    if(paid==null||paid<0||paid>_cartTotal){_message('Enter a valid payment amount.');return;}
    if(paid<_cartTotal&&_customerId==null){_message('Select a customer for an unpaid or partially paid sale.');return;}
    setState(()=>_busy=true);
    try{
      final lines=_cart.entries.map((e){
        final p=_productCache[e.key]!;
        return {'product_id':e.key,'description':p['name'],'quantity':e.value,'unit_price':_n(p['selling_price']),'discount_amount':0,'tax_rate':0};
      }).toList();
      final result=await Supabase.instance.client.rpc('process_pos_sale',params:{
        'p_organization_id':widget.organisationId,'p_warehouse_id':warehouse,'p_customer_id':_customerId,
        'p_sales_account_id':sales,'p_receivable_account_id':receivable,'p_tax_account_id':null,
        'p_lines':lines,'p_idempotency_key':(_posRequestKey??=_uuid.v4()),'p_payment_amount':paid,
        'p_payment_method':paid>0?_method:null,'p_payment_account_id':paid>0?paymentAccount:null,
        'p_reference_number':null,'p_notes':null,
      });
      final r=Map<String,dynamic>.from(result as Map);
      final total=_n(r['grand_total']),amount=_n(r['amount_paid']);
      final invoice=r['invoice_number'].toString(),receipt=r['receipt_number']?.toString();
      await _refresh();
      _posRequestKey=null;
      _cart.clear();_payment.text='0';
      if(!mounted)return;
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Sale completed'),
        content:SizedBox(width:400,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(invoice,style:Theme.of(ctx).textTheme.titleLarge),if(receipt!=null)Text('Receipt '+receipt),const Divider(),
          _row('Total',widget.currencyCode+' '+total.toStringAsFixed(2),strong:true),
          _row('Received',widget.currencyCode+' '+amount.toStringAsFixed(2)),
          _row('Balance',widget.currencyCode+' '+(total-amount).toStringAsFixed(2)),
          const SizedBox(height:8),const Text('Invoice posting, stock deduction and receipt recording completed together.'),
        ])),
        actions:[
          TextButton(onPressed:(){
            Clipboard.setData(ClipboardData(text:['BIZFLO RECEIPT',invoice,if(receipt!=null)'Receipt: '+receipt,
              'Total: '+widget.currencyCode+' '+total.toStringAsFixed(2),
              'Paid: '+widget.currencyCode+' '+amount.toStringAsFixed(2),
              'Balance: '+widget.currencyCode+' '+(total-amount).toStringAsFixed(2)].join('\n')));
            Navigator.pop(ctx);_message('Receipt copied.');
          },child:const Text('Copy receipt')),
          FilledButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Done')),
        ],
      ));
    }catch(e){_message('POS checkout failed: '+friendlyErrorMessage(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  Widget _pos(_SalesData d){
    if(!d.ready)return const _SetupNotice();
    if(!_canPos)return const _PermissionNotice('Point of Sale permission is required to process sales.');
    if(d.warehouses.isEmpty)return const _Empty(title:'No active warehouse',message:'Create an active warehouse before using POS.');
    final income=_accounts(d,'income',false),receivable=_accounts(d,'asset',true),payAccounts=_accounts(d,'asset',false);
    if(income.isEmpty||receivable.isEmpty)return const _Empty(title:'Sales accounts required',message:'Set up an active income account and receivable control account.');
    final warehouse=_warehouseId??(d.warehouses.firstWhere((w)=>w['is_default']==true,orElse:()=>d.warehouses.first)['id'] as String);
    final sales=_salesAccountId??income.first['id'] as String;
    final recv=_receivableAccountId??receivable.first['id'] as String;
    final paymentAccount=_paymentAccountId??(payAccounts.isEmpty?'':payAccounts.first['id'] as String);
    _productCache={for(final p in d.products)p['id'] as String:p};
    final products=d.products.where((p){
      final s=[p['name'],p['sku'],p['barcode'],p['description']].where((x)=>x!=null).join(' ').toLowerCase();
      return _query.isEmpty||s.contains(_query);
    }).take(35).toList();
    return RefreshIndicator(onRefresh:_refresh,child:ListView(padding:const EdgeInsets.fromLTRB(16,12,16,110),children:[
      const Text('Search parts or scan a barcode. Checkout posts the invoice and deducts stock atomically.'),
      const SizedBox(height:10),
      DropdownButtonFormField<String>(value:warehouse,isExpanded:true,decoration:const InputDecoration(labelText:'Warehouse'),
        items:d.warehouses.map((w)=>DropdownMenuItem(value:w['id'] as String,child:Text(w['code'].toString()+' · '+w['name'].toString()))).toList(),
        onChanged:_busy||_posRequestKey!=null?null:(v)=>setState(()=>_warehouseId=v)),
      const SizedBox(height:8),
      DropdownButtonFormField<String?>(value:_customerId,isExpanded:true,decoration:const InputDecoration(labelText:'Customer'),
        items:[const DropdownMenuItem<String?>(value:null,child:Text('Walk-in customer')),
          ...d.customers.map((c)=>DropdownMenuItem<String?>(value:c['id'] as String,child:Text(c['name'] as String)))],
        onChanged:_busy||_posRequestKey!=null?null:(v)=>setState(()=>_customerId=v)),
      const SizedBox(height:10),
      TextField(controller:_search,onChanged:(v)=>setState(()=>_query=v.trim().toLowerCase()),onSubmitted:(value){final code=value.trim().toLowerCase();final match=d.products.where((p)=>(p['barcode']?.toString().toLowerCase()==code)||(p['sku']?.toString().toLowerCase()==code)).firstOrNull;if(match!=null){_changeCart(d,match,1,warehouse);_search.clear();setState(()=>_query='');}},decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Search or scan barcode / SKU and press Enter')),
      const SizedBox(height:8),
      if(products.isEmpty)const _Empty(title:'No matching products',message:'Try a product name, SKU or barcode.')
      else ...products.map((p){
        final tracked=p['track_stock']==true,available=_available(d,p['id'] as String,warehouse),qty=_cart[p['id']]??0;
        return Card(child:ListTile(
          dense:true,title:Text(p['name'] as String),
          subtitle:Text(p['sku'].toString()+' · '+widget.currencyCode+' '+_money(p['selling_price'])+(tracked?' · Available '+available.toStringAsFixed(2):' · Service')),
          trailing:IconButton(icon:const Icon(Icons.add_circle_outline),tooltip:'Add to cart',onPressed:_busy||(tracked&&available<=qty)?null:()=>_changeCart(d,p,1,warehouse)),
        ));
      }),
      const Divider(height:26),
      Row(children:[Expanded(child:Text('Cart ('+_cart.values.fold<int>(0,(a,b)=>a+b).toString()+')',style:Theme.of(context).textTheme.titleLarge)),Text(widget.currencyCode+' '+_cartTotal.toStringAsFixed(2),style:Theme.of(context).textTheme.titleLarge)]),
      if(_cart.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('Cart is empty.'))
      else ..._cart.entries.map((e){
        final p=_productCache[e.key]!;
        return Card(child:ListTile(
          title:Text(p['name'] as String),subtitle:Text(widget.currencyCode+' '+_money(p['selling_price'])+' each'),
          leading:IconButton(icon:const Icon(Icons.remove_circle_outline),onPressed:_busy?null:()=>_changeCart(d,p,-1,warehouse)),
          trailing:Row(mainAxisSize:MainAxisSize.min,children:[
            Text(e.value.toString()),
            IconButton(icon:const Icon(Icons.add_circle_outline),onPressed:_busy?null:()=>_changeCart(d,p,1,warehouse)),
            IconButton(icon:const Icon(Icons.delete_outline),onPressed:_busy?null:()=>_changeCart(d,p,-e.value,warehouse)),
          ]),
        ));
      }),
      const Divider(height:26),
      DropdownButtonFormField<String>(value:sales,isExpanded:true,decoration:const InputDecoration(labelText:'Sales income account'),
        items:income.map((a)=>DropdownMenuItem(value:a['id'] as String,child:Text(_accountName(a)))).toList(),onChanged:_busy||_posRequestKey!=null?null:(v)=>setState(()=>_salesAccountId=v)),
      const SizedBox(height:8),
      DropdownButtonFormField<String>(value:recv,isExpanded:true,decoration:const InputDecoration(labelText:'Receivable account'),
        items:receivable.map((a)=>DropdownMenuItem(value:a['id'] as String,child:Text(_accountName(a)))).toList(),onChanged:_busy||_posRequestKey!=null?null:(v)=>setState(()=>_receivableAccountId=v)),
      const SizedBox(height:8),
      TextField(controller:_payment,enabled:_posRequestKey==null,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Amount received')),
      const SizedBox(height:8),
      DropdownButtonFormField<String>(value:_method,decoration:const InputDecoration(labelText:'Payment method'),
        items:const [DropdownMenuItem(value:'cash',child:Text('Cash')),DropdownMenuItem(value:'card',child:Text('Card')),
          DropdownMenuItem(value:'mobile_money',child:Text('EcoCash / OneMoney')),DropdownMenuItem(value:'bank_transfer',child:Text('Bank transfer')),
          DropdownMenuItem(value:'wallet',child:Text('Wallet')),DropdownMenuItem(value:'other',child:Text('Other'))],
        onChanged:_busy||_posRequestKey!=null?null:(v)=>setState(()=>_method=v??'cash')),
      if(payAccounts.isNotEmpty)...[
        const SizedBox(height:8),
        DropdownButtonFormField<String>(value:paymentAccount.isEmpty?null:paymentAccount,isExpanded:true,decoration:const InputDecoration(labelText:'Receive into account'),
          items:payAccounts.map((a)=>DropdownMenuItem(value:a['id'] as String,child:Text(_accountName(a)))).toList(),
          onChanged:_busy||_posRequestKey!=null?null:(v)=>setState(()=>_paymentAccountId=v)),
      ],
      const SizedBox(height:14),
      FilledButton.icon(onPressed:_busy||_cart.isEmpty||(_n(_payment.text)>0&&paymentAccount.isEmpty)?null:()=>_checkout(d,warehouse,sales,recv,paymentAccount),
        icon:const Icon(Icons.point_of_sale),label:Text('Complete sale · '+widget.currencyCode+' '+_cartTotal.toStringAsFixed(2))),
      if(_posRequestKey!=null)
        TextButton(onPressed:_busy?null:()async{
          final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
            title:const Text('Discard pending checkout retry?'),
            content:const Text('If the previous checkout succeeded but its response was lost, the sale may already exist. Check Receipts before discarding this retry and starting another sale.'),
            actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Keep retry')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Discard retry and clear cart'))],
          ));
          if(confirmed==true&&mounted){setState((){_posRequestKey=null;_cart.clear();_payment.text='0';});}
        },child:const Text('Discard pending retry and clear cart')),
    ]));
  }

  Widget _receipts(_SalesData d){
    final invoices={for(final i in d.invoices)i['id']:i};
    if(d.receipts.isEmpty)return const _Empty(title:'No customer receipts',message:'Recorded customer payments appear here.');
    return RefreshIndicator(onRefresh:_refresh,child:ListView.separated(padding:const EdgeInsets.fromLTRB(16,12,16,110),
      itemCount:d.receipts.length,separatorBuilder:(_,__)=>const SizedBox(height:8),itemBuilder:(ctx,i){
        final r=d.receipts[i],invoice=invoices[d.receipts[i]['invoice_id']];
        return Card(child:ListTile(leading:const CircleAvatar(child:Icon(Icons.receipt_long_outlined)),
          title:Text(r['payment_number'] as String? ??'Receipt'),
          subtitle:Text((invoice?['invoice_number']??'Invoice').toString()+' · '+r['paid_at'].toString()+'\n'+r['payment_method'].toString()+' · '+(r['reference_number']??'No reference').toString()),
          isThreeLine:true,trailing:Text(r['currency_code'].toString()+' '+_money(r['amount'])),onTap:()=>_showReceipt(r,invoice),
        ));
      }));
  }

  Future<void> _showReceipt(Map<String,dynamic> r,Map<String,dynamic>? invoice)async{
    final no=r['payment_number'].toString(),inv=(invoice?['invoice_number']??'Invoice').toString();
    final amount=_n(r['amount']),currency=(r['currency_code']??widget.currencyCode).toString();
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Payment receipt'),
      content:SizedBox(width:400,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(no,style:Theme.of(ctx).textTheme.titleLarge),const Divider(),
        _row('Invoice',inv),_row('Date',r['paid_at']),_row('Method',r['payment_method']),
        _row('Reference',r['reference_number']??'Not supplied'),
        _row('Amount received',currency+' '+amount.toStringAsFixed(2),strong:true),_row('Status',r['status']),
      ])),
      actions:[
        TextButton(onPressed:(){
          Clipboard.setData(ClipboardData(text:['BIZFLO PAYMENT RECEIPT',no,'Invoice: '+inv,'Date: '+r['paid_at'].toString(),
            'Method: '+r['payment_method'].toString(),'Reference: '+(r['reference_number']??'Not supplied').toString(),
            'Amount: '+currency+' '+amount.toStringAsFixed(2)].join('\n')));
          Navigator.pop(ctx);_message('Receipt copied.');
        },child:const Text('Copy receipt')),
        FilledButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close')),
      ],
    ));
  }

  @override Widget build(BuildContext context)=>Stack(children:[
    Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(20,24,20,12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Sales',style:Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height:4),const Text('Quotations, point of sale and customer receipts.'),
      ])),
      TabBar(controller:_tabs,tabs:const[Tab(text:'Quotations'),Tab(text:'Point of Sale'),Tab(text:'Receipts')]),
      Expanded(child:FutureBuilder<_SalesData>(future:_data,builder:(ctx,s){
        if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
        if(s.hasError)return _Empty(title:'Sales workspace unavailable',message:friendlyErrorMessage(s.error!));
        final d=s.data!;
        return TabBarView(controller:_tabs,children:[_quotes(d),_pos(d),_receipts(d)]);
      })),
    ]),
    if(_busy)const Positioned.fill(child:ColoredBox(color:Color(0x22000000),child:Center(child:CircularProgressIndicator()))),
  ]);
}

class _QuoteEditor extends StatefulWidget {
  const _QuoteEditor({required this.organisationId,required this.currency,required this.customers,required this.jobs,required this.products,required this.income,required this.tax,required this.lines,this.quote});
  final String currency;
  final List<Map<String,dynamic>> customers,jobs,products,income,tax,lines;
  final Map<String,dynamic>? quote;
  final String organisationId;
  @override State<_QuoteEditor> createState()=>_QuoteEditorState();
}
class _QuoteEditorState extends State<_QuoteEditor>{
  final _form=GlobalKey<FormState>();
  late final TextEditingController _notes;
  late final List<_QuoteLine> _lines;
  late DateTime _issue;
  DateTime? _valid;
  String? _customer,_job,_sales,_tax;
  @override void initState(){
    super.initState();
    _notes=TextEditingController(text:widget.quote?['notes'] as String? ??'');
    _issue=DateTime.tryParse(widget.quote?['issue_date'] as String? ?? '')??DateTime.now();
    _valid=DateTime.tryParse(widget.quote?['valid_until'] as String? ?? '')??DateTime.now().add(const Duration(days:7));
    _customer=widget.quote?['customer_id'] as String?;
    _job=widget.quote?['job_card_id'] as String?;
    _sales=widget.lines.isNotEmpty ? widget.lines.first['account_id'] as String? : widget.income.firstOrNull?['id'] as String?;
    _tax=widget.quote?['tax_account_id'] as String?;
    _lines=widget.lines.isEmpty?[_QuoteLine()]:widget.lines.map((x)=>_QuoteLine(
      product:x['product_id'] as String?,description:x['description'] as String? ??'',
      quantity:x['quantity'].toString(),price:x['unit_price'].toString(),
      discount:x['discount_amount'].toString(),rate:x['tax_rate'].toString(),
    )).toList();
  }
  @override void dispose(){_notes.dispose();for(final x in _lines){x.dispose();}super.dispose();}
  double _v(TextEditingController c)=>double.tryParse(c.text.trim())??0;
  double get _total=>_lines.fold(0.0,(s,l){final net=(_v(l.quantity)*_v(l.price)-_v(l.discount)).clamp(0,double.infinity);return s+net+net*_v(l.rate)/100;});
  Future<void> _pick(bool validity)async{
    final d=await showDatePicker(context:context,initialDate:validity?(_valid??_issue):_issue,firstDate:DateTime(2000),lastDate:DateTime(2200));
    if(d!=null)setState(()=>validity?_valid=d:_issue=d);
  }
  void _finish(){
    if(!_form.currentState!.validate())return;
    if(_sales==null){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Select a sales income account.')));return;}
    if(_valid!=null&&_valid!.isBefore(DateTime(_issue.year,_issue.month,_issue.day))){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Validity date cannot be before issue date.')));return;}
    for(final l in _lines){if(_v(l.quantity)<=0||_v(l.price)<0||_v(l.discount)<0||_v(l.discount)>_v(l.quantity)*_v(l.price)||_v(l.rate)<0||_v(l.rate)>100){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Check line quantity, price, discount and tax.')));return;}}
    Navigator.pop(context,_QuoteResult(customer:_customer,job:_job,issue:_issue,valid:_valid,notes:_notes.text.trim().isEmpty?null:_notes.text.trim(),salesAccount:_sales!,taxAccount:_tax,
      lines:_lines.map((l)=>{'product_id':l.product,'description':l.description.text.trim(),'quantity':_v(l.quantity),'unit_price':_v(l.price),'discount_amount':_v(l.discount),'tax_rate':_v(l.rate)}).toList()));
  }
  @override Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.quote==null?'New quotation':'Edit quotation draft'),
    content:SizedBox(width:560,child:Form(key:_form,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(value:_customer,isExpanded:true,decoration:const InputDecoration(labelText:'Customer'),
        items:widget.customers.map((c)=>DropdownMenuItem(value:c['id'] as String,child:Text(c['name'] as String))).toList(),onChanged:(v)=>setState((){_customer=v;if(_job!=null&&!widget.jobs.any((j)=>j['id']==_job&&j['customer_id']==v)){_job=null;}})),
      Align(alignment:Alignment.centerLeft,child:TextButton.icon(icon:const Icon(Icons.person_add_alt),label:const Text('New customer'),onPressed:()async{
        final added=await showQuickAdd(context,organisationId:widget.organisationId);
        final customer=added?.customer;
        if(customer==null||!mounted)return;
        setState((){widget.customers.add(customer);_customer=customer['id'] as String;_job=null;});
      })),
      const SizedBox(height:8),
      DropdownButtonFormField<String?>(value:_job,isExpanded:true,decoration:const InputDecoration(labelText:'Workshop job card (optional)'),
        items:[const DropdownMenuItem<String?>(value:null,child:Text('No linked job card')),
          ...widget.jobs.where((j)=>_customer==null||j['customer_id']==_customer).map((j)=>DropdownMenuItem<String?>(value:j['id'] as String,child:Text(j['job_number'].toString()+' · '+j['status'].toString())))],
        onChanged:(v)=>setState((){_job=v;if(v!=null){_customer=widget.jobs.firstWhere((j)=>j['id']==v)['customer_id'] as String?;}})),
      const SizedBox(height:8),
      Row(children:[Expanded(child:OutlinedButton(onPressed:()=>_pick(false),child:Text('Issue '+_date(_issue)))),const SizedBox(width:8),Expanded(child:OutlinedButton(onPressed:()=>_pick(true),child:Text('Valid '+(_valid==null?'No expiry':_date(_valid!)))))]),
      const SizedBox(height:8),
      DropdownButtonFormField<String>(value:_sales,isExpanded:true,decoration:const InputDecoration(labelText:'Sales income account'),
        items:widget.income.map((a)=>DropdownMenuItem(value:a['id'] as String,child:Text(a['code'].toString()+' · '+a['name'].toString()))).toList(),onChanged:(v)=>setState(()=>_sales=v)),
      const SizedBox(height:8),
      DropdownButtonFormField<String?>(value:_tax,isExpanded:true,decoration:const InputDecoration(labelText:'Tax liability account (if needed)'),
        items:[const DropdownMenuItem<String?>(value:null,child:Text('No tax account')),...widget.tax.map((a)=>DropdownMenuItem<String?>(value:a['id'] as String,child:Text(a['code'].toString()+' · '+a['name'].toString())))],
        onChanged:(v)=>setState(()=>_tax=v)),
      const SizedBox(height:12),
      Row(children:[const Expanded(child:Text('Quotation lines',style:TextStyle(fontWeight:FontWeight.w600))),TextButton.icon(onPressed:()=>setState(()=>_lines.add(_QuoteLine())),icon:const Icon(Icons.add),label:const Text('Add line'))]),
      ..._lines.asMap().entries.map((e){
        final i=e.key,l=e.value;
        return Card(margin:const EdgeInsets.only(bottom:8),child:Padding(padding:const EdgeInsets.all(10),child:Column(children:[
          Row(children:[Expanded(child:Text('Line '+(i+1).toString())),if(_lines.length>1)IconButton(icon:const Icon(Icons.delete_outline),onPressed:()=>setState(()=>_lines.removeAt(i).dispose()))]),
          DropdownButtonFormField<String>(value:l.product??'',isExpanded:true,decoration:const InputDecoration(labelText:'Part or service'),
            items:[const DropdownMenuItem(value:'',child:Text('Manual labour / service')),...widget.products.map((p)=>DropdownMenuItem(value:p['id'] as String,child:Text(p['sku'].toString()+' · '+p['name'].toString(),overflow:TextOverflow.ellipsis)))],
            onChanged:(v)=>setState((){
              l.product=v==null||v.isEmpty?null:v;
              if(l.product!=null){final p=widget.products.firstWhere((p)=>p['id']==l.product);l.description.text=p['name'].toString();l.price.text=p['selling_price'].toString();}
            })),
          TextFormField(controller:l.description,decoration:const InputDecoration(labelText:'Description'),validator:(v)=>(v??'').trim().isEmpty?'Description required':null),
          Row(children:[
            Expanded(child:TextFormField(controller:l.quantity,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Quantity'))),
            const SizedBox(width:8),
            Expanded(child:TextFormField(controller:l.price,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:'Unit price ('+widget.currency+')'))),
          ]),
          Row(children:[
            Expanded(child:TextFormField(controller:l.discount,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Discount'))),
            const SizedBox(width:8),
            Expanded(child:TextFormField(controller:l.rate,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Tax %'))),
          ]),
        ])));
      }),
      TextFormField(controller:_notes,minLines:2,maxLines:3,decoration:const InputDecoration(labelText:'Notes / terms')),
      const SizedBox(height:8),Align(alignment:Alignment.centerRight,child:Text('Estimated total: '+widget.currency+' '+_total.toStringAsFixed(2),style:const TextStyle(fontWeight:FontWeight.w700))),
    ])))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:_finish,child:const Text('Save draft'))],
  );
}
class _QuoteLine{
  _QuoteLine({this.product,String description='',String quantity='1',String price='',String discount='0',String rate='0'})
    :description=TextEditingController(text:description),quantity=TextEditingController(text:quantity),price=TextEditingController(text:price),discount=TextEditingController(text:discount),rate=TextEditingController(text:rate);
  String? product;final TextEditingController description,quantity,price,discount,rate;
  void dispose(){description.dispose();quantity.dispose();price.dispose();discount.dispose();rate.dispose();}
}
class _QuoteResult{
  const _QuoteResult({required this.customer,required this.job,required this.issue,required this.valid,required this.notes,required this.salesAccount,required this.taxAccount,required this.lines});
  final String? customer,job;final DateTime issue;final DateTime? valid;final String? notes;final String salesAccount;final String? taxAccount;final List<Map<String,dynamic>> lines;
}
class _SalesData{
  const _SalesData({required this.products,required this.warehouses,required this.balances,required this.accounts,required this.customers,required this.invoices,required this.receipts,required this.quotes,required this.jobs,required this.ready});
  final List<Map<String,dynamic>> products,warehouses,balances,accounts,customers,invoices,receipts,quotes,jobs;final bool ready;
}
class _SetupNotice extends StatelessWidget{
  const _SetupNotice();
  @override Widget build(BuildContext context)=>Center(child:Padding(padding:const EdgeInsets.all(28),child:Column(mainAxisSize:MainAxisSize.min,children:[
    const Icon(Icons.storage_outlined,size:42),const SizedBox(height:12),
    Text('Automotive database setup required',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:8),
    const Text('Review and apply Phase 1 Vehicles, Phase 2 Workshop and Phase 3 Quotations / POS migrations in order. Database changes are never applied automatically.',textAlign:TextAlign.center),
  ])));
}
class _PermissionNotice extends StatelessWidget{
  const _PermissionNotice(this.message);final String message;
  @override Widget build(BuildContext context)=>Center(child:Padding(padding:const EdgeInsets.all(24),child:Text(message,textAlign:TextAlign.center)));
}
class _Empty extends StatelessWidget{
  const _Empty({required this.title,required this.message});final String title,message;
  @override Widget build(BuildContext context)=>Center(child:Padding(padding:const EdgeInsets.all(28),child:Column(mainAxisSize:MainAxisSize.min,children:[
    const Icon(Icons.point_of_sale_outlined,size:42),const SizedBox(height:12),Text(title,style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:6),Text(message,textAlign:TextAlign.center),
  ])));
}
class _Status extends StatelessWidget{
  const _Status(this.status);final String status;
  @override Widget build(BuildContext context)=>Chip(visualDensity:VisualDensity.compact,label:Text(status.replaceAll('_',' ').toUpperCase(),style:const TextStyle(fontSize:10)));
}
Widget _row(String label,Object? value,{bool strong=false})=>Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Row(children:[
  Expanded(child:Text(label,style:TextStyle(fontWeight:strong?FontWeight.w700:FontWeight.normal))),
  Text(value is num?_money(value):value?.toString()??'-',style:TextStyle(fontWeight:strong?FontWeight.w700:FontWeight.normal)),
]));
double _n(Object? v)=>double.tryParse(v.toString())??0;
String _money(Object? v)=>_n(v).toStringAsFixed(2);
String _date(DateTime d)=>d.year.toString().padLeft(4,'0')+'-'+d.month.toString().padLeft(2,'0')+'-'+d.day.toString().padLeft(2,'0');
