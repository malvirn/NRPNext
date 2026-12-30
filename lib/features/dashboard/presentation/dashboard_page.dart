import 'package:flutter/material.dart';

import '../../auth/data/auth_repository.dart';
import '../../auth/presentation/login_page.dart';

class ErpModule {
  const ErpModule(this.label, this.description, this.icon, {this.permission});
  final String label;
  final String description;
  final IconData icon;
  final String? permission;
}

const erpModules = <ErpModule>[
  ErpModule('Overview', 'Organisation activity and key indicators', Icons.dashboard_outlined),
  ErpModule('Point of Sale', 'Sales transactions and cashier sessions', Icons.point_of_sale_outlined, permission: 'sales.write'),
  ErpModule('Inventory', 'Products, warehouses and stock movements', Icons.inventory_2_outlined, permission: 'inventory.read'),
  ErpModule('Procurement', 'Suppliers, purchase orders and receipts', Icons.local_shipping_outlined, permission: 'procurement.read'),
  ErpModule('Sales', 'Customers, quotations and invoices', Icons.receipt_long_outlined, permission: 'sales.read'),
  ErpModule('Accounting', 'Ledgers, journals and financial periods', Icons.account_balance_outlined, permission: 'accounting.read'),
  ErpModule('Expenses', 'Expense claims, approvals and budgets', Icons.payments_outlined, permission: 'expenses.read'),
  ErpModule('People', 'Employees, attendance and leave', Icons.groups_outlined, permission: 'people.read'),
  ErpModule('Payroll', 'Payroll periods, runs and payslips', Icons.request_quote_outlined, permission: 'people.read'),
  ErpModule('Assets', 'Fixed assets and depreciation', Icons.domain_outlined, permission: 'assets.read'),
  ErpModule('Reports', 'Operational and financial reports', Icons.bar_chart_outlined, permission: 'reports.read'),
  ErpModule('Approvals', 'Requests awaiting a decision', Icons.fact_check_outlined, permission: 'workflow.manage'),
  ErpModule('Audit trail', 'Traceable organisation activity', Icons.history_outlined, permission: 'audit.read'),
  ErpModule('Settings', 'Organisation, branches and access', Icons.settings_outlined, permission: 'settings.manage'),
];

class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
    required this.organisation,
    required this.permissions,
    required this.onSwitchOrganisation,
  });

  final Map<String, dynamic> organisation;
  final Set<String> permissions;
  final ValueChanged<BuildContext> onSwitchOrganisation;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  int _selectedIndex = 0;

  List<int> get _visibleIndexes => [
        for (var i = 0; i < erpModules.length; i++)
          if (erpModules[i].permission == null ||
              widget.permissions.contains(erpModules[i].permission))
            i,
      ];

  @override
  Widget build(BuildContext context) {
    final organisationName =
        widget.organisation['name'] as String? ?? 'Organisation';
    final currency =
        widget.organisation['base_currency'] as String? ?? 'USD';
    final visible = _visibleIndexes;
    if (!visible.contains(_selectedIndex)) _selectedIndex = 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        return Scaffold(
          appBar: AppBar(
            title: Text(compact ? 'ZimBrain ERP' : erpModules[_selectedIndex].label),
            actions: [
              if (!compact)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(child: Text(organisationName)),
                ),
              PopupMenuButton<String>(
                tooltip: 'Workspace options',
                onSelected: (value) async {
                  if (value == 'switch') {
                    widget.onSwitchOrganisation(context);
                  } else if (value == 'signout') {
                    try {
                      await AuthRepository().signOut();
                      if (context.mounted) {
                        Navigator.of(context).pushAndRemoveUntil(
                          MaterialPageRoute(builder: (_) => const LoginPage()),
                          (_) => false,
                        );
                      }
                    } catch (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Could not sign out: $error')),
                        );
                      }
                    }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'switch', child: Text('Switch organisation')),
                  PopupMenuItem(value: 'signout', child: Text('Sign out')),
                ],
              ),
            ],
          ),
          drawer: compact
              ? Drawer(
                  child: SafeArea(
                    child: _NavigationList(
                      visibleIndexes: visible,
                      selectedIndex: _selectedIndex,
                      organisationName: organisationName,
                      onSelected: (index) {
                        setState(() => _selectedIndex = index);
                        Navigator.pop(context);
                      },
                    ),
                  ),
                )
              : null,
          body: Row(
            children: [
              if (!compact)
                SizedBox(
                  width: 248,
                  child: Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: SafeArea(
                      child: _NavigationList(
                        visibleIndexes: visible,
                        selectedIndex: _selectedIndex,
                        organisationName: organisationName,
                        onSelected: (index) => setState(() => _selectedIndex = index),
                      ),
                    ),
                  ),
                ),
              if (!compact) const VerticalDivider(width: 1),
              Expanded(
                child: _ModuleContent(
                  selectedIndex: _selectedIndex,
                  visibleIndexes: visible,
                  organisationName: organisationName,
                  currency: currency,
                  onOpen: (index) => setState(() => _selectedIndex = index),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NavigationList extends StatelessWidget {
  const _NavigationList({
    required this.visibleIndexes,
    required this.selectedIndex,
    required this.organisationName,
    required this.onSelected,
  });

  final List<int> visibleIndexes;
  final int selectedIndex;
  final String organisationName;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 12, 18),
            child: Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFFB85C38),
                  child: Icon(Icons.account_balance, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('ZimBrain ERP',
                          style: Theme.of(context).textTheme.titleMedium),
                      Text(organisationName,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                for (final index in visibleIndexes)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    child: ListTile(
                      selected: selectedIndex == index,
                      leading: Icon(erpModules[index].icon),
                      title: Text(erpModules[index].label),
                      dense: true,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                      onTap: () => onSelected(index),
                    ),
                  ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(14),
            child: Text('Offline-ready workspace',
                style: TextStyle(fontSize: 12, color: Colors.grey)),
          ),
        ],
      );
}

class _ModuleContent extends StatelessWidget {
  const _ModuleContent({
    required this.selectedIndex,
    required this.visibleIndexes,
    required this.organisationName,
    required this.currency,
    required this.onOpen,
  });

  final int selectedIndex;
  final List<int> visibleIndexes;
  final String organisationName;
  final String currency;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final module = erpModules[selectedIndex];
    final isOverview = selectedIndex == 0;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(isOverview ? 'Good to see you' : module.label,
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 6),
        Text('$organisationName · $currency'),
        const SizedBox(height: 24),
        if (isOverview) ...[
          Text('Workspace modules',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final count = constraints.maxWidth > 1100
                  ? 4
                  : constraints.maxWidth > 650
                      ? 3
                      : 1;
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: visibleIndexes.where((index) => index != 0).length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: count,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: count == 1 ? 4.2 : 2.1,
                ),
                itemBuilder: (context, position) {
                  final index = visibleIndexes
                      .where((item) => item != 0)
                      .elementAt(position);
                  final item = erpModules[index];
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onOpen(index),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Icon(item.icon, size: 28,
                                color: Theme.of(context).colorScheme.primary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.label,
                                      style: Theme.of(context).textTheme.titleSmall),
                                  const SizedBox(height: 4),
                                  Text(item.description, maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context).textTheme.bodySmall),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ] else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(module.icon, size: 38,
                      color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(module.description,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  const Text(
                    'The module is registered in your workspace. Its operational screens and transactions are being implemented in stages.',
                  ),
                  const SizedBox(height: 18),
                  const Chip(
                    avatar: Icon(Icons.construction_outlined, size: 16),
                    label: Text('Module foundation'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
