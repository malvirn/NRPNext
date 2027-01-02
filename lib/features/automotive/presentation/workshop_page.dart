import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/friendly_error.dart';
import 'quick_add.dart';

class WorkshopPage extends StatefulWidget {
  const WorkshopPage({
    super.key,
    required this.organisationId,
    required this.permissions,
    this.initialTab = 0,
  });

  final String organisationId;
  final Set<String> permissions;
  final int initialTab;

  @override
  State<WorkshopPage> createState() => _WorkshopPageState();
}

class _WorkshopPageState extends State<WorkshopPage> with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _search = TextEditingController();
  late Future<_WorkshopData> _data;
  bool _busy = false;

  bool get _canWrite => widget.permissions.contains('workshop.write');

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this, initialIndex: widget.initialTab);
    _data = _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<_WorkshopData> _load() async {
    final db = Supabase.instance.client;
    final results = await Future.wait<dynamic>([
      db.from('workshop_job_cards')
          .select('id,job_number,customer_id,vehicle_id,assigned_technician_id,status,customer_concern,diagnosis,work_performed,odometer_km,fuel_level,promised_at,completed_at,collected_at,created_at')
          .eq('organization_id', widget.organisationId)
          .order('created_at', ascending: false),
      db.from('workshop_technicians')
          .select('id,employee_code,full_name,phone,email,specialization,is_active')
          .eq('organization_id', widget.organisationId)
          .order('full_name'),
      db.from('customers')
          .select('id,name,customer_code,is_active')
          .eq('organization_id', widget.organisationId)
          .order('name'),
      db.from('customer_vehicles')
          .select('id,customer_id,registration_number,make,model,model_year,is_active')
          .eq('organization_id', widget.organisationId)
          .order('registration_number'),
    ]);
    return _WorkshopData(
      jobs: List<Map<String, dynamic>>.from(results[0]),
      technicians: List<Map<String, dynamic>>.from(results[1]),
      customers: List<Map<String, dynamic>>.from(results[2]),
      vehicles: List<Map<String, dynamic>>.from(results[3]),
    );
  }

  Future<void> _refresh() async {
    setState(() => _data = _load());
    await _data;
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _saveTechnician(_WorkshopData data, {Map<String, dynamic>? technician}) async {
    if (!_canWrite || _busy) return;
    final name = TextEditingController(text: technician?['full_name'] as String? ?? '');
    final code = TextEditingController(text: technician?['employee_code'] as String? ?? '');
    final phone = TextEditingController(text: technician?['phone'] as String? ?? '');
    final email = TextEditingController(text: technician?['email'] as String? ?? '');
    final specialty = TextEditingController(text: technician?['specialization'] as String? ?? '');
    final form = GlobalKey<FormState>();
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(technician == null ? 'Add technician' : 'Edit technician'),
        content: SizedBox(width: 480, child: Form(
          key: form,
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Full name *'), validator: _required),
            TextFormField(controller: code, decoration: const InputDecoration(labelText: 'Employee code')),
            TextFormField(controller: phone, decoration: const InputDecoration(labelText: 'Phone')),
            TextFormField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
            TextFormField(controller: specialty, decoration: const InputDecoration(labelText: 'Specialisation')),
          ])),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(ctx, {
                'full_name': name.text.trim(),
                'employee_code': _clean(code.text),
                'phone': _clean(phone.text),
                'email': _clean(email.text),
                'specialization': _clean(specialty.text),
              });
            }
          }, child: const Text('Save technician')),
        ],
      ),
    );
    for (final c in [name, code, phone, email, specialty]) { c.dispose(); }
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final db = Supabase.instance.client;
      if (technician == null) {
        values.addAll({'organization_id': widget.organisationId, 'created_by': db.auth.currentUser?.id});
        await db.from('workshop_technicians').insert(values);
      } else {
        values.addAll({'updated_by': db.auth.currentUser?.id, 'updated_at': DateTime.now().toUtc().toIso8601String()});
        await db.from('workshop_technicians').update(values)
            .eq('organization_id', widget.organisationId).eq('id', technician['id'] as String);
      }
      await _refresh();
      _message(technician == null ? 'Technician added.' : 'Technician updated.');
    } catch (error) {
      _message('Could not save technician: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setTechnicianActive(Map<String, dynamic> technician, bool active) async {
    if (!_canWrite || _busy) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('workshop_technicians').update({
        'is_active': active,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('organization_id', widget.organisationId).eq('id', technician['id'] as String);
      await _refresh();
      _message(active ? 'Technician reactivated.' : 'Technician deactivated.');
    } catch (error) {
      _message('Could not update technician: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveJob(_WorkshopData data, {Map<String, dynamic>? job}) async {
    if (!_canWrite || _busy) return;
    final activeCustomers = data.customers.where((c) => c['is_active'] == true || c['id'] == job?['customer_id']).toList();
    final activeVehicles = data.vehicles.where((v) =>
        (v['is_active'] == true || v['id'] == job?['vehicle_id']) &&
        activeCustomers.any((c) => c['id'] == v['customer_id'])).toList();
    final concern = TextEditingController(text: job?['customer_concern'] as String? ?? '');
    final diagnosis = TextEditingController(text: job?['diagnosis'] as String? ?? '');
    final workPerformed = TextEditingController(text: job?['work_performed'] as String? ?? '');
    final odometer = TextEditingController(text: job?['odometer_km']?.toString() ?? '');
    final form = GlobalKey<FormState>();
    String? customerId = job?['customer_id'] as String? ?? (activeVehicles.isEmpty ? null : activeVehicles.first['customer_id'] as String);
    String? vehicleId = job?['vehicle_id'] as String?;
    String? technicianId = job?['assigned_technician_id'] as String?;
    String? fuel = job?['fuel_level'] as String?;
    DateTime? promised = job?['promised_at'] == null ? null : DateTime.tryParse(job!['promised_at'].toString());
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) {
        final customerVehicles = activeVehicles.where((v) => v['customer_id'] == customerId).toList();
        if (customerVehicles.isNotEmpty && !customerVehicles.any((v) => v['id'] == vehicleId)) {
          vehicleId = customerVehicles.first['id'] as String;
        }
        Future<void> quickAdd({String? forCustomer}) async {
          final added = await showQuickAdd(ctx, organisationId: widget.organisationId, customerId: forCustomer, withVehicle: true);
          if (added == null || !ctx.mounted) return;
          refresh(() {
            final customer = added.customer;
            final vehicle = added.vehicle;
            if (customer != null) {
              activeCustomers.add(customer);
              customerId = customer['id'] as String;
            }
            if (vehicle != null) {
              activeVehicles.add(vehicle);
              vehicleId = vehicle['id'] as String;
            }
          });
        }
        return AlertDialog(
          title: Text(job == null ? 'Open workshop job card' : 'Edit job card'),
          content: SizedBox(width: 540, child: Form(
            key: form,
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: customerId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Customer'),
                items: activeCustomers.map((c) => DropdownMenuItem(value: c['id'] as String, child: Text(c['name'] as String? ?? 'Customer'))).toList(),
                onChanged: (v) => refresh(() { customerId = v ?? customerId; }),
              ),
              Wrap(children: [
                TextButton.icon(onPressed: () => quickAdd(), icon: const Icon(Icons.person_add_alt), label: const Text('New customer')),
                if (customerId != null)
                  TextButton.icon(onPressed: () => quickAdd(forCustomer: customerId), icon: const Icon(Icons.directions_car_outlined), label: const Text('New vehicle')),
              ]),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: customerVehicles.any((v) => v['id'] == vehicleId) ? vehicleId : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Vehicle'),
                items: customerVehicles.map((v) => DropdownMenuItem(
                  value: v['id'] as String,
                  child: Text('${v['registration_number']} · ${v['make']} ${v['model']}', overflow: TextOverflow.ellipsis),
                )).toList(),
                onChanged: (v) => refresh(() { vehicleId = v ?? vehicleId; }),
                validator: (v) => v == null ? 'Select a vehicle for this customer' : null,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: technicianId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Assigned technician'),
                items: [
                  const DropdownMenuItem<String>(value: null, child: Text('Unassigned')),
                  ...data.technicians.where((t) => t['is_active'] == true || t['id'] == technicianId)
                      .map((t) => DropdownMenuItem(value: t['id'] as String, child: Text(t['full_name'] as String))),
                ],
                onChanged: (v) => refresh(() { technicianId = v; }),
              ),
              const SizedBox(height: 10),
              TextFormField(controller: concern, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Customer concern / reported fault *'), validator: (v) => (v ?? '').trim().length < 3 ? 'Describe the reported fault' : null),
              const SizedBox(height: 10),
              TextFormField(controller: diagnosis, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'Technician diagnosis')),
              const SizedBox(height: 10),
              TextFormField(controller: workPerformed, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'Work performed')),
              const SizedBox(height: 10),
              TextFormField(controller: odometer, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Odometer (km)'), validator: (v) {
                if ((v ?? '').trim().isEmpty) return null;
                final n = int.tryParse(v!.trim());
                return n == null || n < 0 ? 'Enter a valid odometer reading' : null;
              }),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: fuel,
                decoration: const InputDecoration(labelText: 'Fuel level on arrival'),
                items: const [
                  DropdownMenuItem(value: null, child: Text('Not recorded')),
                  DropdownMenuItem(value: 'empty', child: Text('Empty')),
                  DropdownMenuItem(value: 'quarter', child: Text('¼ tank')),
                  DropdownMenuItem(value: 'half', child: Text('½ tank')),
                  DropdownMenuItem(value: 'three_quarters', child: Text('¾ tank')),
                  DropdownMenuItem(value: 'full', child: Text('Full')),
                ],
                onChanged: (v) => refresh(() { fuel = v; }),
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Promised completion'),
                subtitle: Text(promised == null ? 'Not set' : MaterialLocalizations.of(ctx).formatMediumDate(promised!)),
                trailing: IconButton(icon: const Icon(Icons.calendar_today_outlined), onPressed: () async {
                  final picked = await showDatePicker(context: ctx, initialDate: promised ?? DateTime.now().add(const Duration(days: 1)), firstDate: DateTime.now().subtract(const Duration(days: 365)), lastDate: DateTime.now().add(const Duration(days: 3650)));
                  if (picked != null) refresh(() { promised = picked; });
                }),
              ),
            ])),
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(ctx, {
                  'customer_id': customerId,
                  'vehicle_id': vehicleId,
                  'assigned_technician_id': technicianId,
                  'customer_concern': concern.text.trim(),
                  'diagnosis': _clean(diagnosis.text),
                  'work_performed': _clean(workPerformed.text),
                  'odometer_km': odometer.text.trim().isEmpty ? null : int.parse(odometer.text.trim()),
                  'fuel_level': fuel,
                  'promised_at': promised?.toUtc().toIso8601String(),
                });
              }
            }, child: const Text('Save job card')),
          ],
        );
      }),
    );
    concern.dispose();
    diagnosis.dispose();
    workPerformed.dispose();
    odometer.dispose();
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final db = Supabase.instance.client;
      if (job == null) {
        values.addAll({'organization_id': widget.organisationId, 'created_by': db.auth.currentUser?.id});
        await db.from('workshop_job_cards').insert(values);
      } else {
        values.addAll({'updated_by': db.auth.currentUser?.id, 'updated_at': DateTime.now().toUtc().toIso8601String()});
        await db.from('workshop_job_cards').update(values)
            .eq('organization_id', widget.organisationId).eq('id', job['id'] as String);
      }
      await _refresh();
      _message(job == null ? 'Job card opened.' : 'Job card updated.');
    } catch (error) {
      _message('Could not save job card: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeStatus(Map<String, dynamic> job, String next) async {
    if (!_canWrite || _busy) return;
    final current = job['status'] as String;
    final allowed = _nextStatuses[current] ?? const <String>[];
    if (!allowed.contains(next)) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('workshop_job_cards').update({
        'status': next,
        'updated_by': Supabase.instance.client.auth.currentUser?.id,
      }).eq('organization_id', widget.organisationId).eq('id', job['id'] as String);
      await _refresh();
      _message('Job card moved to ${_statusLabel(next)}.');
    } catch (error) {
      _message('Could not update job status: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showJob(Map<String, dynamic> job, _WorkshopData data) async {
    final inspectionFuture = Supabase.instance.client.from('workshop_job_card_inspections')
        .select('id,inspection_area,inspection_item,condition,notes')
        .eq('organization_id', widget.organisationId)
        .eq('job_card_id', job['id'] as String)
        .order('inspection_area').order('inspection_item');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Job card ${job['job_number']}'),
        content: SizedBox(width: 620, child: FutureBuilder<List<Map<String, dynamic>>>(
          future: inspectionFuture.then((rows) => List<Map<String, dynamic>>.from(rows)),
          builder: (ctx, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
            if (snapshot.hasError) return Text('Inspection records unavailable: ${friendlyErrorMessage(snapshot.error!)}');
            final inspections = snapshot.data!;
            final customer = data.customers.where((c) => c['id'] == job['customer_id']).firstOrNull;
            final vehicle = data.vehicles.where((v) => v['id'] == job['vehicle_id']).firstOrNull;
            final tech = data.technicians.where((t) => t['id'] == job['assigned_technician_id']).firstOrNull;
            return SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(customer?['name'] as String? ?? 'Customer', style: Theme.of(ctx).textTheme.titleMedium),
              Text(vehicle == null ? 'Vehicle unavailable' : '${vehicle['registration_number']} · ${vehicle['make']} ${vehicle['model']}'),
              Text('Technician: ${tech?['full_name'] ?? 'Unassigned'}'),
              const SizedBox(height: 8),
              _StatusChip(status: job['status'] as String),
              const SizedBox(height: 12),
              const Text('Customer concern', style: TextStyle(fontWeight: FontWeight.w600)),
              Text(job['customer_concern'] as String? ?? ''),
              if ((job['diagnosis'] as String? ?? '').isNotEmpty) ...[
                const SizedBox(height: 8), const Text('Diagnosis', style: TextStyle(fontWeight: FontWeight.w600)), Text(job['diagnosis'] as String),
              ],
              if ((job['work_performed'] as String? ?? '').isNotEmpty) ...[
                const SizedBox(height: 8), const Text('Work performed', style: TextStyle(fontWeight: FontWeight.w600)), Text(job['work_performed'] as String),
              ],
              const Divider(height: 24),
              Row(children: [
                Expanded(child: Text('Vehicle inspection', style: Theme.of(ctx).textTheme.titleMedium)),
                if (_canWrite && inspections.isEmpty && job['status'] != 'completed' && job['status'] != 'collected' && job['status'] != 'cancelled')
                  TextButton.icon(onPressed: () { Navigator.pop(ctx); _addInspectionChecklist(job); }, icon: const Icon(Icons.playlist_add), label: const Text('Add checklist')),
              ]),
              if (inspections.isEmpty) const Text('No inspection items recorded yet. Add the standard checklist to start the vehicle inspection.'),
              ...inspections.map((item) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(item['inspection_item'] as String),
                subtitle: Text('${item['inspection_area']} · ${item['notes'] ?? ''}'),
                trailing: _canWrite && job['status'] != 'completed' && job['status'] != 'collected' && job['status'] != 'cancelled' ? PopupMenuButton<String>(
                  tooltip: 'Update inspection result',
                  onSelected: (value) => _updateInspection(item, value),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'good', child: Text('Good')),
                    PopupMenuItem(value: 'attention', child: Text('Needs attention')),
                    PopupMenuItem(value: 'failed', child: Text('Failed')),
                    PopupMenuItem(value: 'not_checked', child: Text('Not checked')),
                  ],
                  child: _InspectionChip(condition: item['condition'] as String),
                ) : _InspectionChip(condition: item['condition'] as String),
              )),
              if (_canWrite) ...[
                const Divider(height: 24),
                const Text('Move job card', style: TextStyle(fontWeight: FontWeight.w600)),
                Wrap(spacing: 8, children: (_nextStatuses[job['status']] ?? const <String>[]).map((next) => OutlinedButton(
                  onPressed: _busy ? null : () async {
                    Navigator.pop(ctx);
                    await _changeStatus(job, next);
                  },
                  child: Text(_statusLabel(next)),
                )).toList()),
              ],
            ]));
          },
        )),
        actions: [
          if (_canWrite) TextButton.icon(onPressed: () {
            Navigator.pop(ctx);
            _saveJob(data, job: job);
          }, icon: const Icon(Icons.edit_outlined), label: const Text('Edit job')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _addInspectionChecklist(Map<String, dynamic> job) async {
    if (!_canWrite || _busy) return;
    const checklist = <String, List<String>>{
      'Exterior': ['Bodywork and paint', 'Windscreen and windows', 'Lights and indicators', 'Mirrors and wipers', 'Tyres and wheel condition'],
      'Under bonnet': ['Engine oil level', 'Coolant level', 'Brake fluid level', 'Battery and terminals', 'Visible leaks'],
      'Interior and safety': ['Dashboard warning lights', 'Horn and seat belts', 'Air conditioning', 'Interior condition'],
      'Road test': ['Engine operation', 'Braking performance', 'Steering and suspension', 'Unusual noise or vibration'],
    };
    setState(() => _busy = true);
    try {
      final rows = <Map<String, dynamic>>[];
      for (final group in checklist.entries) {
        for (final item in group.value) {
          rows.add({
            'organization_id': widget.organisationId,
            'job_card_id': job['id'],
            'inspection_area': group.key,
            'inspection_item': item,
            'condition': 'not_checked',
          });
        }
      }
      await Supabase.instance.client.from('workshop_job_card_inspections').insert(rows);
      await _refresh();
      _message('Vehicle inspection checklist added.');
    } catch (error) {
      _message('Could not add inspection checklist: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateInspection(Map<String, dynamic> item, String condition) async {
    if (!_canWrite || _busy) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('workshop_job_card_inspections').update({
        'condition': condition,
        'checked_by': Supabase.instance.client.auth.currentUser?.id,
        'checked_at': DateTime.now().toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('organization_id', widget.organisationId).eq('id', item['id'] as String);
      await _refresh();
      _message('Inspection result saved. Reopen the job card to see the update.');
    } catch (error) {
      _message('Could not save inspection result: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
    Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Workshop', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            const Text('Manage repair jobs, technician assignments and vehicle inspections.'),
          ])),
          if (_canWrite) FilledButton.icon(
            onPressed: _busy ? null : () async {
              try { await _saveJob(await _data); } catch (error) { _message('Workshop records unavailable: ${friendlyErrorMessage(error)}'); }
            },
            icon: const Icon(Icons.add),
            label: const Text('Open job card'),
          ),
        ]),
      ),
      TabBar(controller: _tabs, tabs: const [Tab(text: 'Job cards'), Tab(text: 'Technicians')]),
      Expanded(child: FutureBuilder<_WorkshopData>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return _WorkshopUnavailable(message: friendlyErrorMessage(snapshot.error!));
          final data = snapshot.data!;
          return TabBarView(controller: _tabs, children: [
            _buildJobs(data),
            _buildTechnicians(data),
          ]);
        },
      )),
    ]),
    if (_busy) const Positioned.fill(child: ColoredBox(color: Color(0x22000000), child: Center(child: CircularProgressIndicator()))),
  ]);

  Widget _buildJobs(_WorkshopData data) {
    final term = _search.text.trim().toLowerCase();
    final customers = {for (final c in data.customers) c['id']: c};
    final vehicles = {for (final v in data.vehicles) v['id']: v};
    final technicians = {for (final t in data.technicians) t['id']: t};
    final jobs = data.jobs.where((j) {
      final customer = customers[j['customer_id']];
      final vehicle = vehicles[j['vehicle_id']];
      final haystack = [j['job_number'], j['customer_concern'], customer?['name'], vehicle?['registration_number'], vehicle?['make'], vehicle?['model']]
          .where((x) => x != null).join(' ').toLowerCase();
      return term.isEmpty || haystack.contains(term);
    }).toList();
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 8), child: TextField(
        controller: _search,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search job number, customer or vehicle'),
      )),
      Expanded(child: jobs.isEmpty
          ? const _WorkshopEmpty(title: 'No workshop job cards', message: 'Open a job card when a customer brings a vehicle in for inspection or repair.')
          : RefreshIndicator(onRefresh: _refresh, child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              itemCount: jobs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final job = jobs[index];
                final customer = customers[job['customer_id']];
                final vehicle = vehicles[job['vehicle_id']];
                final tech = technicians[job['assigned_technician_id']];
                return Card(child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.car_repair_outlined)),
                  title: Text('${job['job_number']} · ${vehicle?['registration_number'] ?? 'Vehicle'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${customer?['name'] ?? 'Customer'} · ${tech?['full_name'] ?? 'Unassigned'}\n${job['customer_concern'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
                  isThreeLine: true,
                  trailing: _StatusChip(status: job['status'] as String),
                  onTap: () => _showJob(job, data),
                ));
              },
            ))),
    ]);
  }

  Widget _buildTechnicians(_WorkshopData data) => Column(children: [
    if (_canWrite) Align(alignment: Alignment.centerRight, child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: OutlinedButton.icon(onPressed: _busy ? null : () => _saveTechnician(data), icon: const Icon(Icons.person_add_alt_1), label: const Text('Add technician')),
    )),
    Expanded(child: data.technicians.isEmpty
        ? const _WorkshopEmpty(title: 'No technicians registered', message: 'Add your workshop technicians so they can be assigned to repair jobs.')
        : RefreshIndicator(onRefresh: _refresh, child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            itemCount: data.technicians.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final t = data.technicians[index];
              final active = t['is_active'] == true;
              return Card(child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.engineering_outlined)),
                title: Text(t['full_name'] as String),
                subtitle: Text([
                  if ((t['employee_code'] as String? ?? '').isNotEmpty) t['employee_code'],
                  if ((t['specialization'] as String? ?? '').isNotEmpty) t['specialization'],
                  if ((t['phone'] as String? ?? '').isNotEmpty) t['phone'],
                  if (!active) 'Inactive',
                ].join(' · ')),
                trailing: _canWrite ? PopupMenuButton<String>(
                  onSelected: (v) => v == 'edit' ? _saveTechnician(data, technician: t) : _setTechnicianActive(t, !active),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'status', child: Text(active ? 'Deactivate' : 'Reactivate')),
                  ],
                ) : null,
              ));
            },
          ))),
  ]);
}

