import 'package:flutter/material.dart';

class ErpModule {
  const ErpModule(this.label, this.description, this.icon);
  final String label;
  final String description;
  final IconData icon;
  final String? permission;
}

const erpModules = <ErpModule>[
  ErpModule('Overview', 'Organisation activity and key indicators', Icons.dashboard_outlined),
  ErpModule('Point of Sale', 'Sales transactions and cashier sessions', Icons.point_of_sale_outlined),
  ErpModule('Inventory', 'Products, warehouses and stock movements', Icons.inventory_2_outlined),
  ErpModule('Procurement', 'Suppliers, purchase orders and receipts', Icons.local_shipping_outlined),
  ErpModule('Sales', 'Customers, quotations and invoices', Icons.receipt_long_outlined),
  ErpModule('Accounting', 'Ledgers, journals and financial periods', Icons.account_balance_outlined),
  ErpModule('Expenses', 'Expense claims, approvals and budgets', Icons.payments_outlined),
  ErpModule('People', 'Employees, attendance and leave', Icons.groups_outlined),
  ErpModule('Payroll', 'Payroll periods, runs and payslips', Icons.request_quote_outlined),
  ErpModule('Assets', 'Fixed assets and depreciation', Icons.domain_outlined),
  ErpModule('Reports', 'Operational and financial reports', Icons.bar_chart_outlined),
  ErpModule('Approvals', 'Requests awaiting a decision', Icons.fact_check_outlined),
  ErpModule('Audit trail', 'Traceable organisation activity', Icons.history_outlined),
  ErpModule('Settings', 'Organisation, branches and access', Icons.settings_outlined),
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
  final VoidCallback onSwitchOrganisation;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  int _selectedIndex = 0;

  bool _canOpen(ErpModule module) =>
      module.permission == null || widget.permissions.contains(module.permission);

  List<int> get _visibleModuleIndexes => [
        for (var i = 0; i < erpModules.length; i++)
          if (_canOpen(erpModules[i])) i,
      ];

  @override
  Widget build(BuildContext context) {
    final organisationName =
        widget.organisation['name'] as String? ?? 'Organisation';
    final currency =
        widget.organisation['base_currency'] as String? ?? 'USD';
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
                  child: Center(
                    child: Text(organisationName,
                        style: Theme.of(context).textTheme.titleSmall),
                  ),
                ),
              PopupMenuButton<String>(
                tooltip: 'Account options',
                onSelected: (value) {
                  if (value == 'organisations') onSwitchOrganisation();
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'organisations',
                    child: Text('Switch organisation'),
                  ),
                ],
              ),
            ],
          ),
          drawer: compact
              ? Drawer(
                  child: SafeArea(
                    child: _NavigationList(
                      selectedIndex: _selectedIndex,
                      onSelected: (index) {
                        setState(() => _selectedIndex = index);
                        Navigator.pop(context);
                      },
                      organisationName: organisationName,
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
                        modules: _visibleModuleIndexes,
                        selectedIndex: _selectedIndex,
                        onSelected: (index) =>
                            setState(() => _selectedIndex = index),
                        organisationName: organisationName,
                      ),
                    ),
                  ),
                ),
              if (!compact) const VerticalDivider(width: 1),
              Expanded(
                child: _ModuleContent(
                  module: erpModules[_selectedIndex],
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
    required this.modules,
    required this.selectedIndex,
    required this.onSelected,
    required this.organisationName,
  });

  final List<int> modules;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final String organisationName;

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
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: modules.length,
              itemBuilder: (context, index) {
                final moduleIndex = modules[index];
                final module = erpModules[moduleIndex];
                return Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 2),
                  child: ListTile(
                    selected: selectedIndex == moduleIndex,
                    leading: Icon(module.icon),
                    title: Text(module.label),
                    dense: true,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                    onTap: () => onSelected(moduleIndex),
                  ),
                );
              },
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
    required this.module,
    required this.organisationName,
    required this.currency,
    required this.onOpen,
  });

  final ErpModule module;
  final String organisationName;
  final String currency;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final isOverview = module.label == 'Overview';
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(isOverview ? 'Good to see you' : module.label,
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 6),
        Text('$organisationName · $currency',
            style: Theme.of(context).textTheme.bodyMedium),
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
                itemCount: erpModules.length - 1,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: count,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: count == 1 ? 4.2 : 2.1,
                ),
                itemBuilder: (context, index) {
                  final moduleIndex = index + 1;
                  final item = erpModules[moduleIndex];
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onOpen(moduleIndex),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Icon(item.icon,
                                size: 28,
                                color: Theme.of(context).colorScheme.primary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.label,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall),
                                  const SizedBox(height: 4),
                                  Text(item.description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          Theme.of(context).textTheme.bodySmall),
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
        ] else ...[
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
                    'This module is connected to the ZimBrain workspace foundation. '
                    'Its operational screens and transactions will be enabled as the module is implemented.',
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
      ],
    );
  }
}
