import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/friendly_error.dart';

class AutomotiveDashboardPage extends StatefulWidget {
  const AutomotiveDashboardPage({
    super.key,
    required this.organisationId,
    required this.organisationName,
    required this.onOpen,
  });

  final String organisationId;
  final String organisationName;
  final ValueChanged<String> onOpen;

  @override
  State<AutomotiveDashboardPage> createState() => _AutomotiveDashboardPageState();
}

class _AutomotiveDashboardPageState extends State<AutomotiveDashboardPage> {
  late Future<_AutomotiveSummary> _summary;

  @override
  void initState() {
    super.initState();
    _summary = _load();
  }

  String _day(DateTime value) => '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  Future<_AutomotiveSummary> _load() async {
    final db = Supabase.instance.client;
    final since = DateTime.now().subtract(const Duration(days: 6));
    final from = _day(since);
    final results = await Future.wait<dynamic>([
      db.from('customers').select('id').eq('organization_id', widget.organisationId),
      db.from('products').select('id').eq('organization_id', widget.organisationId),
      db.from('customer_vehicles').select('id').eq('organization_id', widget.organisationId),
      db.from('stock_balances').select('id').eq('organization_id', widget.organisationId),
      db.from('workshop_job_cards').select('id,status').eq('organization_id', widget.organisationId),
      db.from('sales_invoices').select('issue_date,grand_total').eq('organization_id', widget.organisationId).eq('status', 'posted').gte('issue_date', from),
      db.from('customer_payments').select('paid_at,amount').eq('organization_id', widget.organisationId).eq('status', 'posted').gte('paid_at', since.toUtc().toIso8601String()),
      db.from('expenses').select('expense_date,amount').eq('organization_id', widget.organisationId).eq('status', 'paid').gte('expense_date', from),
    ]);
    final sales = List<double>.filled(7, 0);
    final cashIn = List<double>.filled(7, 0);
    final cashOut = List<double>.filled(7, 0);
    for (final row in results[5] as List) {
      final date = DateTime.tryParse(row['issue_date']?.toString() ?? '');
      if (date != null) {
        final index = DateTime(date.year, date.month, date.day).difference(DateTime(since.year, since.month, since.day)).inDays;
        if (index >= 0 && index < 7) sales[index] += _number(row['grand_total']);
      }
    }
    for (final row in results[6] as List) {
      final date = DateTime.tryParse(row['paid_at']?.toString() ?? '');
      if (date != null) {
        final index = DateTime(date.year, date.month, date.day).difference(DateTime(since.year, since.month, since.day)).inDays;
        if (index >= 0 && index < 7) cashIn[index] += _number(row['amount']);
      }
    }
    for (final row in results[7] as List) {
      final date = DateTime.tryParse(row['expense_date']?.toString() ?? '');
      if (date != null) {
        final index = DateTime(date.year, date.month, date.day).difference(DateTime(since.year, since.month, since.day)).inDays;
        if (index >= 0 && index < 7) cashOut[index] += _number(row['amount']);
      }
    }
    final jobs = List<Map<String, dynamic>>.from(results[4]);
    final statuses = <String, int>{};
    for (final job in jobs) {
      final status = job['status']?.toString() ?? 'unknown';
      statuses[status] = (statuses[status] ?? 0) + 1;
    }
    return _AutomotiveSummary(
      customers: (results[0] as List).length,
      parts: (results[1] as List).length,
      vehicles: (results[2] as List).length,
      stockBalances: (results[3] as List).length,
      jobCards: jobs.length,
      sales: sales,
      cashIn: cashIn,
      cashOut: cashOut,
      jobStatuses: statuses,
    );
  }

  double _number(dynamic value) => value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
  void _refresh() => setState(() => _summary = _load());

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () async => _refresh(),
    child: FutureBuilder<_AutomotiveSummary>(
      future: _summary,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Workspace summary is unavailable'),
              Text(friendlyErrorMessage(snapshot.error!)),
              TextButton(onPressed: _refresh, child: const Text('Retry')),
            ]),
          ));
        }
        final data = snapshot.data!;
        final stats = [
          _SummaryTile('Customers', data.customers, Icons.people_outline, 'Customers'),
          _SummaryTile('Vehicles', data.vehicles, Icons.directions_car_outlined, 'Vehicles'),
          _SummaryTile('Parts', data.parts, Icons.build_outlined, 'Parts Catalogue'),
          _SummaryTile('Workshop jobs', data.jobCards, Icons.car_repair_outlined, 'Job Cards'),
        ];
        return LayoutBuilder(builder: (context, constraints) {
          final compact = constraints.maxWidth < 620;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 100),
            children: [
              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Overview', style: Theme.of(context).textTheme.headlineMedium),
                  Text(widget.organisationName, style: Theme.of(context).textTheme.bodySmall),
                ])),
                IconButton(tooltip: 'Refresh overview', onPressed: _refresh, icon: const Icon(Icons.refresh)),
              ]),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: compact ? 2 : 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: compact ? 1.9 : 2.15,
                children: stats.map((item) => Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => widget.onOpen(item.destination),
                    child: Padding(
                      padding: const EdgeInsets.all(11),
                      child: Row(children: [
                        Icon(item.icon, size: 22, color: Theme.of(context).colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(item.value.toString(), style: Theme.of(context).textTheme.titleLarge),
                          Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                        ])),
                      ]),
                    ),
                  ),
                )).toList(),
              ),
              const SizedBox(height: 10),
              _DashboardChart(title: 'Sales · last 7 days', values: data.sales, labels: _weekLabels(), suffix: ''),
              const SizedBox(height: 8),
              _DashboardChart(title: 'Cash flow · received vs paid', values: List.generate(7, (i) => data.cashIn[i] - data.cashOut[i]), labels: _weekLabels(), suffix: ''),
              const SizedBox(height: 8),
              _JobStatusCard(statuses: data.jobStatuses),
              const SizedBox(height: 12),
              Text('Quick actions', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _Action('New quotation', Icons.request_quote_outlined, () => widget.onOpen('Quotations')),
                _Action('Open job card', Icons.car_repair_outlined, () => widget.onOpen('Job Cards')),
                _Action('Find a spare part', Icons.search, () => widget.onOpen('Parts Catalogue')),
                _Action('Register vehicle', Icons.add_road, () => widget.onOpen('Vehicles')),
              ]),
            ],
          );
        });
      },
    ),
  );

  List<String> _weekLabels() {
    final today = DateTime.now();
    return List.generate(7, (i) {
      final d = today.subtract(Duration(days: 6 - i));
      return const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][d.weekday - 1];
    });
  }
}

