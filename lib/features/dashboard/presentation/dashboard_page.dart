import 'package:flutter/material.dart';

import '../../../core/friendly_error.dart';

import '../../auth/data/auth_repository.dart';
import '../../auth/presentation/login_page.dart';
import '../../../core/widgets/bizflo_mark.dart';
import '../../../core/widgets/about_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../accounting/presentation/accounting_calendar_page.dart';
import '../../accounting/presentation/chart_of_accounts_page.dart';
import '../../accounting/presentation/journal_entry_page.dart';
import '../../accounting/presentation/invoice_page.dart';
import '../../parties/presentation/customer_supplier_page.dart';
import '../../accounting/presentation/financial_report_page.dart';
import '../../organisation/presentation/user_management_page.dart';

class _NavItem {
  const _NavItem(this.label, this.icon, {this.children = const []});
  final String label;
  final IconData icon;
  final List<String> children;
}

const _accountingNav = <_NavItem>[
  _NavItem('Home', Icons.home_outlined),
  _NavItem('Dashboard', Icons.bar_chart_outlined),
  _NavItem('Chart of Accounts', Icons.account_tree_outlined),
  _NavItem('Sales Invoice', Icons.receipt_long_outlined),
  _NavItem('Purchase Invoice', Icons.description_outlined),
  _NavItem('Payment Entry', Icons.payments_outlined),
  _NavItem('Journal Entry', Icons.edit_note_outlined),
  _NavItem('Reports', Icons.table_chart_outlined, children: ['General Ledger', 'Trial Balance', 'Accounts Receivable', 'Accounts Payable', 'Profit and Loss', 'Balance Sheet']),
  _NavItem('Banking', Icons.account_balance_outlined, children: ['Bank Account', 'Bank Transaction', 'Bank Reconciliation']),
  _NavItem('Taxes', Icons.percent_outlined, children: ['Tax Category', 'Tax Rule', 'Sales Taxes', 'Purchase Taxes']),
  _NavItem('Budgeting', Icons.pie_chart_outline, children: ['Budget', 'Cost Center', 'Budget Variance']),
  _NavItem('Setup', Icons.settings_outlined, children: ['Company', 'Users & Access', 'Fiscal Year', 'Accounting Period', 'Accounts Settings', 'Currency', 'Payment Terms']),
];

