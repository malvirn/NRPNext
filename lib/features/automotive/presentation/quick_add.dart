import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/friendly_error.dart';

typedef QuickAddResult = ({Map<String, dynamic>? customer, Map<String, dynamic>? vehicle});

/// Registers a customer (optionally with a vehicle), or a vehicle for
/// [customerId], without leaving the form that is open.
Future<QuickAddResult?> showQuickAdd(
  BuildContext context, {
  required String organisationId,
  String? customerId,
  bool withVehicle = false,
}) =>
    showDialog<QuickAddResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _QuickAddDialog(organisationId, customerId, withVehicle),
    );

class _QuickAddDialog extends StatefulWidget {
  const _QuickAddDialog(this.organisationId, this.customerId, this.withVehicle);
  final String organisationId;
  final String? customerId;
  final bool withVehicle;

  @override
  State<_QuickAddDialog> createState() => _QuickAddDialogState();
}

class _QuickAddDialogState extends State<_QuickAddDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _registration = TextEditingController();
  final _make = TextEditingController();
  final _model = TextEditingController();
  Map<String, dynamic>? _created;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _phone, _registration, _make, _model]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(TextEditingController controller, String label, {bool required = true}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextFormField(
          controller: controller,
          decoration: InputDecoration(labelText: required ? '$label *' : label),
          validator: (v) => required && (v ?? '').trim().isEmpty ? 'Required' : null,
        ),
      );

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final db = Supabase.instance.client;
      // Kept across retries so a failed vehicle save never duplicates the customer.
      if (widget.customerId == null && _created == null) {
        final code = 'CID-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';
        _created = await db.from('customers').insert({
          'organization_id': widget.organisationId,
          'customer_code': code,
          'name': _name.text.trim(),
          'phone': _phone.text.trim().isEmpty ? null : _phone.text.trim(),
          'created_by': db.auth.currentUser?.id,
        }).select('id,name,customer_code,is_active').single();
      }
      Map<String, dynamic>? vehicle;
      if (widget.withVehicle) {
        vehicle = await db.from('customer_vehicles').insert({
          'organization_id': widget.organisationId,
          'customer_id': widget.customerId ?? _created!['id'],
          'registration_number': _registration.text.trim().toUpperCase(),
          'make': _make.text.trim(),
          'model': _model.text.trim(),
          'created_by': db.auth.currentUser?.id,
        }).select('id,customer_id,registration_number,make,model,model_year,is_active').single();
      }
      if (mounted) Navigator.pop(context, (customer: _created, vehicle: vehicle));
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = friendlyErrorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.customerId == null ? 'New customer' : 'New vehicle'),
        content: SizedBox(
          width: 420,
          child: Form(
            key: _form,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (widget.customerId == null) ...[
                  _field(_name, 'Customer name'),
                  _field(_phone, 'Phone', required: false),
                ],
                if (widget.withVehicle) ...[
                  _field(_registration, 'Registration number'),
                  _field(_make, 'Vehicle make'),
                  _field(_model, 'Vehicle model'),
                ],
                if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ]),
            ),
          ),
        ),
        actions: [
          // Returns a customer that was saved even if its vehicle failed.
          TextButton(onPressed: _saving ? null : () => Navigator.pop(context, (customer: _created, vehicle: null)), child: const Text('Cancel')),
          FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
        ],
      );
}