const _nextStatuses = <String, List<String>>{
  'received': ['diagnosis', 'cancelled'],
  'diagnosis': ['awaiting_authorisation', 'in_progress', 'cancelled'],
  'awaiting_authorisation': ['diagnosis', 'in_progress', 'cancelled'],
  'in_progress': ['awaiting_authorisation', 'completed', 'cancelled'],
  'completed': ['collected'],
};

String _statusLabel(String value) => switch (value) {
  'received' => 'Received',
  'diagnosis' => 'Diagnosis',
  'awaiting_authorisation' => 'Awaiting authorisation',
  'in_progress' => 'In progress',
  'completed' => 'Completed',
  'collected' => 'Collected',
  'cancelled' => 'Cancelled',
  _ => value,
};

String? _required(String? value) => (value ?? '').trim().isEmpty ? 'This field is required' : null;
String? _clean(String value) => value.trim().isEmpty ? null : value.trim();

class _WorkshopData {
  const _WorkshopData({required this.jobs, required this.technicians, required this.customers, required this.vehicles});
  final List<Map<String, dynamic>> jobs;
  final List<Map<String, dynamic>> technicians;
  final List<Map<String, dynamic>> customers;
  final List<Map<String, dynamic>> vehicles;
}

class _WorkshopUnavailable extends StatelessWidget {
  const _WorkshopUnavailable({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Center(child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 520),
    child: Padding(padding: const EdgeInsets.all(24), child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.handyman_outlined, size: 42),
        const SizedBox(height: 12),
        Text('Workshop database setup required', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text('Apply the Phase 1 vehicle migration and the Phase 2 workshop migration before using job cards and technician records.', textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
      ],
    )),
  ));
}

class _WorkshopEmpty extends StatelessWidget {
  const _WorkshopEmpty({required this.title, required this.message});
  final String title;
  final String message;
  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(28),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.car_repair_outlined, size: 42),
      const SizedBox(height: 12),
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      Text(message, textAlign: TextAlign.center),
    ]),
  ));
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});
  final String status;
  @override
  Widget build(BuildContext context) => Chip(
    visualDensity: VisualDensity.compact,
    label: Text(_statusLabel(status), style: const TextStyle(fontSize: 11)),
  );
}

class _InspectionChip extends StatelessWidget {
  const _InspectionChip({required this.condition});
  final String condition;
  @override
  Widget build(BuildContext context) => Chip(
    visualDensity: VisualDensity.compact,
    label: Text(switch (condition) {
      'good' => 'Good',
      'attention' => 'Attention',
      'failed' => 'Failed',
      _ => 'Not checked',
    }, style: const TextStyle(fontSize: 11)),
  );
}
