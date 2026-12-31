import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/widgets/bizflo_states.dart';

import '../../../core/friendly_error.dart';

import '../data/chart_of_accounts_repository.dart';

class ChartOfAccountsPage extends StatefulWidget {
  const ChartOfAccountsPage({
    super.key,
    required this.organisationId,
    required this.permissions,
  });

  final String organisationId;
  final Set<String> permissions;

  @override
  State<ChartOfAccountsPage> createState() => _ChartOfAccountsPageState();
}

class _ChartOfAccountsPageState extends State<ChartOfAccountsPage> {
  final _repository = ChartOfAccountsRepository();
  final _search = TextEditingController();
  Timer? _searchDebounce;
  String _searchQuery = '';
  late Future<_ChartData> _data;
  String _type = 'all';
  bool _showInactive = false;

  bool get _canManage => widget.permissions.contains('accounting.manage');

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _searchQuery = value.trim().toLowerCase());
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _search.clear();
    setState(() => _searchQuery = '');
  }

  void _reload() {
    _data = Future.wait([
      _repository.loadAccounts(widget.organisationId),
      _repository.loadGroups(widget.organisationId),
    ]).then((values) => _ChartData(values[0], values[1]));
  }

  Future<void> _refresh() async {
    setState(_reload);
    await _data;
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _openForm({
    Map<String, dynamic>? account,
    required List<Map<String, dynamic>> accounts,
    required List<Map<String, dynamic>> groups,
  }) async {
    final result = await showDialog<_AccountFormResult>(
      context: context,
      builder: (context) => _AccountFormDialog(
        account: account,
        accounts: accounts,
        groups: groups,
      ),
    );
    if (result == null) return;

    try {
      if (account == null) {
        await _repository.createAccount(
          organisationId: widget.organisationId,
          groupId: result.groupId,
          code: result.code,
          name: result.name,
          parentId: result.parentId,
          description: result.description,
          allowManualEntries: result.allowManualEntries,
        );
        _message('Account created.');
      } else {
        await _repository.updateAccount(
          accountId: account['id'] as String,
          organisationId: widget.organisationId,
          groupId: result.groupId,
          code: result.code,
          name: result.name,
          parentId: result.parentId,
          description: result.description,
          allowManualEntries: result.allowManualEntries,
          isActive: result.isActive,
        );
        _message('Account updated.');
      }
      if (mounted) setState(_reload);
    } catch (error) {
      _message('Could not save account: ${friendlyErrorMessage(error)}');
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_ChartData>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Could not load the chart of accounts.\n${friendlyErrorMessage(snapshot.error!)}'),
          ),
        );
      }

      final data = snapshot.data!;
      final query = _searchQuery;
      final visible = data.accounts.where((account) {
        final active = account['is_active'] == true;
        if (!_showInactive && !active) return false;
        if (_type != 'all' && account['account_type'] != _type) return false;
        if (query.isEmpty) return true;
        final group = account['account_groups'] as Map<String, dynamic>;
        return [
          account['code'],
          account['name'],
          account['description'],
          group['name'],
        ].whereType<Object>().any((value) =>
            value.toString().toLowerCase().contains(query));
      }).toList();

      final counts = <String, int>{};
      for (final account in visible) {
        final key = account['account_type'] as String;
        counts[key] = (counts[key] ?? 0) + 1;
      }

      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Chart of Accounts',
                          style: TextStyle(fontSize: 23, fontWeight: FontWeight.w600)),
                      SizedBox(height: 5),
                      Text('Manage the accounts used by your organisation.',
                          style: TextStyle(color: Color(0xFF667085))),
                    ],
                  ),
                ),
                if (_canManage)
                  FilledButton.icon(
                    onPressed: () => _openForm(
                      accounts: data.accounts,
                      groups: data.groups,
                    ),
                    icon: const Icon(Icons.add, size: 17),
                    label: const Text('New account'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF202020),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            _summary(data.accounts),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 310,
                  child: TextField(
                    controller: _search,
                    onChanged: _onSearchChanged,
                    decoration: InputDecoration(
                      hintText: 'Search code or account name',
                      prefixIcon: const Icon(Icons.search, size: 19),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () {
                                _clearSearch();
                              },
                              icon: const Icon(Icons.close, size: 17),
                            ),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: const BorderSide(color: Color(0xFFE7E7E7)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: const BorderSide(color: Color(0xFFE7E7E7)),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 180,
                  child: DropdownButtonFormField<String>(
                    value: _type,
                    decoration: const InputDecoration(
                      labelText: 'Account type',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All types')),
                      DropdownMenuItem(value: 'asset', child: Text('Assets')),
                      DropdownMenuItem(value: 'liability', child: Text('Liabilities')),
                      DropdownMenuItem(value: 'equity', child: Text('Equity')),
                      DropdownMenuItem(value: 'income', child: Text('Income')),
                      DropdownMenuItem(value: 'expense', child: Text('Expenses')),
                    ],
                    onChanged: (value) => setState(() => _type = value ?? 'all'),
                  ),
                ),
                FilterChip(
                  label: const Text('Show inactive'),
                  selected: _showInactive,
                  onSelected: (value) => setState(() => _showInactive = value),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (visible.isEmpty)
              _emptyState(query.isEmpty
                  ? 'No accounts match this filter.'
                  : 'No accounts match your search.')
            else
              ..._groupedAccounts(visible, data, accounts: data.accounts),
          ],
        ),
      );
    },
  );

  Widget _summary(List<Map<String, dynamic>> accounts) {
    final active = accounts.where((a) => a['is_active'] == true).length;
    final system = accounts.where((a) => a['is_system'] == true).length;
    return LayoutBuilder(builder: (context, constraints) {
      final width = (constraints.maxWidth - 24) / 3;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _SummaryCard(label: 'Total accounts', value: '${accounts.length}', width: width),
          _SummaryCard(label: 'Active accounts', value: '$active', width: width),
          _SummaryCard(label: 'System accounts', value: '$system', width: width),
        ],
      );
    });
  }

  List<Widget> _groupedAccounts(
    List<Map<String, dynamic>> visible,
    _ChartData data, {
    required List<Map<String, dynamic>> accounts,
  }) {
    final widgets = <Widget>[];
    for (final group in data.groups) {
      final groupAccounts = visible.where((account) {
        final accountGroup = account['account_groups'] as Map<String, dynamic>;
        return accountGroup['id'] == group['id'];
      }).toList();
      if (groupAccounts.isEmpty) continue;

      widgets.add(_AccountGroupCard(
        group: group,
        accounts: groupAccounts,
        allAccounts: accounts,
        canManage: _canManage,
        onEdit: (account) => _openForm(
          account: account,
          accounts: accounts,
          groups: data.groups,
        ),
      ));
    }
    return widgets;
  }

  Widget _emptyState(String message) => Container(
    padding: const EdgeInsets.all(32),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFE5EAF2)),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Center(
      child: Column(
        children: [
          const Icon(Icons.account_tree_outlined, size: 30, color: Color(0xFF98A2B3)),
          const SizedBox(height: 10),
          Text(message, style: const TextStyle(color: Color(0xFF667085))),
        ],
      ),
    ),
  );
}