class _DashboardChart extends StatelessWidget {
  const _DashboardChart({required this.title, required this.values, required this.labels, this.suffix = ''});
  final String title;
  final List<double> values;
  final List<String> labels;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final maxValue = values.fold<double>(0, (m, v) => v.abs() > m ? v.abs() : m);
    final color = Theme.of(context).colorScheme.primary;
    return Card(child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        SizedBox(height: 48, child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: List.generate(values.length, (i) {
            final height = maxValue == 0 ? 3.0 : (values[i].abs() / maxValue * 36).clamp(3.0, 36.0).toDouble();
            return Expanded(child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Container(height: height, decoration: BoxDecoration(color: color.withValues(alpha: values[i] < 0 ? .42 : .85), borderRadius: BorderRadius.circular(4))),
                const SizedBox(height: 3),
                Text(labels[i], style: Theme.of(context).textTheme.labelSmall),
              ]),
            ));
          }),
        )),
      ]),
    ));
  }
}

class _JobStatusCard extends StatelessWidget {
  const _JobStatusCard({required this.statuses});
  final Map<String, int> statuses;

  @override
  Widget build(BuildContext context) {
    final total = statuses.values.fold<int>(0, (sum, value) => sum + value);
    final entries = statuses.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Card(child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Job card status', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        if (total == 0) const Text('No job cards yet', style: TextStyle(fontSize: 12)),
        ...entries.take(4).map((entry) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(entry.key.replaceAll('_', ' '), style: Theme.of(context).textTheme.bodySmall)),
            Text('${entry.value}', style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(width: 8),
            SizedBox(width: 70, child: LinearProgressIndicator(value: total == 0 ? 0 : entry.value / total, minHeight: 5)),
          ]),
        )),
      ]),
    ));
  }
}

class AutomotiveVehiclesPage extends StatefulWidget {
  const AutomotiveVehiclesPage({
    super.key,
    required this.organisationId,
    required this.permissions,
  });

  final String organisationId;
  final Set<String> permissions;

  @override
  State<AutomotiveVehiclesPage> createState() => _AutomotiveVehiclesPageState();
}

