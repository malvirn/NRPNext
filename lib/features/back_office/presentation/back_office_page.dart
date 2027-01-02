import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/friendly_error.dart';

class BackOfficePage extends StatefulWidget {
  const BackOfficePage({super.key, required this.organisationId, required this.currencyCode, required this.permissions, required this.initialSection});
  final String organisationId;
  final String currencyCode;
  final Set<String> permissions;
  final String initialSection;
  @override State<BackOfficePage> createState() => _BackOfficePageState();
}

class _BackOfficePageState extends State<BackOfficePage> {
  static const sections = ['Bank Accounts', 'Tax Codes', 'Employees', 'Leave'];
  late String section;
  late Future<List<dynamic>> data;
  bool busy = false;
  SupabaseClient get db => Supabase.instance.client;
  bool get canAccounting => widget.permissions.contains('accounting.manage');
  bool get canPeople => widget.permissions.contains('people.write');
  double number(dynamic v) => double.tryParse(v?.toString() ?? '') ?? 0;
  List<Map<String,dynamic>> maps(dynamic v) => List<Map<String,dynamic>>.from(v as List);

  @override void initState() { super.initState(); section = sections.contains(widget.initialSection) ? widget.initialSection : sections.first; data = load(); }
  Future<List<dynamic>> load() => Future.wait<dynamic>([
    db.from('bank_accounts').select('id,name,bank_name,account_number_masked,currency_code,opening_balance,is_active,account_id').eq('organization_id',widget.organisationId).order('name'),
    db.from('bank_transactions').select('id,bank_account_id,transaction_number,transaction_date,direction,amount,description,reconciliation_status').eq('organization_id',widget.organisationId).order('transaction_date',ascending:false).limit(100),
    db.from('bank_reconciliations').select('id,bank_account_id,statement_start,statement_end,difference,status').eq('organization_id',widget.organisationId).order('created_at',ascending:false).limit(50),
    db.from('tax_codes').select('id,code,name,rate,tax_type,is_inclusive,is_active').eq('organization_id',widget.organisationId).order('code'),
    db.from('employees').select('id,employee_number,first_name,last_name,email,phone,job_title,employment_type,employment_status').eq('organization_id',widget.organisationId).order('last_name'),
    db.from('leave_requests').select('id,employee_id,starts_on,ends_on,days_requested,reason,status').eq('organization_id',widget.organisationId).order('requested_at',ascending:false).limit(100),
    db.from('leave_types').select('id,name,annual_allowance,is_paid').eq('organization_id',widget.organisationId).eq('is_active',true).order('name'),
  ]);
  Future<void> refresh() async { setState(() => data = load()); await data; }
  void message(String value) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value))); }
  Future<void> run(Future<void> Function() action, String done) async {
    if (busy) return; setState(() => busy = true);
    try { await action(); await refresh(); message(done); } catch (e) { message(friendlyErrorMessage(e)); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> addBank() async {
    if (!canAccounting) return;
    final accounts = maps(await db.from('accounts').select('id,code,name').eq('organization_id',widget.organisationId).eq('account_type','asset').eq('is_active',true).order('code'));
    if (accounts.isEmpty) { message('Create an active bank or cash asset account in Chart of Accounts first.'); return; }
    String accountId = accounts.first['id'] as String;
    final name = TextEditingController(), bank = TextEditingController(), masked = TextEditingController(), balance = TextEditingController(text:'0');
    final form = GlobalKey<FormState>();
    final values = await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(title:const Text('Add bank account'),content:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextFormField(controller:name,decoration:const InputDecoration(labelText:'Account label'),validator:(v)=>(v??'').trim().isEmpty?'Required':null),
      TextFormField(controller:bank,decoration:const InputDecoration(labelText:'Bank name'),validator:(v)=>(v??'').trim().isEmpty?'Required':null),
      TextFormField(controller:masked,decoration:const InputDecoration(labelText:'Masked account number')),
      DropdownButtonFormField<String>(initialValue:accountId,decoration:const InputDecoration(labelText:'Linked chart account'),items:accounts.map((a)=>DropdownMenuItem(value:a['id'] as String,child:Text(a['code'].toString()+' · '+a['name'].toString()))).toList(),onChanged:(v)=>accountId=v??accountId),
      TextFormField(controller:balance,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Opening balance'),validator:(v)=>number(v)>=0?null:'Invalid balance'),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>form.currentState!.validate()?Navigator.pop(c,[name.text,bank.text,masked.text,balance.text,accountId]):null,child:const Text('Save'))]));
    name.dispose(); bank.dispose(); masked.dispose(); balance.dispose();
    if(values==null)return;
    await run(()async{await db.from('bank_accounts').insert({'organization_id':widget.organisationId,'name':values[0].trim(),'bank_name':values[1].trim(),'account_number_masked':values[2].trim().isEmpty?null:values[2].trim(),'currency_code':widget.currencyCode,'opening_balance':number(values[3]),'account_id':values[4],'is_active':true});},'Bank account saved.');
  }

  Future<void> addTax() async {
    if (!canAccounting) return;
    final code=TextEditingController(),name=TextEditingController(),rate=TextEditingController();
    String type='sales'; bool inclusive=false; final form=GlobalKey<FormState>();
    final values=await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(title:const Text('Add tax code'),content:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextFormField(controller:code,decoration:const InputDecoration(labelText:'Code'),validator:(v)=>(v??'').trim().isEmpty?'Required':null),
      TextFormField(controller:name,decoration:const InputDecoration(labelText:'Name'),validator:(v)=>(v??'').trim().isEmpty?'Required':null),
      TextFormField(controller:rate,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Rate (%)'),validator:(v)=>number(v)>=0&&number(v)<=100?null:'Enter 0 to 100'),
      DropdownButtonFormField<String>(initialValue:type,decoration:const InputDecoration(labelText:'Tax type'),items:const [DropdownMenuItem(value:'sales',child:Text('Sales')),DropdownMenuItem(value:'purchase',child:Text('Purchase')),DropdownMenuItem(value:'withholding',child:Text('Withholding')),DropdownMenuItem(value:'other',child:Text('Other'))],onChanged:(v)=>type=v??type),
      StatefulBuilder(builder:(context,setLocal)=>CheckboxListTile(value:inclusive,title:const Text('Tax-inclusive'),contentPadding:EdgeInsets.zero,onChanged:(v)=>setLocal(()=>inclusive=v??false))),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>form.currentState!.validate()?Navigator.pop(c,[code.text,name.text,rate.text,type,inclusive.toString()]):null,child:const Text('Save'))]));
    code.dispose(); name.dispose(); rate.dispose(); if(values==null)return;
    await run(()async{await db.from('tax_codes').insert({'organization_id':widget.organisationId,'code':values[0].trim().toUpperCase(),'name':values[1].trim(),'rate':number(values[2]),'tax_type':values[3],'is_inclusive':values[4]=='true','is_active':true});},'Tax code saved.');
  }

  Future<void> addEmployee() async {
    if (!canPeople) return;
    final number=TextEditingController(),first=TextEditingController(),last=TextEditingController(),email=TextEditingController(),phone=TextEditingController(),job=TextEditingController();
    String type='permanent'; final form=GlobalKey<FormState>();
    final values=await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(title:const Text('Add employee'),content:Form(key:form,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextFormField(controller:number,decoration:const InputDecoration(labelText:'Employee number'),validator:(v)=>(v??'').trim().isEmpty?'Required':null),
      TextFormField(controller:first,decoration:const InputDecoration(labelText:'First name'),validator:(v)=>(v??'').trim().isEmpty?'Required':null),
      TextFormField(controller:last,decoration:const InputDecoration(labelText:'Last name'),validator:(v)=>(v??'').trim().isEmpty?'Required':null),
      TextFormField(controller:email,decoration:const InputDecoration(labelText:'Work email')),
      TextFormField(controller:phone,decoration:const InputDecoration(labelText:'Phone')),
      TextFormField(controller:job,decoration:const InputDecoration(labelText:'Job title')),
      DropdownButtonFormField<String>(initialValue:type,decoration:const InputDecoration(labelText:'Employment type'),items:const [DropdownMenuItem(value:'permanent',child:Text('Permanent')),DropdownMenuItem(value:'contract',child:Text('Contract')),DropdownMenuItem(value:'temporary',child:Text('Temporary')),DropdownMenuItem(value:'casual',child:Text('Casual')),DropdownMenuItem(value:'intern',child:Text('Intern'))],onChanged:(v)=>type=v??type),
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>form.currentState!.validate()?Navigator.pop(c,[number.text,first.text,last.text,email.text,phone.text,job.text,type]):null,child:const Text('Save employee'))]));
    number.dispose();first.dispose();last.dispose();email.dispose();phone.dispose();job.dispose();if(values==null)return;
    await run(()async{await db.from('employees').insert({'organization_id':widget.organisationId,'employee_number':values[0].trim(),'first_name':values[1].trim(),'last_name':values[2].trim(),'email':values[3].trim().isEmpty?null:values[3].trim(),'phone':values[4].trim().isEmpty?null:values[4].trim(),'job_title':values[5].trim().isEmpty?null:values[5].trim(),'employment_type':values[6],'employment_status':'active','hire_date':DateTime.now().toIso8601String().substring(0,10)});},'Employee saved.');
  }

  Future<void> reconcileBank(List<Map<String,dynamic>> banks) async {
    if(!canAccounting)return;
    if(banks.isEmpty){message('Add a bank account first.');return;}
    String bankId=banks.first['id'] as String;
    final closing=TextEditingController();
    final form=GlobalKey<FormState>();
    final values=await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(title:const Text('Compare bank statement'),content:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(initialValue:bankId,decoration:const InputDecoration(labelText:'Bank account'),items:banks.map((b)=>DropdownMenuItem(value:b['id'] as String,child:Text(b['name'].toString()))).toList(),onChanged:(v)=>bankId=v??bankId),
      TextFormField(controller:closing,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Statement closing balance'),validator:(v)=>double.tryParse(v??'')!=null?null:'Enter a valid balance'),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>form.currentState!.validate()?Navigator.pop(c,[bankId,closing.text]):null,child:const Text('Compare'))]));
    closing.dispose();
    if(values==null)return;
    await run(()async{
      final bank=banks.firstWhere((b)=>b['id']==values[0]);
      final end=DateTime.now().toIso8601String().substring(0,10);
      final start=DateTime(DateTime.now().year,DateTime.now().month,1).toIso8601String().substring(0,10);
      final rows=await db.from('journal_lines').select('debit,credit,journals!inner(journal_date,status)').eq('organization_id',widget.organisationId).eq('account_id',bank['account_id']).eq('journals.status','posted').lte('journals.journal_date',end);
      final book=number(bank['opening_balance'])+(rows as List).fold<double>(0,(sum,row)=>sum+number(row['debit'])-number(row['credit']));
      final statement=number(values[1]);
      await db.from('bank_reconciliations').insert({'organization_id':widget.organisationId,'bank_account_id':values[0],'statement_start':start,'statement_end':end,'statement_closing_balance':statement,'book_closing_balance':book,'difference':statement-book,'status':'draft','prepared_by':db.auth.currentUser?.id});
    },'Statement comparison saved as a draft. Match and review transactions before completing reconciliation.');
  }

  Future<void> createLeaveRequest(List<Map<String,dynamic>> employees,List<Map<String,dynamic>> types) async {
    if(!canPeople)return;
    final active=employees.where((e)=>e['employment_status']=='active').toList();
    if(active.isEmpty||types.isEmpty){message('Add an active employee and an active leave type first.');return;}
    String employeeId=active.first['id'] as String;
    String typeId=types.first['id'] as String;
    final reason=TextEditingController();
    final requestedDays=TextEditingController(text:'1');
    final chosen=await showDialog<List<String>>(context:context,builder:(c)=>AlertDialog(title:const Text('New leave request'),content:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(initialValue:employeeId,isExpanded:true,decoration:const InputDecoration(labelText:'Employee'),items:active.map((e)=>DropdownMenuItem(value:e['id'] as String,child:Text(e['first_name'].toString()+' '+e['last_name'].toString()))).toList(),onChanged:(v)=>employeeId=v??employeeId),
      DropdownButtonFormField<String>(initialValue:typeId,isExpanded:true,decoration:const InputDecoration(labelText:'Leave type'),items:types.map((e)=>DropdownMenuItem(value:e['id'] as String,child:Text(e['name'].toString()))).toList(),onChanged:(v)=>typeId=v??typeId),
      TextField(controller:requestedDays,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Days requested')),
      TextField(controller:reason,decoration:const InputDecoration(labelText:'Reason')),
    ]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:()=>number(requestedDays.text)>0?Navigator.pop(c,[employeeId,typeId,requestedDays.text,reason.text]):null,child:const Text('Choose dates'))]));
    reason.dispose();requestedDays.dispose();if(chosen==null)return;
    final today=DateTime.now();
    final start=await showDatePicker(context:context,initialDate:today,firstDate:DateTime(today.year-1),lastDate:DateTime(today.year+3));
    if(start==null||!mounted)return;
    final end=await showDatePicker(context:context,initialDate:start,firstDate:start,lastDate:DateTime(start.year+1));
    if(end==null||!mounted)return;
    await run(()async{await db.from('leave_requests').insert({'organization_id':widget.organisationId,'employee_id':chosen[0],'leave_type_id':chosen[1],'starts_on':start.toIso8601String().substring(0,10),'ends_on':end.toIso8601String().substring(0,10),'days_requested':number(chosen[2]),'reason':chosen[3].trim().isEmpty?null:chosen[3].trim(),'status':'pending'});},'Leave request submitted.');
  }

  Future<void> decideLeave(Map<String,dynamic> item,bool approve) async {
    if(!canPeople)return;
    await run(()async{await db.from('leave_requests').update({'status':approve?'approved':'rejected','decided_by':db.auth.currentUser?.id,'decided_at':DateTime.now().toUtc().toIso8601String()}).eq('id',item['id']).eq('organization_id',widget.organisationId).eq('status','pending');},approve?'Leave approved.':'Leave rejected.');
  }

  @override Widget build(BuildContext context)=>FutureBuilder<List<dynamic>>(future:data,builder:(context,s)=>Column(children:[
    Padding(padding:const EdgeInsets.fromLTRB(20,24,20,10),child:Row(children:[Expanded(child:Text(section,style:Theme.of(context).textTheme.headlineMedium)),if(s.hasData&&section=='Bank Accounts'&&canAccounting)FilledButton.icon(onPressed:busy?null:addBank,icon:const Icon(Icons.add),label:const Text('Add account')),if(s.hasData&&section=='Bank Accounts'&&canAccounting)IconButton(tooltip:'Compare statement',onPressed:busy?null:()=>reconcileBank(maps(s.data![0])),icon:const Icon(Icons.fact_check_outlined)),if(s.hasData&&section=='Tax Codes'&&canAccounting)FilledButton.icon(onPressed:busy?null:addTax,icon:const Icon(Icons.add),label:const Text('Add tax code')),if(s.hasData&&section=='Employees'&&canPeople)FilledButton.icon(onPressed:busy?null:addEmployee,icon:const Icon(Icons.add),label:const Text('Add employee')),if(s.hasData&&section=='Leave'&&canPeople)FilledButton.icon(onPressed:busy?null:()=>createLeaveRequest(maps(s.data![4]),maps(s.data![6])),icon:const Icon(Icons.add),label:const Text('New request'))])),
    SingleChildScrollView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[for(final x in sections)Padding(padding:const EdgeInsets.only(right:8),child:ChoiceChip(label:Text(x),selected:section==x,onSelected:(_)=>setState(()=>section=x)))])),
    Expanded(child:s.connectionState!=ConnectionState.done?const Center(child:CircularProgressIndicator()):s.hasError?Center(child:Text(friendlyErrorMessage(s.error!))):body(s.data!)),
    if(busy)const LinearProgressIndicator(),
  ]));
  Widget body(List<dynamic> raw){
    final banks=maps(raw[0]),transactions=maps(raw[1]),reconciliations=maps(raw[2]),taxes=maps(raw[3]),employees=maps(raw[4]),leave=maps(raw[5]);
    if(section=='Bank Accounts')return RefreshIndicator(onRefresh:refresh,child:ListView(children:[
      for(final b in banks)ListTile(leading:const Icon(Icons.account_balance),title:Text(b['name'].toString()),subtitle:Text(b['bank_name'].toString()+' · '+(b['account_number_masked']?.toString()??'No number')+' · '+b['currency_code'].toString()+' '+number(b['opening_balance']).toStringAsFixed(2))),
      const ListTile(title:Text('Recent transactions',style:TextStyle(fontWeight:FontWeight.bold))),
      for(final t in transactions)ListTile(dense:true,title:Text(t['description']?.toString()??t['transaction_number'].toString()),subtitle:Text(t['transaction_date'].toString()+' · '+t['reconciliation_status'].toString()),trailing:Text((t['direction']=='out'?'−':'+')+number(t['amount']).toStringAsFixed(2))),
      const ListTile(title:Text('Reconciliation history',style:TextStyle(fontWeight:FontWeight.bold))),
      for(final r in reconciliations)ListTile(dense:true,title:Text(r['statement_start'].toString()+' to '+r['statement_end'].toString()),subtitle:Text('Status: '+r['status'].toString()),trailing:Text('Difference '+number(r['difference']).toStringAsFixed(2))),
    ]));
    if(section=='Tax Codes')return RefreshIndicator(onRefresh:refresh,child:ListView(children:[for(final t in taxes)ListTile(leading:const Icon(Icons.percent),title:Text(t['code'].toString()+' · '+t['name'].toString()),subtitle:Text(t['tax_type'].toString()+' · '+number(t['rate']).toStringAsFixed(2)+'% · '+(t['is_inclusive']==true?'Inclusive':'Exclusive')),trailing:Text(t['is_active']==true?'Active':'Inactive'))]));
    if(section=='Employees')return RefreshIndicator(onRefresh:refresh,child:ListView(children:[for(final e in employees)ListTile(leading:const Icon(Icons.person_outline),title:Text(e['first_name'].toString()+' '+e['last_name'].toString()),subtitle:Text(e['employee_number'].toString()+' · '+(e['job_title']?.toString()??'No job title')+' · '+e['employment_type'].toString()),trailing:PopupMenuButton<String>(onSelected:(v)=>run(()async{await db.from('employees').update({'employment_status':v}).eq('id',e['id']).eq('organization_id',widget.organisationId);},'Employee status updated.'),itemBuilder:(_)=>[if(canPeople&&e['employment_status']=='active')const PopupMenuItem(value:'terminated',child:Text('Terminate')),if(canPeople&&e['employment_status']=='terminated')const PopupMenuItem(value:'active',child:Text('Reactivate'))]))]));
    return RefreshIndicator(onRefresh:refresh,child:ListView(children:[for(final l in leave)ListTile(leading:const Icon(Icons.event_available),title:Text(l['employee_id'].toString()),subtitle:Text(l['starts_on'].toString()+' to '+l['ends_on'].toString()+' · '+l['days_requested'].toString()+' days · '+l['status'].toString()),trailing:l['status']=='pending'&&canPeople?PopupMenuButton<String>(onSelected:(v)=>decideLeave(l,v=='approve'),itemBuilder:(_)=>const [PopupMenuItem(value:'approve',child:Text('Approve')),PopupMenuItem(value:'reject',child:Text('Reject'))]):null)]));
  }
}