const _workspaces = <_NavItem>[
  _NavItem('Accounts', Icons.calculate_outlined),
  _NavItem('Selling', Icons.point_of_sale_outlined),
  _NavItem('Buying', Icons.shopping_cart_outlined),
  _NavItem('Stock', Icons.inventory_2_outlined),
  _NavItem('Manufacturing', Icons.factory_outlined),
  _NavItem('Projects', Icons.work_outline),
  _NavItem('Support', Icons.support_agent_outlined),
  _NavItem('CRM', Icons.people_outline),
  _NavItem('Assets', Icons.apartment_outlined),
  _NavItem('Human Resources', Icons.groups_outlined),
  _NavItem('Payroll', Icons.request_quote_outlined),
  _NavItem('Quality', Icons.verified_outlined),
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
  String _workspace = 'Accounts';
  String _page = 'Accounting';
  bool _sidebarCollapsed = false;
  final Set<String> _dismissed = {};

  Future<void> _signOut(BuildContext context) async {
    try {
      await AuthRepository().signOut();
      if (!context.mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not sign out: ${friendlyErrorMessage(error)}')),
        );
      }
    }
  }

  void _selectWorkspace(String value) {
    setState(() {
      _workspace = value;
      _page = value == 'Accounts' ? 'Accounting' : value;
    });
  }

  void _selectPage(String value) => setState(() => _page = value);

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 850;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final organisationName = widget.organisation['name'] as String? ?? 'Company';
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        toolbarHeight: compact ? 68 : 76,
        backgroundColor: const Color(0xFF1D36A8),
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: compact ? 8 : 16,
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF14277F), Color(0xFF1D36A8), Color(0xFF3157D5)],
            ),
          ),
        ),
        leading: compact
            ? Builder(builder: (context) => IconButton(
                tooltip: 'Open navigation',
                icon: const Icon(Icons.menu),
                onPressed: () => Scaffold.of(context).openDrawer(),
              ))
            : null,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              organisationName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 13 : 14,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.82),
              ),
            ),
            Text(
              _page,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 16 : 18,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ],
        ),
        actions: [
          if (!compact)
            IconButton(
              tooltip: _sidebarCollapsed ? 'Expand navigation' : 'Collapse navigation',
              onPressed: () => setState(() => _sidebarCollapsed = !_sidebarCollapsed),
              icon: Icon(_sidebarCollapsed ? Icons.view_sidebar_outlined : Icons.menu_open),
            ),
          IconButton(
            tooltip: 'Search',
            onPressed: () => _showSearch(context),
            icon: const Icon(Icons.search, size: 21),
          ),
          PopupMenuButton<String>(
            tooltip: 'Profile and organisation menu',
            onSelected: (value) {
              if (value == 'switch') widget.onSwitchOrganisation(context);
              if (value == 'signout') _signOut(context);
              if (value == 'about') {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AboutPage()));
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem<String>(
                enabled: false,
                child: Text(
                  organisationName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'switch', child: Text('Switch organisation')),
              const PopupMenuItem(value: 'about', child: Text('About BizFlo')),
              const PopupMenuItem(value: 'signout', child: Text('Sign out')),
            ],
            child: Padding(
              padding: EdgeInsets.only(left: compact ? 2 : 8, right: compact ? 8 : 16),
              child: CircleAvatar(
                radius: compact ? 16 : 18,
                backgroundColor: Colors.white.withValues(alpha: 0.18),
                foregroundColor: Colors.white,
                child: const Icon(Icons.person_outline, size: 20),
              ),
            ),
          ),
        ],
      ),
      drawer: compact
          ? Drawer(
              child: SafeArea(
                child: _SideNavigation(
                  workspace: _workspace,
                  page: _page,
                  onWorkspace: (v) { _selectWorkspace(v); Navigator.pop(context); },
                  onPage: (v) { _selectPage(v); Navigator.pop(context); },
                  onSignOut: () => _signOut(context),
                ),
              ),
            )
          : null,
      body: Row(
        children: [
          if (!compact) _WorkspaceRail(workspace: _workspace, onSelect: _selectWorkspace),
          if (!compact) const VerticalDivider(width: 1, color: Color(0xFFE5EAF2)),
          if (!compact && !_sidebarCollapsed)
            SizedBox(
              width: 248,
              child: _SideNavigation(
                workspace: _workspace,
                page: _page,
                onWorkspace: _selectWorkspace,
                onPage: _selectPage,
                onSignOut: () => _signOut(context),
              ),
            ),
          if (!compact && !_sidebarCollapsed) const VerticalDivider(width: 1, color: Color(0xFFE5EAF2)),
          Expanded(
            child: AnimatedSwitcher(
              duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
              child: KeyedSubtree(
                key: ValueKey(_page),
                child: _page == 'Customers'
                ? CustomerSupplierPage(organisationId: widget.organisation['id'] as String, purchase: false, permissions: widget.permissions)
                : _page == 'Suppliers'
                    ? CustomerSupplierPage(organisationId: widget.organisation['id'] as String, purchase: true, permissions: widget.permissions)
                : _page == 'Sales Invoice'
                ? InvoicePage(
                    organisationId: widget.organisation['id'] as String,
                    currencyCode: widget.organisation['base_currency'] as String? ?? 'USD',
                    permissions: widget.permissions,
                    purchase: false,
                  )
                : _page == 'Purchase Invoice'
                    ? InvoicePage(
                        organisationId: widget.organisation['id'] as String,
                        currencyCode: widget.organisation['base_currency'] as String? ?? 'USD',
                        permissions: widget.permissions,
                        purchase: true,
                      )
                : _page == 'Chart of Accounts'
                ? ChartOfAccountsPage(
                    organisationId: widget.organisation['id'] as String,
                    permissions: widget.permissions,
                  )
                : _page == 'Journal Entry'
                ? JournalEntryPage(
                    organisationId: widget.organisation['id'] as String,
                    permissions: widget.permissions,
                  )
                : _page == 'General Ledger'
                    ? GeneralLedgerPage(
                        organisationId: widget.organisation['id'] as String,
                      )
                    : _page == 'Trial Balance'
                        ? FinancialReportPage(
                            organisationId: widget.organisation['id'] as String,
                            currencyCode: widget.organisation['base_currency'] as String? ?? 'USD',
                            type: FinancialReportType.trialBalance,
                          )
                        : _page == 'Profit and Loss'
                            ? FinancialReportPage(
                                organisationId: widget.organisation['id'] as String,
                                currencyCode: widget.organisation['base_currency'] as String? ?? 'USD',
                                type: FinancialReportType.profitAndLoss,
                              )
                            : _page == 'Balance Sheet'
                                ? FinancialReportPage(
                                    organisationId: widget.organisation['id'] as String,
                                    currencyCode: widget.organisation['base_currency'] as String? ?? 'USD',
                                    type: FinancialReportType.balanceSheet,
                                  )
                    : _page == 'Users & Access'
                        ? UserManagementPage(
                            organizationId: widget.organisation['id'] as String,
                            organizationName: organisationName,
                            permissions: widget.permissions,
                          )
                    : _page == 'Fiscal Year' || _page == 'Accounting Period'
                ? AccountingCalendarPage(
                    organisationId: widget.organisation['id'] as String,
                    permissions: widget.permissions,
                    initialTab: _page,
                  )
                : _page == 'Accounting' || _page == 'Home'
                    ? _AccountingHome(
                        organisationName: organisationName,
                        dismissed: _dismissed,
                        onDismiss: (key) => setState(() => _dismissed.add(key)),
                        onOpen: _selectPage,
                      )
                    : _WorkspacePage(
                        title: _page,
                        workspace: _workspace,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showSearch(BuildContext context) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
    insetPadding: MediaQuery.sizeOf(context).width < 600
        ? EdgeInsets.zero
        : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    scrollable: true,
        title: const Text('Search workspace'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Search pages and reports'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Search'))],
      ),
    );
    controller.dispose();
    if (result == null || result.trim().isEmpty || !mounted) return;
    final all = [..._accountingNav.map((e) => e.label), ..._accountingNav.expand((e) => e.children)];
    final match = all.where((e) => e.toLowerCase().contains(result.toLowerCase())).firstOrNull;
    if (match != null) _selectPage(match);
  }
}