class _AutomotiveVehiclesPageState extends State<AutomotiveVehiclesPage> {
  final _search = TextEditingController();
  late Future<_VehicleData> _data;
  bool _busy = false;
  bool _includeInactive = false;

  bool get _canWrite => widget.permissions.contains('sales.write');

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<_VehicleData> _load() async {
    final db = Supabase.instance.client;
    final results = await Future.wait<dynamic>([
      db.from('customer_vehicles')
          .select('id,customer_id,registration_number,make,model,model_year,vin,engine_number,notes,is_active,created_at')
          .eq('organization_id', widget.organisationId)
          .order('registration_number'),
      db.from('customers')
          .select('id,name,customer_code,is_active')
          .eq('organization_id', widget.organisationId)
          .order('name'),
    ]);
    return _VehicleData(
      vehicles: List<Map<String, dynamic>>.from(results[0]),
      customers: List<Map<String, dynamic>>.from(results[1]),
    );
  }

  Future<void> _refresh() async {
    setState(() => _data = _load());
    await _data;
  }

  Future<void> _edit(_VehicleData data, {Map<String, dynamic>? vehicle}) async {
    if (!_canWrite || _busy) return;
    final activeCustomers = data.customers.where((c) => c['is_active'] == true).toList();
    if (vehicle == null && activeCustomers.isEmpty) {
      _message('Add an active customer before registering a vehicle.');
      return;
    }
    final registration = TextEditingController(text: vehicle?['registration_number'] as String? ?? '');
    final make = TextEditingController(text: vehicle?['make'] as String? ?? '');
    final model = TextEditingController(text: vehicle?['model'] as String? ?? '');
    final year = TextEditingController(text: vehicle?['model_year']?.toString() ?? '');
    final vin = TextEditingController(text: vehicle?['vin'] as String? ?? '');
    final engine = TextEditingController(text: vehicle?['engine_number'] as String? ?? '');
    final notes = TextEditingController(text: vehicle?['notes'] as String? ?? '');
    final form = GlobalKey<FormState>();
    String customerId = vehicle?['customer_id'] as String? ?? activeCustomers.first['id'] as String;
    final availableCustomers = data.customers.where((c) =>
        c['is_active'] == true || c['id'] == customerId).toList();
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(vehicle == null ? 'Register customer vehicle' : 'Edit vehicle'),
        content: SizedBox(width: 520, child: Form(
          key: form,
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              value: customerId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Customer'),
              items: availableCustomers.map((c) => DropdownMenuItem<String>(
                value: c['id'] as String,
                child: Text(c['name'] as String? ?? 'Customer', overflow: TextOverflow.ellipsis),
              )).toList(),
              onChanged: (value) => customerId = value ?? customerId,
            ),
            const SizedBox(height: 10),
            TextFormField(controller: registration, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Registration number *'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(controller: make, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Make *'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(controller: model, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Model *'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(controller: year, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Model year'), validator: (v) {
              if ((v ?? '').trim().isEmpty) return null;
              final n = int.tryParse(v!.trim());
              return n == null || n < 1900 || n > 2200 ? 'Enter a valid year' : null;
            }),
            const SizedBox(height: 10),
            TextFormField(controller: vin, decoration: const InputDecoration(labelText: 'VIN / chassis number')),
            const SizedBox(height: 10),
            TextFormField(controller: engine, decoration: const InputDecoration(labelText: 'Engine number')),
            const SizedBox(height: 10),
            TextFormField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes')),
          ])),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(ctx, {
                'customer_id': customerId,
                'registration_number': registration.text.trim().toUpperCase(),
                'make': make.text.trim(),
                'model': model.text.trim(),
                'model_year': year.text.trim().isEmpty ? null : int.parse(year.text.trim()),
                'vin': _clean(vin.text),
                'engine_number': _clean(engine.text),
                'notes': _clean(notes.text),
              });
            }
          }, child: const Text('Save vehicle')),
        ],
      ),
    );
    for (final c in [registration, make, model, year, vin, engine, notes]) { c.dispose(); }
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final db = Supabase.instance.client;
      if (vehicle == null) {
        values.addAll({
          'organization_id': widget.organisationId,
          'created_by': db.auth.currentUser?.id,
        });
        await db.from('customer_vehicles').insert(values);
      } else {
        values.addAll({
          'updated_by': db.auth.currentUser?.id,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
        await db.from('customer_vehicles').update(values)
            .eq('organization_id', widget.organisationId)
            .eq('id', vehicle['id'] as String);
      }
      await _refresh();
      _message(vehicle == null ? 'Vehicle registered.' : 'Vehicle updated.');
    } catch (error) {
      _message('Could not save vehicle: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setActive(Map<String, dynamic> vehicle, bool active) async {
    if (!_canWrite || _busy) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('customer_vehicles').update({
        'is_active': active,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('organization_id', widget.organisationId).eq('id', vehicle['id'] as String);
      await _refresh();
      _message(active ? 'Vehicle reactivated.' : 'Vehicle deactivated.');
    } catch (error) {
      _message('Could not update vehicle: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
    Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Customer vehicles', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            const Text('Keep each vehicle connected to its customer and service history.'),
          ])),
          if (_canWrite) FilledButton.icon(
            onPressed: _busy ? null : () async {
              try {
                final data = await _data;
                await _edit(data);
              } catch (error) {
                _message('Vehicle registration is unavailable: ${friendlyErrorMessage(error)}');
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('Register vehicle'),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(children: [
          Expanded(child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search registration, make, model or customer'),
          )),
          const SizedBox(width: 8),
          FilterChip(label: const Text('Include inactive'), selected: _includeInactive, onSelected: (v) => setState(() => _includeInactive = v)),
        ]),
      ),
      const SizedBox(height: 8),
      Expanded(child: FutureBuilder<_VehicleData>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return _EmptyPanel(
            title: 'Vehicle records are not available',
            message: 'The Phase 1 vehicle database migration must be applied before this page can load. ${friendlyErrorMessage(snapshot.error!)}',
            action: TextButton(onPressed: _refresh, child: const Text('Retry')),
          );
          final data = snapshot.data!;
          final customers = {for (final c in data.customers) c['id']: c};
          final term = _search.text.trim().toLowerCase();
          final vehicles = data.vehicles.where((v) {
            if (!_includeInactive && v['is_active'] != true) return false;
            final customer = customers[v['customer_id']];
            final haystack = [v['registration_number'], v['make'], v['model'], v['vin'], customer?['name']]
                .where((x) => x != null).join(' ').toLowerCase();
            return term.isEmpty || haystack.contains(term);
          }).toList();
          if (vehicles.isEmpty) return _EmptyPanel(title: 'No vehicles found', message: term.isEmpty ? 'Register the first customer vehicle to build a service history.' : 'Try another registration, make, model or customer.');
          return RefreshIndicator(onRefresh: _refresh, child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            itemCount: vehicles.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final v = vehicles[index];
              final customer = customers[v['customer_id']];
              final year = v['model_year']?.toString();
              final active = v['is_active'] == true;
              return Card(child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.directions_car_outlined)),
                title: Text('${v['registration_number']} · ${v['make']} ${v['model']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text([
                  if (year != null && year != 'null') year,
                  customer?['name'] as String? ?? 'Customer',
                  if ((v['vin'] as String? ?? '').isNotEmpty) 'VIN ${v['vin']}',
                  if (!active) 'Inactive',
                ].join(' · ')),
                trailing: _canWrite ? PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'edit') _edit(data, vehicle: v);
                    if (value == 'status') _setActive(v, !active);
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'status', child: Text(active ? 'Deactivate' : 'Reactivate')),
                  ],
                ) : null,
              ));
            },
          ));
        },
      )),
    ]),
    if (_busy) const Positioned.fill(child: ColoredBox(color: Color(0x22000000), child: Center(child: CircularProgressIndicator()))),
  ]);
}