class _AccountGroupCard extends StatelessWidget {
  const _AccountGroupCard({
    required this.group,
    required this.accounts,
    required this.allAccounts,
    required this.canManage,
    required this.onEdit,
  });

  final Map<String, dynamic> group;
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> allAccounts;
  final bool canManage;
  final ValueChanged<Map<String, dynamic>> onEdit;

  @override
  Widget build(BuildContext context) {
    final byId = {for (final account in accounts) account['id']: account};
    final children = <String, List<Map<String, dynamic>>>{};
    final roots = <Map<String, dynamic>>[];
    for (final account in accounts) {
      final parentId = account['parent_id'] as String?;
      if (parentId == null || !byId.containsKey(parentId)) {
        roots.add(account);
      } else {
        children.putIfAbsent(parentId, () => []).add(account);
      }
    }
    roots.sort((a, b) => (a['code'] as String).compareTo(b['code']));
    for (final values in children.values) {
      values.sort((a, b) => (a['code'] as String).compareTo(b['code']));
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFE7E7E7)),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFE),
              borderRadius: BorderRadius.vertical(top: Radius.circular(11)),
            ),
            child: Row(
              children: [
                const Icon(Icons.folder_outlined, size: 19, color: Color(0xFF667085)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${group['code']}  ${group['name']}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text('${accounts.length} accounts',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF667085))),
              ],
            ),
          ),
          for (final account in roots)
            _AccountRow(
              account: account,
              depth: 0,
              children: children,
              canManage: canManage,
              onEdit: onEdit,
            ),
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.account,
    required this.depth,
    required this.children,
    required this.canManage,
    required this.onEdit,
  });

  final Map<String, dynamic> account;
  final int depth;
  final Map<String, List<Map<String, dynamic>>> children;
  final bool canManage;
  final ValueChanged<Map<String, dynamic>> onEdit;

  @override
  Widget build(BuildContext context) {
    final nested = children[account['id']] ?? const <Map<String, dynamic>>[];
    final inactive = account['is_active'] != true;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.only(left: 16.0 + depth * 22, right: 12, top: 10, bottom: 10),
          child: Row(
            children: [
              Icon(
                account['is_control_account'] == true
                    ? Icons.lock_outline
                    : Icons.account_balance_wallet_outlined,
                size: 17,
                color: const Color(0xFF667085),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 72,
                child: Text(account['code'] as String,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(account['name'] as String,
                        style: TextStyle(
                          fontSize: 13,
                          color: inactive ? const Color(0xFF98A2B3) : const Color(0xFF292929),
                          fontWeight: FontWeight.w500,
                        )),
                    if (account['description'] != null)
                      Text(account['description'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: Color(0xFF7B8496))),
                  ],
                ),
              ),
              if (account['is_system'] == true)
                const _Tag(label: 'System')
              else if (account['is_control_account'] == true)
                const _Tag(label: 'Control'),
              if (!account['allow_manual_entries'])
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: _Tag(label: 'No manual entries'),
                ),
              if (inactive)
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: _Tag(label: 'Inactive'),
                ),
              if (canManage && account['is_system'] != true)
                IconButton(
                  tooltip: 'Edit account',
                  onPressed: () => onEdit(account),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                ),
            ],
          ),
        ),
        for (final child in nested)
          _AccountRow(
            account: child,
            depth: depth + 1,
            children: children,
            canManage: canManage,
            onEdit: onEdit,
          ),
        if (nested.isEmpty) const Divider(height: 1, indent: 16, endIndent: 16),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.label, required this.value, required this.width});
  final String label;
  final String value;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width < 150 ? double.infinity : width,
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFE5EAF2)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF667085))),
          const SizedBox(height: 5),
          Text(value, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600)),
        ],
      ),
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
    decoration: BoxDecoration(
      color: const Color(0xFFF1F1F1),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF667085))),
  );
}

