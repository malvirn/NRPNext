import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/friendly_error.dart';
import '../../../core/widgets/bizflo_states.dart';
import '../domain/member_access_rules.dart';

class UserManagementPage extends StatefulWidget {
  const UserManagementPage({
    super.key,
    required this.organizationId,
    required this.organizationName,
    required this.permissions,
  });

  final String organizationId;
  final String organizationName;
  final Set<String> permissions;

  @override
  State<UserManagementPage> createState() => _UserManagementPageState();
}

class _UserManagementPageState extends State<UserManagementPage> {
  SupabaseClient get _client => Supabase.instance.client;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _members = [];
  List<Map<String, dynamic>> _roles = [];
  List<Map<String, dynamic>> _accessLevels = [];
  Set<String> _actorPermissions = {};

  bool get _canManage => widget.permissions.contains('members.manage');

  @override
  void initState() {
    super.initState();
    if (_canManage) _load();
  }

  Map<String, dynamic> _map(Object? value) =>
      Map<String, dynamic>.from(value as Map);

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final response = await _client.functions.invoke(
        'manage-org-users',
        body: {
          'action': 'list',
          'organization_id': widget.organizationId,
        },
      );
      if (response.status < 200 || response.status >= 300) {
        throw StateError('Could not load organisation members.');
      }
      final data = _map(response.data);
      if (!mounted) return;
      setState(() {
        _members = (data['members'] as List? ?? [])
            .map((item) => _map(item)).toList();
        _roles = (data['roles'] as List? ?? [])
            .map((item) => _map(item)).toList();
        _accessLevels = (data['permissions'] as List? ?? [])
            .map((item) => _map(item)).toList();
        _actorPermissions = (data['actor_permissions'] as List? ?? [])
            .whereType<String>().toSet();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _canManage
            ? 'Could not load users and access. Check your connection and try again.'
            : 'You do not have permission to view organisation user management.';
        _loading = false;
      });
    }
  }

  String _friendlyFunctionError(Object error, String fallback) {
    if (error is StateError) return error.message;
    final details = error.toString().toLowerCase();
    if (details.contains('resend limit') || details.contains('429')) {
      return 'This invitation has reached its resend limit. Try again in an hour.';
    }
    if (details.contains('last organisation owner')) {
      return 'The last organisation owner cannot be removed or deactivated.';
    }
    if (details.contains('you cannot grant access')) {
      return 'You cannot grant access levels that you do not have yourself.';
    }
    if (details.contains('only an owner')) {
      return 'Only an organisation owner can change another owner access.';
    }
    if (details.contains('deactivated')) {
      return 'This member is deactivated. Edit their access to reactivate them first.';
    }
    if (details.contains('could not be emailed') || details.contains('email delivery')) {
      return 'The email could not be sent. Check the email service and try again.';
    }
    if (details.contains('socket') || details.contains('network') || details.contains('connection')) {
      return 'Connection problem. Check your internet and try again.';
    }
    if (details.contains('permission') || details.contains('403')) {
      return 'You do not have permission to perform this action.';
    }
    return fallback;
  }

  Future<Map<String, dynamic>> _invoke(
    Map<String, dynamic> body,
    String fallback,
  ) async {
    try {
      final response = await _client.functions.invoke(
        'manage-org-users',
        body: {
          ...body,
          'organization_id': widget.organizationId,
          'organization_name': widget.organizationName,
        },
      );
      if (response.status < 200 || response.status >= 300) {
        final payload = response.data is Map ? _map(response.data) : {};
        throw StateError(payload['error'] as String? ?? fallback);
      }
      return response.data is Map ? _map(response.data) : {};
    } catch (error) {
      throw StateError(_friendlyFunctionError(error, fallback));
    }
  }

  Future<void> _openEditor({Map<String, dynamic>? member}) async {
    if (!_canManage || _busy) return;
    final name = TextEditingController(
      text: member?['display_name'] as String? ?? '',
    );
    final email = TextEditingController(
      text: member?['email'] as String? ?? '',
    );
    final formKey = GlobalKey<FormState>();

    final assignableRoles = _roles.where((role) {
      final codes = (role['permission_codes'] as List? ?? []).whereType<String>();
      return canGrantPermissions(actorPermissions: _actorPermissions, requestedPermissions: codes);
    }).toList();

    if (assignableRoles.isEmpty) {
      name.dispose();
      email.dispose();
      _message('No roles are available within your current access level.', error: true);
      return;
    }

    final memberRoleIds = (member?['role_ids'] as List? ?? []).whereType<String>();
    Map<String, dynamic>? existingRole;
    for (final role in assignableRoles) {
      if (memberRoleIds.contains(role['id'])) {
        existingRole = role;
        break;
      }
    }
    String selectedRoleId = (existingRole?['id'] ??
        assignableRoles.firstWhere(
          (role) => role['code'] == 'staff',
          orElse: () => assignableRoles.first,
        )['id']) as String;
    Set<String> selectedCodes = ((existingRole ??
                assignableRoles.firstWhere((role) => role['id'] == selectedRoleId))
            ['permission_codes'] as List? ?? [])
        .whereType<String>().toSet();

    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final selectedRole = assignableRoles.firstWhere(
            (role) => role['id'] == selectedRoleId,
          );
          return AlertDialog(
            insetPadding: MediaQuery.sizeOf(context).width < 600
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            scrollable: true,
            title: Text(member == null ? 'Add organisation user' : 'Edit user access'),
            content: SizedBox(
              width: 520,
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: name,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Full name'),
                      validator: (value) => value == null || value.trim().length < 2
                          ? 'Enter at least 2 characters'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: email,
                      enabled: member == null,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email address'),
                      validator: (value) => value == null ||
                              !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim())
                          ? 'Enter a valid email address'
                          : null,
                    ),
                    const SizedBox(height: 18),
                    Text('Role', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: selectedRoleId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Base role'),
                      items: [
                        for (final role in assignableRoles)
                          DropdownMenuItem<String>(
                            value: role['id'] as String,
                            child: Text(role['name'] as String? ?? role['code'] as String),
                          ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setDialogState(() {
                          selectedRoleId = value;
                          final role = assignableRoles.firstWhere((item) => item['id'] == value);
                          selectedCodes = (role['permission_codes'] as List? ?? [])
                              .whereType<String>().toSet();
                        });
                      },
                    ),
                    const SizedBox(height: 18),
                    Text('Access levels', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      'You can only grant access levels that are already available to you.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 300),
                      decoration: BoxDecoration(
                        border: Border.all(color: Theme.of(context).dividerColor),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final permission in _accessLevels)
                            CheckboxListTile(
                              dense: true,
                              value: selectedCodes.contains(permission['code']),
                              title: Text(permission['name'] as String? ?? permission['code'] as String),
                              subtitle: Text(permission['code'] as String),
                              onChanged: !_actorPermissions.contains(permission['code'])
                                  ? null
                                  : (checked) => setDialogState(() {
                                        if (checked == true) {
                                          selectedCodes.add(permission['code'] as String);
                                        } else {
                                          selectedCodes.remove(permission['code'] as String);
                                        }
                                      }),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Selected role: ${selectedRole['name']}. Custom access is saved as an organisation role.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: selectedCodes.isEmpty
                    ? null
                    : () {
                        if (!formKey.currentState!.validate()) return;
                        Navigator.pop(dialogContext, {
                          'full_name': name.text.trim(),
                          'email': email.text.trim(),
                          'role_id': selectedRoleId,
                          'permission_codes': selectedCodes.toList()..sort(),
                        });
                      },
                child: Text(member == null ? 'Send invitation' : 'Save changes'),
              ),
            ],
          );
        },
      ),
    );

    name.dispose();
    email.dispose();
    if (values == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await _invoke({
        'action': member == null ? 'create' : 'update',
        if (member != null) 'user_id': member['user_id'],
        ...values,
      }, 'Could not save this user. Check your access and try again.');
      _message(member == null
          ? 'User added. Invitation email sent.'
          : 'User access updated.');
      await _load();
    } catch (error) {
      _message(friendlyErrorMessage(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend(Map<String, dynamic> member) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await _invoke({
        'action': 'resend',
        'user_id': member['user_id'],
      }, 'Could not resend the invitation.');
      _message(result['message'] as String? ?? 'Invitation email sent.');
      await _load();
    } catch (error) {
      _message(friendlyErrorMessage(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deactivate(Map<String, dynamic> member) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        insetPadding: MediaQuery.sizeOf(context).width < 600
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        title: const Text('Deactivate user?'),
        content: Text(
          'This removes ${member['display_name'] ?? member['email']} from active access to ${widget.organizationName}. Their account and data are retained.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Deactivate')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _invoke({
        'action': 'deactivate',
        'user_id': member['user_id'],
      }, 'Could not deactivate this user.');
      _message('User deactivated.');
      await _load();
    } catch (error) {
      _message(friendlyErrorMessage(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_canManage) {
      return const BizFloEmptyState(
        title: 'Access restricted',
        message: 'You need the members.manage permission to manage users in this organisation.',
        icon: Icons.lock_outline,
      );
    }
    if (_loading) return const BizFloLoadingState(rows: 5);
    if (_error != null) {
      return BizFloErrorState(message: _error!, onRetry: _load);
    }

    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Users & Access', style: Theme.of(context).textTheme.headlineMedium),
                      const SizedBox(height: 4),
                      Text('${_members.length} organisation members'),
                    ],
                  ),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _openEditor(),
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Add user'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (_members.isEmpty)
                const BizFloEmptyState(
                  title: 'No users yet',
                  message: 'Add your team members and choose the access they need.',
                  icon: Icons.group_outlined,
                )
              else
                for (final member in _members)
                  Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                                child: Text(
                                  ((member['display_name'] as String? ?? member['email'] as String? ?? 'U')
                                      .trim().isEmpty
                                      ? 'U'
                                      : (member['display_name'] as String? ?? member['email'] as String? ?? 'U').trim()[0])
                                      .toUpperCase(),
                                  style: TextStyle(color: Theme.of(context).colorScheme.onPrimaryContainer),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(member['display_name'] as String? ?? 'Unnamed user',
                                        style: Theme.of(context).textTheme.titleMedium),
                                    const SizedBox(height: 2),
                                    Text(member['email'] as String? ?? '',
                                        style: Theme.of(context).textTheme.bodySmall),
                                  ],
                                ),
                              ),
                              _StatusBadge(status: member['status'] as String? ?? 'active'),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final role in (member['roles'] as List? ?? []))
                                Chip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(_map(role)['name'] as String? ?? 'Role'),
                                ),
                            ],
                          ),
                          const Divider(height: 22),
                          Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _busy || member['status'] == 'suspended' ? null : () => _resend(member),
                                icon: const Icon(Icons.mark_email_unread_outlined, size: 18),
                                label: const Text('Resend invite'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _busy ? null : () => _openEditor(member: member),
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: const Text('Edit access'),
                              ),
                              TextButton.icon(
                                onPressed: _busy || member['status'] == 'suspended'
                                    ? null
                                    : () => _deactivate(member),
                                icon: const Icon(Icons.person_off_outlined, size: 18),
                                label: const Text('Deactivate'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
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
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final active = status == 'active';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: active ? const Color(0xFFEAF7EF) : const Color(0xFFFFF4E5),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        active ? 'Active' : status == 'suspended' ? 'Deactivated' : 'Invited',
        style: TextStyle(
          color: active ? const Color(0xFF176B3A) : const Color(0xFF9A5B00),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