class AutomotivePartsCataloguePage extends StatefulWidget {
  const AutomotivePartsCataloguePage({
    super.key,
    required this.organisationId,
    required this.currencyCode,
    required this.permissions,
    required this.onManageProducts,
  });

  final String organisationId;
  final String currencyCode;
  final Set<String> permissions;
  final VoidCallback onManageProducts;

  @override
  State<AutomotivePartsCataloguePage> createState() => _AutomotivePartsCataloguePageState();
}

class _AutomotivePartsCataloguePageState extends State<AutomotivePartsCataloguePage> {
  final _search = TextEditingController();
  late Future<_PartsData> _data;
  bool _busy = false;

  bool get _canWrite => widget.permissions.contains('inventory.write');

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<_PartsData> _load() async {
    final db = Supabase.instance.client;
    final products = await db.from('products')
        .select('id,sku,barcode,name,description,product_type,cost_price,selling_price,track_stock,is_active,category_id')
        .eq('organization_id', widget.organisationId)
        .eq('is_active', true)
        .order('name');
    try {
      final fitments = await db.from('product_vehicle_fitments')
          .select('id,product_id,make,model,year_from,year_to,engine,notes')
          .eq('organization_id', widget.organisationId)
          .order('make');
      return _PartsData(
        products: List<Map<String, dynamic>>.from(products),
        fitments: List<Map<String, dynamic>>.from(fitments),
        fitmentsAvailable: true,
      );
    } catch (_) {
      return _PartsData(
        products: List<Map<String, dynamic>>.from(products),
        fitments: const [],
        fitmentsAvailable: false,
      );
    }
  }

