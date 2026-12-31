import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/friendly_error.dart';

class StockPage extends StatefulWidget {
  const StockPage({
    super.key,
    required this.organisationId,
    required this.currencyCode,
    required this.permissions,
    required this.initialSection,
  });

  final String organisationId;
  final String currencyCode;
  final Set<String> permissions;
  final String initialSection;

  @override
  State<StockPage> createState() => _StockPageState();
}

class _StockPageState extends State<StockPage> {
  late Future<_StockData> _data;
  late String _section;
  final _search = TextEditingController();
  Timer? _searchTimer;
  String _query = '';
  bool _busy = false;

  bool get _canWrite => widget.permissions.contains('inventory.write');

  static const _sections = ['Products', 'Warehouses', 'Stock On Hand', 'Stock Movements'];

  @override
  void initState() {
    super.initState();
    _section = _sections.contains(widget.initialSection) ? widget.initialSection : 'Products';
    _data = _load();
    _search.addListener(_onSearch);
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch() {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = _search.text.trim().toLowerCase());
    });
  }

  Future<_StockData> _load() async {
    final client = Supabase.instance.client;
    final rows = await Future.wait<dynamic>([
      client.from('products')
          .select('id,sku,barcode,name,description,product_type,cost_price,selling_price,reorder_level,track_stock,is_active,unit_id,category_id')
          .eq('organization_id', widget.organisationId).order('name'),
      client.from('units_of_measure')
          .select('id,code,name,symbol,decimal_places,is_active')
          .eq('organization_id', widget.organisationId).eq('is_active', true).order('name'),
      client.from('product_categories')
          .select('id,code,name,is_active')
          .eq('organization_id', widget.organisationId).eq('is_active', true).order('name'),
      client.from('warehouses')
          .select('id,code,name,address,is_default,is_active')
          .eq('organization_id', widget.organisationId).order('name'),
      client.from('stock_balances')
          .select('id,product_id,warehouse_id,quantity_on_hand,quantity_reserved,average_cost')
          .eq('organization_id', widget.organisationId),
      client.from('stock_movements')
          .select('id,product_id,warehouse_id,movement_type,quantity_delta,unit_cost,notes,created_at')
          .eq('organization_id', widget.organisationId)
          .order('created_at', ascending: false).limit(100),
    ]);
    return _StockData(
      products: List<Map<String, dynamic>>.from(rows[0]),
      units: List<Map<String, dynamic>>.from(rows[1]),
      categories: List<Map<String, dynamic>>.from(rows[2]),
      warehouses: List<Map<String, dynamic>>.from(rows[3]),
      balances: List<Map<String, dynamic>>.from(rows[4]),
      movements: List<Map<String, dynamic>>.from(rows[5]),
    );
  }

  Future<void> _refresh() async {
    setState(() => _data = _load());
    await _data;
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  List<Map<String, dynamic>> _filteredProducts(_StockData data) {
    final products = data.products.where((p) {
      if (_query.isEmpty) return true;
      final haystack = [
        p['name'], p['sku'], p['barcode'], p['description'],
      ].where((v) => v != null).join(' ').toLowerCase();
      return haystack.contains(_query);
    }).toList();
    return products;
  }

  Future<void> _createUnit() async {
    if (!_canWrite) return;
    final code = TextEditingController();
    final name = TextEditingController();
    final symbol = TextEditingController();
    final decimals = TextEditingController(text: '2');
    final key = GlobalKey<FormState>();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add unit of measure'),
        content: Form(
          key: key,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(controller: code, decoration: const InputDecoration(labelText: 'Code'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Name'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(controller: symbol, decoration: const InputDecoration(labelText: 'Symbol (optional)')),
            const SizedBox(height: 10),
            TextFormField(controller: decimals, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Decimal places (0-6)'), validator: (v) {
              final n = int.tryParse(v ?? '');
              return n == null || n < 0 || n > 6 ? 'Enter a number from 0 to 6' : null;
            }),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (key.currentState!.validate()) {
              Navigator.pop(dialogContext, [code.text.trim(), name.text.trim(), symbol.text.trim(), decimals.text.trim()]);
            }
          }, child: const Text('Save unit')),
        ],
      ),
    );
    code.dispose(); name.dispose(); symbol.dispose(); decimals.dispose();
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('units_of_measure').insert({
        'organization_id': widget.organisationId,
        'code': values[0].toUpperCase(),
        'name': values[1],
        'symbol': values[2].isEmpty ? null : values[2],
        'decimal_places': int.parse(values[3]),
      });
      await _refresh();
      _message('Unit of measure added.');
    } catch (e) {
      _message(friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editProduct(_StockData data, {Map<String, dynamic>? product}) async {
    if (!_canWrite) return;
    if (data.units.isEmpty) {
      _message('Add a unit of measure before creating a product.');
      await _createUnit();
      return;
    }
    final sku = TextEditingController(text: product?['sku'] as String? ?? '');
    final name = TextEditingController(text: product?['name'] as String? ?? '');
    final barcode = TextEditingController(text: product?['barcode'] as String? ?? '');
    final description = TextEditingController(text: product?['description'] as String? ?? '');
    final cost = TextEditingController(text: (product?['cost_price'] ?? '0').toString());
    final price = TextEditingController(text: (product?['selling_price'] ?? '0').toString());
    final reorder = TextEditingController(text: (product?['reorder_level'] ?? '0').toString());
    String? unitId = product?['unit_id'] as String? ?? data.units.first['id'] as String;
    String? categoryId = product?['category_id'] as String?;
    String type = product?['product_type'] as String? ?? 'stock';
    final key = GlobalKey<FormState>();
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(product == null ? 'New product' : 'Edit product'),
        content: SizedBox(
          width: 520,
          child: Form(
            key: key,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextFormField(controller: sku, decoration: const InputDecoration(labelText: 'SKU'), validator: _required),
                const SizedBox(height: 10),
                TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Product name'), validator: _required),
                const SizedBox(height: 10),
                TextFormField(controller: barcode, decoration: const InputDecoration(labelText: 'Barcode (optional)')),
                const SizedBox(height: 10),
                TextFormField(controller: description, maxLines: 2, decoration: const InputDecoration(labelText: 'Description')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: unitId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Unit of measure'),
                  items: data.units.map((u) => DropdownMenuItem<String>(
                    value: u['id'] as String,
                    child: Text((u['name'] as String) + ' (' + (u['code'] as String) + ')'),
                  )).toList(),
                  onChanged: (v) => unitId = v,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: categoryId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Category (optional)'),
                  items: [
                    const DropdownMenuItem<String>(value: null, child: Text('No category')),
                    ...data.categories.map((cat) => DropdownMenuItem<String>(
                      value: cat['id'] as String,
                      child: Text(cat['name'] as String),
                    )),
                  ],
                  onChanged: (v) => categoryId = v,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: type,
                  decoration: const InputDecoration(labelText: 'Product type'),
                  items: const [
                    DropdownMenuItem(value: 'stock', child: Text('Stock item')),
                    DropdownMenuItem(value: 'service', child: Text('Service')),
                    DropdownMenuItem(value: 'non_stock', child: Text('Non-stock item')),
                  ],
                  onChanged: (v) => type = v ?? 'stock',
                ),
                const SizedBox(height: 10),
                TextFormField(controller: cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Cost price (' + widget.currencyCode + ')'), validator: _nonNegative),
                const SizedBox(height: 10),
                TextFormField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Selling price (' + widget.currencyCode + ')'), validator: _nonNegative),
                const SizedBox(height: 10),
                TextFormField(controller: reorder, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Reorder level'), validator: _nonNegative),
              ]),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (key.currentState!.validate() && unitId != null) {
              Navigator.pop(dialogContext, {
                'sku': sku.text.trim().toUpperCase(),
                'name': name.text.trim(),
                'barcode': barcode.text.trim().isEmpty ? null : barcode.text.trim(),
                'description': description.text.trim().isEmpty ? null : description.text.trim(),
                'unit_id': unitId,
                'category_id': categoryId,
                'product_type': type,
                'cost_price': double.parse(cost.text.trim()),
                'selling_price': double.parse(price.text.trim()),
                'reorder_level': double.parse(reorder.text.trim()),
                'track_stock': type == 'stock',
              });
            }
          }, child: const Text('Save product')),
        ],
      ),
    );
    sku.dispose(); name.dispose(); barcode.dispose(); description.dispose();
    cost.dispose(); price.dispose(); reorder.dispose();
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final client = Supabase.instance.client;
      if (product == null) {
        values['organization_id'] = widget.organisationId;
        values['created_by'] = client.auth.currentUser?.id;
        await client.from('products').insert(values);
      } else {
        values['updated_by'] = client.auth.currentUser?.id;
        values['updated_at'] = DateTime.now().toUtc().toIso8601String();
        await client.from('products').update(values)
            .eq('id', product['id'] as String).eq('organization_id', widget.organisationId);
      }
      await _refresh();
      _message(product == null ? 'Product created.' : 'Product updated.');
    } catch (e) {
      _message(friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deactivateProduct(Map<String, dynamic> product) async {
    if (!_canWrite) return;
    final confirmed = await _confirm('Deactivate product?', 'The product will no longer be available for new stock movements.');
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('products').update({
        'is_active': false,
        'updated_by': Supabase.instance.client.auth.currentUser?.id,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', product['id'] as String).eq('organization_id', widget.organisationId);
      await _refresh();
      _message('Product deactivated.');
    } catch (e) {
      _message(friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editWarehouse({Map<String, dynamic>? warehouse}) async {
    if (!_canWrite) return;
    final code = TextEditingController(text: warehouse?['code'] as String? ?? '');
    final name = TextEditingController(text: warehouse?['name'] as String? ?? '');
    final address = TextEditingController(text: warehouse?['address'] as String? ?? '');
    final key = GlobalKey<FormState>();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(warehouse == null ? 'New warehouse' : 'Edit warehouse'),
        content: Form(
          key: key,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(controller: code, decoration: const InputDecoration(labelText: 'Warehouse code'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Warehouse name'), validator: _required),
            const SizedBox(height: 10),
            TextFormField(controller: address, maxLines: 2, decoration: const InputDecoration(labelText: 'Address (optional)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (key.currentState!.validate()) Navigator.pop(dialogContext, [code.text.trim().toUpperCase(), name.text.trim(), address.text.trim()]);
          }, child: const Text('Save warehouse')),
        ],
      ),
    );
    code.dispose(); name.dispose(); address.dispose();
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final payload = {'code': values[0], 'name': values[1], 'address': values[2].isEmpty ? null : values[2]};
      final client = Supabase.instance.client;
      if (warehouse == null) {
        await client.from('warehouses').insert({'organization_id': widget.organisationId, ...payload});
      } else {
        await client.from('warehouses').update(payload)
            .eq('id', warehouse['id'] as String).eq('organization_id', widget.organisationId);
      }
      await _refresh();
      _message(warehouse == null ? 'Warehouse created.' : 'Warehouse updated.');
    } catch (e) {
      _message(friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deactivateWarehouse(Map<String, dynamic> warehouse) async {
    if (!_canWrite) return;
    final confirmed = await _confirm('Deactivate warehouse?', 'It will be hidden from new stock movements. Existing stock history is preserved.');
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('warehouses').update({'is_active': false, 'updated_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', warehouse['id'] as String).eq('organization_id', widget.organisationId);
      await _refresh();
      _message('Warehouse deactivated.');
    } catch (e) {
      _message(friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirm(String title, String message) => showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Confirm')),
      ],
    ),
  );

  Future<void> _recordOpeningStock(_StockData data) async {
    if (!_canWrite) return;
    final products = data.products.where((p) => p['is_active'] == true && p['track_stock'] == true).toList();
    final warehouses = data.warehouses.where((w) => w['is_active'] == true).toList();
    if (products.isEmpty || warehouses.isEmpty) {
      _message('Create an active stock product and warehouse before recording opening stock.');
      return;
    }
    String productId = products.first['id'] as String;
    String warehouseId = warehouses.first['id'] as String;
    final quantity = TextEditingController();
    final cost = TextEditingController(text: '0');
    final notes = TextEditingController();
    final key = GlobalKey<FormState>();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Record opening stock'),
        content: Form(
          key: key,
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              value: productId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Product'),
              items: products.map((p) => DropdownMenuItem<String>(
                value: p['id'] as String,
                child: Text((p['sku'] as String) + ' · ' + (p['name'] as String), overflow: TextOverflow.ellipsis),
              )).toList(),
              onChanged: (v) => productId = v ?? productId,
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: warehouseId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Warehouse'),
              items: warehouses.map((w) => DropdownMenuItem<String>(
                value: w['id'] as String,
                child: Text((w['code'] as String) + ' · ' + (w['name'] as String), overflow: TextOverflow.ellipsis),
              )).toList(),
              onChanged: (v) => warehouseId = v ?? warehouseId,
            ),
            const SizedBox(height: 10),
            TextFormField(controller: quantity, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Counted quantity'), validator: (v) {
              final n = double.tryParse((v ?? '').trim());
              return n == null || !n.isFinite || n <= 0 ? 'Quantity must be greater than zero' : null;
            }),
            const SizedBox(height: 10),
            TextFormField(controller: cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Unit cost (' + widget.currencyCode + ')'), validator: _nonNegative),
            const SizedBox(height: 10),
            TextFormField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ])),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (key.currentState!.validate()) {
              Navigator.pop(dialogContext, [productId, warehouseId, quantity.text.trim(), cost.text.trim(), notes.text.trim()]);
            }
          }, child: const Text('Record stock')),
        ],
      ),
    );
    quantity.dispose(); cost.dispose(); notes.dispose();
    if (values == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await Supabase.instance.client.rpc('apply_stock_movement', params: {
        'p_organization_id': widget.organisationId,
        'p_warehouse_id': values[1],
        'p_product_id': values[0],
        'p_movement_type': 'opening',
        'p_quantity': double.parse(values[2]),
        'p_idempotency_key': const Uuid().v4(),
        'p_unit_cost': double.parse(values[3]),
        'p_reference_type': 'opening_balance',
        'p_reference_id': null,
        'p_notes': values[4].isEmpty ? 'Opening stock count' : values[4],
      });
      await _refresh();
      final already = result is Map && result['already_applied'] == true;
      _message(already ? 'Opening stock was already recorded.' : 'Opening stock recorded.');
    } catch (e) {
      _message(friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_StockData>(
    future: _data,
    builder: (context, snapshot) {
      return Stack(children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_section, style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 4),
                Text('Products, warehouses and stock records for this organisation.', style: Theme.of(context).textTheme.bodyMedium),
              ])),
              if (_section == 'Products' && _canWrite && snapshot.hasData)
                FilledButton.icon(onPressed: _busy ? null : () => _editProduct(snapshot.data!), icon: const Icon(Icons.add), label: const Text('New product')),
              if (_section == 'Warehouses' && _canWrite)
                FilledButton.icon(onPressed: _busy ? null : () => _editWarehouse(), icon: const Icon(Icons.add), label: const Text('New warehouse')),
              if (_section == 'Stock On Hand' && _canWrite && snapshot.hasData)
                FilledButton.icon(onPressed: _busy ? null : () => _recordOpeningStock(snapshot.data!), icon: const Icon(Icons.add), label: const Text('Opening stock')),
            ]),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              for (final section in _sections)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(label: Text(section), selected: _section == section, onSelected: (_) => setState(() => _section = section)),
                ),
            ]),
          ),
          if (_section == 'Products')
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
              child: Row(children: [
                Expanded(child: TextField(controller: _search, decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search SKU, barcode or product'))),
                if (snapshot.hasData && snapshot.data!.units.isEmpty && _canWrite)
                  TextButton(onPressed: _createUnit, child: const Text('Add unit')),
              ]),
            ),
          const SizedBox(height: 4),
          Expanded(
            child: snapshot.connectionState != ConnectionState.done
                ? const Center(child: CircularProgressIndicator())
                : snapshot.hasError
                    ? _StockEmpty(icon: Icons.cloud_off_outlined, title: 'Stock data could not be loaded', message: friendlyErrorMessage(snapshot.error!), action: TextButton(onPressed: _refresh, child: const Text('Try again')))
                    : _sectionBody(snapshot.data!),
          ),
        ]),
        if (_busy) const Positioned.fill(child: ColoredBox(color: Color(0x22000000), child: Center(child: CircularProgressIndicator()))),
      ]);
    },
  );

  Widget _sectionBody(_StockData data) {
    if (_section == 'Products') {
      final products = _filteredProducts(data);
      if (products.isEmpty) return _StockEmpty(icon: Icons.inventory_2_outlined, title: 'No products found', message: _query.isEmpty ? 'Add the products your organisation actually sells or tracks.' : 'Try another SKU, barcode or product name.');
      final units = {for (final u in data.units) u['id']: u};
      return RefreshIndicator(onRefresh: _refresh, child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        itemCount: products.length,
        itemBuilder: (context, index) {
          final p = products[index];
          final unit = units[p['unit_id']];
          return Card(
            margin: const EdgeInsets.only(bottom: 9),
            child: ListTile(
              title: Text((p['name'] as String) + ' · ' + (p['sku'] as String), style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text((p['product_type'] as String) + ' · ' + (unit?['name'] as String? ?? 'Unit') + ' · Sell ' + widget.currencyCode + ' ' + _number(p['selling_price']).toStringAsFixed(2)),
              trailing: PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'edit') _editProduct(data, product: p);
                  if (value == 'deactivate') _deactivateProduct(p);
                },
                itemBuilder: (_) => [
                  if (_canWrite) const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (_canWrite && p['is_active'] == true) const PopupMenuItem(value: 'deactivate', child: Text('Deactivate')),
                ],
              ),
              leading: CircleAvatar(child: Icon(p['track_stock'] == true ? Icons.inventory_2_outlined : Icons.design_services_outlined)),
            ),
          );
        },
      ));
    }
    if (_section == 'Warehouses') {
      final warehouses = data.warehouses;
      if (warehouses.isEmpty) return _StockEmpty(icon: Icons.warehouse_outlined, title: 'No warehouses yet', message: 'Add a warehouse before recording opening stock.');
      return RefreshIndicator(onRefresh: _refresh, child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          for (final w in warehouses)
            Card(
              margin: const EdgeInsets.only(bottom: 9),
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.warehouse_outlined)),
                title: Text((w['name'] as String) + ' · ' + (w['code'] as String)),
                subtitle: Text((w['address'] as String? ?? 'No address') + (w['is_default'] == true ? ' · Default' : '') + (w['is_active'] == true ? '' : ' · Inactive')),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'edit') _editWarehouse(warehouse: w);
                    if (value == 'deactivate') _deactivateWarehouse(w);
                  },
                  itemBuilder: (_) => [
                    if (_canWrite) const PopupMenuItem(value: 'edit', child: Text('Edit')),
                    if (_canWrite && w['is_active'] == true) const PopupMenuItem(value: 'deactivate', child: Text('Deactivate')),
                  ],
                ),
              ),
            ),
        ],
      ));
    }
    if (_section == 'Stock On Hand') {
      final products = {for (final p in data.products) p['id']: p};
      final warehouses = {for (final w in data.warehouses) w['id']: w};
      if (data.balances.isEmpty) return _StockEmpty(icon: Icons.inventory_outlined, title: 'No stock balances yet', message: 'Record an opening count or receive stock through a purchase workflow.');
      return RefreshIndicator(onRefresh: _refresh, child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          for (final balance in data.balances)
            Card(
              margin: const EdgeInsets.only(bottom: 9),
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.inventory_2_outlined)),
                title: Text(() {
                  final p = products[balance['product_id']];
                  return p == null ? 'Product' : (p['name'] as String) + ' · ' + (p['sku'] as String);
                }()),
                subtitle: Text(() {
                  final w = warehouses[balance['warehouse_id']];
                  final onHand = _number(balance['quantity_on_hand']);
                  final reserved = _number(balance['quantity_reserved']);
                  return (w?['name'] as String? ?? 'Warehouse') + ' · On hand ' + onHand.toStringAsFixed(2) + ' · Reserved ' + reserved.toStringAsFixed(2) + ' · Available ' + (onHand - reserved).toStringAsFixed(2);
                }()),
                trailing: Text(widget.currencyCode + ' ' + _number(balance['average_cost']).toStringAsFixed(2)),
              ),
            ),
        ],
      ));
    }
    final products = {for (final p in data.products) p['id']: p};
    final warehouses = {for (final w in data.warehouses) w['id']: w};
    if (data.movements.isEmpty) return const _StockEmpty(icon: Icons.swap_vert, title: 'No stock movements yet', message: 'Receipts, sales and opening stock movements will be recorded here.');
    return RefreshIndicator(onRefresh: _refresh, child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        for (final movement in data.movements)
          Card(
            margin: const EdgeInsets.only(bottom: 9),
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.swap_vert)),
              title: Text(() {
                final p = products[movement['product_id']];
                return (movement['movement_type'] as String) + ' · ' + (p?['name'] as String? ?? 'Product');
              }()),
              subtitle: Text(() {
                final w = warehouses[movement['warehouse_id']];
                final note = movement['notes'] as String? ?? '';
                return (w?['name'] as String? ?? 'Warehouse') + ' · ' + (movement['created_at'] as String? ?? '') + (note.isEmpty ? '' : ' · ' + note);
              }()),
              trailing: Text((_number(movement['quantity_delta']) >= 0 ? '+' : '') + _number(movement['quantity_delta']).toStringAsFixed(2), style: TextStyle(fontWeight: FontWeight.w700, color: _number(movement['quantity_delta']) >= 0 ? const Color(0xFF16845B) : Theme.of(context).colorScheme.error)),
            ),
          ),
      ],
    ));
  }
}

class _StockData {
  const _StockData({required this.products, required this.units, required this.categories, required this.warehouses, required this.balances, required this.movements});
  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> units;
  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> warehouses;
  final List<Map<String, dynamic>> balances;
  final List<Map<String, dynamic>> movements;
}

class _StockEmpty extends StatelessWidget {
  const _StockEmpty({required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(28),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 40, color: Theme.of(context).colorScheme.onSurfaceVariant),
      const SizedBox(height: 12),
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
      if (action != null) ...[const SizedBox(height: 12), action!],
    ]),
  ));
}

String? _required(String? value) => value == null || value.trim().isEmpty ? 'This field is required' : null;

String? _nonNegative(String? value) {
  final number = double.tryParse((value ?? '').trim());
  return number == null || !number.isFinite || number < 0 ? 'Enter a valid non-negative amount' : null;
}

double _number(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? 0;
}