class _WorkspaceRail extends StatelessWidget {
  const _WorkspaceRail({required this.workspace, required this.onSelect});
  final String workspace;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) => Container(
        width: 64,
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          children: [
            const SizedBox(height: 8),
            const BizFloMark(size: 34),
            const SizedBox(height: 14),
            const Divider(height: 1, indent: 10, endIndent: 10),
            Expanded(
              child: ListView(
                children: [
                  for (final item in _workspaces)
                    Tooltip(
                      message: item.label,
                      child: IconButton(
                        onPressed: () => onSelect(item.label),
                        icon: Icon(item.icon, size: 19),
                        color: workspace == item.label ? const Color(0xFF1D36A8) : const Color(0xFF667085),
                        style: IconButton.styleFrom(
                          backgroundColor: workspace == item.label ? const Color(0xFFEAF0FF) : Colors.transparent,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            CircleAvatar(radius: 13, backgroundColor: const Color(0xFF9DB6FF), child: Text(_userInitials(), style: const TextStyle(fontSize: 9, color: Color(0xFF1D36A8)))),
            const SizedBox(height: 14),
          ],
        ),
      );
}

class _SideNavigation extends StatelessWidget {
  const _SideNavigation({
    required this.workspace,
    required this.page,
    required this.onWorkspace,
    required this.onPage,
    required this.onSignOut,
  });
  final String workspace;
  final String page;
  final ValueChanged<String> onWorkspace;
  final ValueChanged<String> onPage;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final items = workspace == 'Accounts'
        ? _accountingNav
        : workspace == 'Selling'
            ? <_NavItem>[
                _NavItem('Home', Icons.home_outlined),
                _NavItem('Customers', Icons.people_outline),
                _NavItem('Sales Invoice', Icons.receipt_long_outlined),
              ]
            : workspace == 'Buying'
                ? <_NavItem>[
                    _NavItem('Home', Icons.home_outlined),
                    _NavItem('Suppliers', Icons.local_shipping_outlined),
                    _NavItem('Purchase Invoice', Icons.description_outlined),
                  ]
                : <_NavItem>[
                    _NavItem('Home', Icons.home_outlined),
                    _NavItem('Dashboard', Icons.dashboard_outlined),
                    _NavItem('Transactions', Icons.receipt_long_outlined),
                    _NavItem('Reports', Icons.bar_chart_outlined),
                    _NavItem('Setup', Icons.settings_outlined),
                  ];
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        children: [
          InkWell(
            onTap: () => onWorkspace(workspace),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(
                children: [
                  Expanded(child: Text(workspace, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                  const Icon(Icons.keyboard_arrow_down, size: 19, color: Color(0xFF667085)),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              children: [
                for (final item in items)
                  _NavigationTile(
                    item: item,
                    selected: page == item.label,
                    expanded: item.children.contains(page),
                    onTap: () => onPage(item.label),
                    onChild: onPage,
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Material(
            color: Colors.white,
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.logout, size: 18),
              title: const Text('Sign out', style: TextStyle(fontSize: 13)),
              onTap: onSignOut,
            ),
          ),
        ],
      ),
    );
  }
}

class _NavigationTile extends StatelessWidget {
  const _NavigationTile({required this.item, required this.selected, required this.expanded, required this.onTap, required this.onChild});
  final _NavItem item;
  final bool selected;
  final bool expanded;
  final VoidCallback onTap;
  final ValueChanged<String> onChild;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Container(
            height: 34,
            margin: const EdgeInsets.symmetric(vertical: 1),
            decoration: BoxDecoration(
              color: selected ? const Color(0xFFEAF0FF) : Colors.transparent,
              border: selected ? Border.all(color: const Color(0xFFDCE5FF)) : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onTap,
              child: Row(
                children: [
                  const SizedBox(width: 9),
                  Icon(item.icon, size: 16, color: const Color(0xFF667085)),
                  const SizedBox(width: 9),
                  Expanded(child: Text(item.label, style: const TextStyle(fontSize: 13, color: Color(0xFF172033)))),
                  if (item.children.isNotEmpty) Icon(expanded ? Icons.expand_more : Icons.chevron_right, size: 17, color: const Color(0xFF7B8496)),
                  const SizedBox(width: 5),
                ],
              ),
            ),
          ),
          if (expanded)
            for (final child in item.children)
              InkWell(
                onTap: () => onChild(child),
                child: Padding(
                  padding: const EdgeInsets.only(left: 35, top: 7, bottom: 7),
                  child: Align(alignment: Alignment.centerLeft, child: Text(child, style: const TextStyle(fontSize: 12, color: Color(0xFF667085)))),
                ),
              ),
        ],
      );
}

class _AccountingHome extends StatelessWidget {
  const _AccountingHome({required this.organisationName, required this.dismissed, required this.onDismiss, required this.onOpen});
  final String organisationName;
  final Set<String> dismissed;
  final ValueChanged<String> onDismiss;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth > 1180 ? 890.0 : constraints.maxWidth - 48;
          return ListView(
            padding: const EdgeInsets.fromLTRB(28, 28, 28, 36),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!dismissed.contains('setup'))
                        _SetupCard(onDismiss: () => onDismiss('setup'), onOpen: onOpen),
                      const SizedBox(height: 16),
                      _ShortcutSection(onOpen: onOpen),
                      const SizedBox(height: 18),
                      _ReportsMastersSection(onOpen: onOpen),
                      const SizedBox(height: 18),
                      Text(organisationName, style: const TextStyle(fontSize: 12, color: Color(0xFF999999))),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
}

class _SetupCard extends StatelessWidget {
  const _SetupCard({required this.onDismiss, required this.onOpen});
  final VoidCallback onDismiss;
  final ValueChanged<String> onOpen;
  @override
  Widget build(BuildContext context) {
    const steps = [
      ('Review your chart of accounts', 'We set up a standard chart of accounts for your country. See how your accounts are grouped, and rename or add any to match how you report.', 'Chart of Accounts'),
      ('Review your taxes', 'Set up the taxes and charges that apply to your business.', 'Taxes'),
      ('Add the bank account you use', 'Add the bank account used to receive and make payments.', 'Banking'),
      ("Enter a supplier's bill", 'Record a purchase invoice from a supplier.', 'Purchase Invoice'),
      ('Post a journal entry', 'Record an adjustment or opening journal.', 'Journal Entry'),
      ('Match your bank statement', 'Reconcile bank transactions against your statement.', 'Banking'),
      ('Trace every posting', 'Review the general ledger entries created by transactions.', 'General Ledger'),
      ('Check your profit', 'Review your profit and loss statement.', 'Profit and Loss'),
      ('Know what you own and owe', 'Review your balance sheet.', 'Balance Sheet'),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 16),
      decoration: BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const SizedBox(width: 8),
            const Expanded(child: Text('Get your books ready', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            TextButton(onPressed: onDismiss, child: const Text('Dismiss', style: TextStyle(color: Color(0xFF667085)))),
          ]),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(padding: EdgeInsets.only(top: 3), child: Icon(Icons.radio_button_unchecked, size: 17)),
                const SizedBox(width: 9),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Review your chart of accounts', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 8),
                  const Text('We set up a standard chart of accounts for your country. See how your accounts are grouped, and rename or add any to match how you report. See Chart of Accounts.', style: TextStyle(fontSize: 13, height: 1.45, color: Color(0xFF667085))),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, children: [
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1D36A8), foregroundColor: Colors.white, visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                      onPressed: () => onOpen('Chart of Accounts'),
                      child: const Text('Open Chart of Accounts'),
                    ),
                  ]),
                ])),
                if (MediaQuery.sizeOf(context).width > 1000)
                  Container(
                    width: 240,
                    height: 126,
                    margin: const EdgeInsets.only(left: 14),
                    decoration: BoxDecoration(color: const Color(0xFFEAF4FB), border: Border.all(color: const Color(0xFF333333), width: 4), borderRadius: BorderRadius.circular(9)),
                    child: const Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.play_circle_fill, size: 40, color: Color(0xFF172033)),
                      SizedBox(height: 4),
                      Text('Company and Accounts', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                      Text('Implementation guide', style: TextStyle(fontSize: 9, color: Color(0xFF667085))),
                    ])),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (final step in steps.skip(1))
            InkWell(
              onTap: () => onOpen(step.$3),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                child: Row(children: [
                  const Icon(Icons.radio_button_unchecked, size: 17, color: Color(0xFF999999)),
                  const SizedBox(width: 9),
                  Expanded(child: Text(step.$1, style: const TextStyle(fontSize: 14))),
                  const Text('Optional', style: TextStyle(fontSize: 12, color: Color(0xFF7B8496))),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

class _ShortcutSection extends StatelessWidget {
  const _ShortcutSection({required this.onOpen});
  final ValueChanged<String> onOpen;
  @override
  Widget build(BuildContext context) {
    const names = ['Chart of Accounts', 'Sales Invoice', 'Purchase Invoice', 'Journal Entry', 'Payment Entry', 'Accounts Receivable', 'General Ledger', 'Trial Balance', 'Dashboard'];
    return _SectionCard(title: 'Shortcuts', child: Wrap(spacing: 10, runSpacing: 10, children: names.map((name) => OutlinedButton.icon(onPressed: () => onOpen(name), icon: const Icon(Icons.open_in_new, size: 14), label: Text(name), style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF172033), side: const BorderSide(color: Color(0xFFE5E5E5))))).toList()));
  }
}

class _ReportsMastersSection extends StatelessWidget {
  const _ReportsMastersSection({required this.onOpen});
  final ValueChanged<String> onOpen;
  @override
  Widget build(BuildContext context) {
    const groups = {
      'Accounting Masters': ['Company', 'Chart of Accounts', 'Fiscal Year', 'Accounting Period'],
      'Payments': ['Payment Entry', 'Journal Entry', 'Mode of Payment'],
      'Tax Masters': ['Tax Category', 'Tax Rule', 'Sales Taxes', 'Purchase Taxes'],
      'Cost Center and Budgeting': ['Cost Center', 'Budget', 'Budget Variance'],
      'Multi Currency': ['Currency', 'Exchange Rate'],
      'Banking': ['Bank Account', 'Bank Reconciliation'],
    };
    return _SectionCard(title: 'Reports & Masters', child: LayoutBuilder(builder: (context, c) {
      final columns = c.maxWidth > 760 ? 3 : c.maxWidth > 480 ? 2 : 1;
      return GridView.count(
        crossAxisCount: columns,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 2.15,
        children: groups.entries.map((entry) => Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE5EAF2)), borderRadius: BorderRadius.circular(9)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry.key, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Expanded(child: Wrap(spacing: 8, runSpacing: 4, children: entry.value.map((v) => InkWell(onTap: () => onOpen(v), child: Text(v, style: const TextStyle(fontSize: 11, color: Color(0xFF667085))))).toList())),
          ]),
        )).toList(),
      );
    }));
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, border: Border.all(color: Theme.of(context).dividerColor), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 14),
          child,
        ]),
      );
}

class _WorkspacePage extends StatelessWidget {
  const _WorkspacePage({required this.title, required this.workspace});
  final String title;
  final String workspace;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.construction_outlined, size: 48, color: Color(0xFF7B8496)),
                const SizedBox(height: 16),
                Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                const Text('Coming soon', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text('$workspace tools are not available yet. Your existing accounting workflows remain available from Accounts.', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF667085))),
              ],
            ),
          ),
        ),
      );
}

/// Initials of the signed-in user, or a neutral mark when unknown.
String _userInitials() {
  try {
    final name = Supabase.instance.client.auth.currentUser?.userMetadata?['full_name'];
    final words = '${name ?? ''}'.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final initials = words.take(2).map((w) => w.substring(0, 1).toUpperCase()).join();
    return initials.isEmpty ? '?' : initials;
  } catch (_) {
    return '?'; // Supabase is not initialised in widget tests.
  }
}