  Future<void> _refresh() async {
    setState(() => _data = _load());
    await _data;
  }

  Future<void> _addFitment(Map<String, dynamic> product) async {
    if (!_canWrite || _busy) return;
    final make = TextEditingController();
    final model = TextEditingController();
    final from = TextEditingController();
    final to = TextEditingController();
    final engine = TextEditingController();
    final notes = TextEditingController();
    final form = GlobalKey<FormState>();
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add vehicle compatibility · ${product['name']}'),
        content: SizedBox(width: 480, child: Form(
          key: form,
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(controller: make, decoration: const InputDecoration(labelText: 'Vehicle make *'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(controller: model, decoration: const InputDecoration(labelText: 'Vehicle model *'), validator: _required),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextFormField(controller: from, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Year from'))),
              const SizedBox(width: 10),
              Expanded(child: TextFormField(controller: to, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Year to'))),
            ]),
            const SizedBox(height: 10),
            TextFormField(controller: engine, decoration: const InputDecoration(labelText: 'Engine / variant')),
            const SizedBox(height: 10),
            TextFormField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Fitment notes')),
          ])),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            final a = int.tryParse(from.text.trim());
            final b = int.tryParse(to.text.trim());
            if (!form.currentState!.validate()) return;
            if (from.text.trim().isNotEmpty && (a == null || a < 1900 || a > 2200)) return;
            if (to.text.trim().isNotEmpty && (b == null || b < 1900 || b > 2200)) return;
            if (a != null && b != null && b < a) return;
            Navigator.pop(ctx, {
              'make': make.text.trim(),
              'model': model.text.trim(),
              'year_from': from.text.trim(),
              'year_to': to.text.trim(),
              'engine': engine.text.trim(),
              'notes': notes.text.trim(),
            });
          }, child: const Text('Save fitment')),
        ],
      ),
    );
    for (final c in [make, model, from, to, engine, notes]) { c.dispose(); }
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('product_vehicle_fitments').insert({
        'organization_id': widget.organisationId,
        'product_id': product['id'],
        'make': values['make'],
        'model': values['model'],
        'year_from': values['year_from']!.isEmpty ? null : int.parse(values['year_from']!),
        'year_to': values['year_to']!.isEmpty ? null : int.parse(values['year_to']!),
        'engine': _clean(values['engine']),
        'notes': _clean(values['notes']),
        'created_by': Supabase.instance.client.auth.currentUser?.id,
      });
      await _refresh();
      _message('Vehicle compatibility added.');
    } catch (error) {
      _message('Could not add fitment: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeFitment(Map<String, dynamic> fitment) async {
    if (!_canWrite || _busy) return;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Remove vehicle compatibility?'),
      content: const Text('This only removes the compatibility record. It does not delete the part.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
      ],
    ));
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('product_vehicle_fitments').delete()
          .eq('organization_id', widget.organisationId).eq('id', fitment['id'] as String);
      await _refresh();
      _message('Compatibility removed.');
    } catch (error) {
      _message('Could not remove fitment: ${friendlyErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
    Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Parts catalogue', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            const Text('Search spare parts and check the vehicles they fit.'),
          ])),
          OutlinedButton.icon(onPressed: widget.onManageProducts, icon: const Icon(Icons.tune), label: const Text('Manage parts')),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search part name, SKU, barcode, make or model'),
        ),
      ),
      const SizedBox(height: 8),
      Expanded(child: FutureBuilder<_PartsData>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return _EmptyPanel(
            title: 'Parts catalogue is not available',
            message: 'The Phase 1 vehicle-fitment migration must be applied before compatibility search can be used. ${friendlyErrorMessage(snapshot.error!)}',
            action: TextButton(onPressed: _refresh, child: const Text('Retry')),
          );
          final data = snapshot.data!;
          final term = _search.text.trim().toLowerCase();
          final visible = data.products.where((p) {
            final fits = data.fitments.where((f) => f['product_id'] == p['id']).toList();
            final haystack = [
              p['name'], p['sku'], p['barcode'], p['description'],
              ...fits.expand((f) => [f['make'], f['model'], f['engine']]),
            ].where((v) => v != null).join(' ').toLowerCase();
            return term.isEmpty || haystack.contains(term);
          }).toList();
          if (visible.isEmpty) return _EmptyPanel(title: 'No matching parts', message: term.isEmpty ? 'Add products to your stock catalogue first.' : 'Try a part number, barcode, vehicle make or model.');
          return RefreshIndicator(onRefresh: _refresh, child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            itemCount: visible.length + (data.fitmentsAvailable ? 0 : 1),
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              if (!data.fitmentsAvailable && index == 0) {
                return const Card(child: ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('Vehicle compatibility setup pending'),
                  subtitle: Text('Parts search is available. Apply the Phase 1 database migration to enable vehicle fitment records.'),
                ));
              }
              final p = visible[index - (data.fitmentsAvailable ? 0 : 1)];
              final fits = data.fitments.where((f) => f['product_id'] == p['id']).toList();
              return Card(child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const CircleAvatar(child: Icon(Icons.build_outlined)),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p['name'] as String? ?? 'Part', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 3),
                      Text('SKU ${p['sku']} · ${p['product_type']} · ${widget.currencyCode} ${_amount(p['selling_price']).toStringAsFixed(2)}'),
                      if ((p['barcode'] as String? ?? '').isNotEmpty) Text('Barcode ${p['barcode']}', style: Theme.of(context).textTheme.bodySmall),
                    ])),
                    if (_canWrite && data.fitmentsAvailable) IconButton(tooltip: 'Add vehicle compatibility', onPressed: _busy ? null : () => _addFitment(p), icon: const Icon(Icons.add_link)),
                  ]),
                  const SizedBox(height: 10),
                  if (fits.isEmpty)
                    Text('No vehicle compatibility recorded', style: Theme.of(context).textTheme.bodySmall)
                  else
                    Wrap(spacing: 6, runSpacing: 6, children: fits.map((f) => InputChip(
                      label: Text('${f['make']} ${f['model']} ${f['year_from'] ?? ''}${f['year_to'] == null ? '' : '–${f['year_to']}'}'.trim()),
                      onDeleted: _canWrite && !_busy ? () => _removeFitment(f) : null,
                    )).toList()),
                ]),
              ));
            },
          ));
        },
      )),
    ]),
    if (_busy) const Positioned.fill(child: ColoredBox(color: Color(0x22000000), child: Center(child: CircularProgressIndicator()))),
  ]);
}