class _AccountFormDialog extends StatefulWidget {
  const _AccountFormDialog({
    required this.account,
    required this.accounts,
    required this.groups,
  });

  final Map<String, dynamic>? account;
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> groups;

  @override
  State<_AccountFormDialog> createState() => _AccountFormDialogState();
}

class _AccountFormDialogState extends State<_AccountFormDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _description;
  String? _groupId;
  String? _parentId;
  bool _allowManual = true;
  bool _active = true;

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    _code = TextEditingController(text: account?['code'] as String? ?? '');
    _name = TextEditingController(text: account?['name'] as String? ?? '');
    _description = TextEditingController(text: account?['description'] as String? ?? '');
    final accountGroup = account?['account_groups'] as Map<String, dynamic>?;
    _groupId = accountGroup?['id'] as String? ??
        (widget.groups.isEmpty ? null : widget.groups.first['id'] as String);
    _parentId = account?['parent_id'] as String?;
    _allowManual = account?['allow_manual_entries'] as bool? ?? true;
    _active = account?['is_active'] as bool? ?? true;
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.account != null;
    final eligibleParents = widget.accounts.where((item) =>
      item['id'] != widget.account?['id'] &&
      item['is_active'] == true &&
      item['account_group_id'] == _groupId
    ).toList();

    return AlertDialog(
      title: Text(editing ? 'Edit account' : 'New account'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _code,
                  decoration: const InputDecoration(labelText: 'Account code'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter an account code'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Account name'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter an account name'
                      : null,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _groupId,
                  decoration: const InputDecoration(labelText: 'Account group'),
                  items: widget.groups.map((group) => DropdownMenuItem(
                    value: group['id'] as String,
                    child: Text('${group['code']} · ${group['name']}'),
                  )).toList(),
                  onChanged: (value) => setState(() {
                    _groupId = value;
                    _parentId = null;
                  }),
                  validator: (value) => value == null ? 'Choose an account group' : null,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String?>(
                  value: _parentId,
                  decoration: const InputDecoration(labelText: 'Parent account (optional)'),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('No parent')),
                    ...eligibleParents.map((parent) => DropdownMenuItem<String?>(
                      value: parent['id'] as String,
                      child: Text('${parent['code']} · ${parent['name']}'),
                    )),
                  ],
                  onChanged: (value) => setState(() => _parentId = value),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _description,
                  decoration: const InputDecoration(labelText: 'Description (optional)'),
                  maxLines: 2,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Allow manual journal entries'),
                  value: _allowManual,
                  onChanged: (value) => setState(() => _allowManual = value),
                ),
                if (editing)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active'),
                    value: _active,
                    onChanged: (value) => setState(() => _active = value),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, _AccountFormResult(
              code: _code.text.trim(),
              name: _name.text.trim(),
              groupId: _groupId!,
              parentId: _parentId,
              description: _description.text.trim(),
              allowManualEntries: _allowManual,
              isActive: _active,
            ));
          },
          child: Text(editing ? 'Save changes' : 'Create account'),
        ),
      ],
    );
  }
}

class _AccountFormResult {
  const _AccountFormResult({
    required this.code,
    required this.name,
    required this.groupId,
    required this.parentId,
    required this.description,
    required this.allowManualEntries,
    required this.isActive,
  });

  final String code;
  final String name;
  final String groupId;
  final String? parentId;
  final String description;
  final bool allowManualEntries;
  final bool isActive;
}

class _ChartData {
  const _ChartData(this.accounts, this.groups);
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> groups;
}