class _AutomotiveSummary {
  const _AutomotiveSummary({required this.customers, required this.parts, required this.vehicles, required this.stockBalances, required this.jobCards, required this.sales, required this.cashIn, required this.cashOut, required this.jobStatuses});
  final int customers;
  final int parts;
  final int vehicles;
  final int stockBalances;
  final int jobCards;
  final List<double> sales;
  final List<double> cashIn;
  final List<double> cashOut;
  final Map<String, int> jobStatuses;
}

class _SummaryTile {
  const _SummaryTile(this.label, this.value, this.icon, this.destination);
  final String label;
  final int value;
  final IconData icon;
  final String destination;
}

class _Action extends StatelessWidget {
  const _Action(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(onPressed: onTap, icon: Icon(icon), label: Text(label));
}

class _VehicleData {
  const _VehicleData({required this.vehicles, required this.customers});
  final List<Map<String, dynamic>> vehicles;
  final List<Map<String, dynamic>> customers;
}

class _PartsData {
  const _PartsData({required this.products, required this.fitments, required this.fitmentsAvailable});
  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> fitments;
  final bool fitmentsAvailable;
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.title, required this.message, this.action});
  final String title;
  final String message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(28),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.directions_car_filled_outlined, size: 42, color: Theme.of(context).colorScheme.onSurfaceVariant),
      const SizedBox(height: 12),
      Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
      const SizedBox(height: 6),
      Text(message, textAlign: TextAlign.center),
      if (action != null) ...[const SizedBox(height: 12), action!],
    ]),
  ));
}

String? _required(String? value) => value == null || value.trim().isEmpty ? 'This field is required' : null;
String? _clean(String? value) => value == null || value.trim().isEmpty ? null : value.trim();
double _amount(dynamic value) => value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
