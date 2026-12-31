import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../core/friendly_error.dart';

import '../../auth/data/auth_repository.dart';
import '../../../core/widgets/bizflo_mark.dart';
import '../../../core/widgets/about_page.dart';
import '../../../core/theme/bizflo_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../accounting/presentation/accounting_calendar_page.dart';
import '../../accounting/presentation/chart_of_accounts_page.dart';
import '../../accounting/presentation/journal_entry_page.dart';
import '../../accounting/presentation/invoice_page.dart';
import '../../parties/presentation/customer_supplier_page.dart';
import '../../accounting/presentation/financial_report_page.dart';
import '../../organisation/presentation/user_management_page.dart';
import '../../budgeting/presentation/budget_page.dart';
import '../../stock/presentation/stock_page.dart';

class _NavItem {
  const _NavItem(this.label, this.icon, {this.children = const []});
  final String label;
  final IconData icon;
  final List<String> children;
}

const _accountingNav = <_NavItem>[
  _NavItem('Chart of Accounts', Icons.account_tree_outlined),
  _NavItem('Journal Entry', Icons.edit_note_outlined),
  _NavItem('Reports', Icons.table_chart_outlined, children: ['General Ledger', 'Trial Balance', 'Profit and Loss', 'Balance Sheet']),
];

const _workspaces = <_NavItem>[
  _NavItem('Overview', Icons.home_outlined),
  _NavItem('Sales', Icons.point_of_sale_outlined),
  _NavItem('Purchases', Icons.shopping_cart_outlined),
  _NavItem('Stock', Icons.inventory_2_outlined),
  _NavItem('Accounting', Icons.calculate_outlined),
  _NavItem('Budgeting', Icons.pie_chart_outline),
  _NavItem('Setup', Icons.settings_outlined),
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
  String _workspace = 'Overview';
  String _page = 'Home';
  bool _sidebarCollapsed = false;
  final Set<String> _dismissed = {};
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  Future<void> _signOut(BuildContext context) async {
    try {
      await AuthRepository().signOut();
      if (!context.mounted) return;
      // AuthGate listens for SIGNED_OUT and replaces the authenticated tree.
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
      _page = value == 'Overview' ? 'Home' : value == 'Sales' ? 'Sales Invoice' : value == 'Purchases' ? 'Purchase Invoice' : value == 'Stock' ? 'Products' : value == 'Accounting' ? 'Chart of Accounts' : value == 'Budgeting' ? 'Budget' : 'Users & Access';
    });
  }

  void _selectPage(String value) => setState(() => _page = value);

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 850;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final organisationName = widget.organisation['name'] as String? ?? 'Company';
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: null,
      drawer: compact
          ? Drawer(
              child: SafeArea(
                child: _SideNavigation(
                  workspace: _workspace,
                  page: _page,
                  onWorkspace: _selectWorkspace,
                  onPage: (v) { _selectPage(v); Navigator.pop(context); },
                  onSignOut: () => _signOut(context),
                  onSwitchOrganisation: () => widget.onSwitchOrganisation(context),
                ),
              ),
            )
          : null,
      bottomNavigationBar: _GlassFooterBar(
        onHome: () { _selectWorkspace('Overview'); _selectPage('Home'); },
        onContact: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AboutPage())),
        onNotifications: () => _showNotifications(context),
        onTheme: _toggleTheme,
        onSearch: () => _showSearch(context),
      ),
      body: Stack(
        children: [
          Row(
        children: [
          if (!compact) _WorkspaceRail(workspace: _workspace, onSelect: _selectWorkspace, onToggleSidebar: () => setState(() => _sidebarCollapsed = !_sidebarCollapsed)),
          if (!compact) VerticalDivider(width: 1, color: Theme.of(context).dividerColor),
          if (!compact && !_sidebarCollapsed)
            SizedBox(
              width: 76,
              child: _SideNavigation(
                workspace: _workspace,
                page: _page,
                onWorkspace: _selectWorkspace,
                onPage: _selectPage,
                onSignOut: () => _signOut(context),
                onSwitchOrganisation: () => widget.onSwitchOrganisation(context),
              ),
            ),
          if (!compact && !_sidebarCollapsed) VerticalDivider(width: 1, color: Theme.of(context).dividerColor),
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
                    : ['Products', 'Warehouses', 'Stock On Hand', 'Stock Movements'].contains(_page)
                        ? StockPage(
                            organisationId: widget.organisation['id'] as String,
                            currencyCode: widget.organisation['base_currency'] as String? ?? 'USD',
                            permissions: widget.permissions,
                            initialSection: _page,
                          )
                    : _page == 'Budget'
                        ? BudgetPage(
                            organisationId: widget.organisation['id'] as String,
                            currencyCode: widget.organisation['base_currency'] as String? ?? 'USD',
                            permissions: widget.permissions,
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
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
          if (compact)
            Positioned(
              top: 8,
              left: 8,
              child: SafeArea(
                child: Material(
                  color: Theme.of(context).colorScheme.surface.withValues(alpha: .88),
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: 'Open navigation',
                    onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                    icon: const Icon(Icons.menu),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 8,
            right: 8,
            child: SafeArea(
              child: Material(
                color: Theme.of(context).colorScheme.surface.withValues(alpha: .88),
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: 'Page tutorial',
                  onPressed: _showTutorial,
                  icon: const Icon(Icons.help_outline),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _toggleTheme() {
    final current = BizFloTheme.mode.value;
    final next = current == ThemeMode.system
        ? ThemeMode.dark
        : current == ThemeMode.dark
            ? ThemeMode.light
            : ThemeMode.system;
    BizFloTheme.setMode(next);
  }

  void _showTutorial() {
    const guides = <String, String>{
      'Accounting': 'Start with Chart of Accounts. Record sales and purchases through their invoice pages. Use Journal Entry for approved adjustments, then review the General Ledger, Trial Balance, Profit and Loss and Balance Sheet.',
      'Home': 'Use the shortcuts to open the accounting workflows available to your organisation. The setup checklist links to the key first steps.',
      'Customers': 'Search by customer name or code. Add a customer before creating a sales invoice, edit their contact details, and deactivate records you no longer use.',
      'Suppliers': 'Search by supplier name or code. Add a supplier before creating a purchase invoice, maintain their contact details, and deactivate records you no longer use.',
      'Sales Invoice': 'Create a sales invoice, select the customer, add invoice lines and review totals before saving. Check the invoice status after saving.',
      'Purchase Invoice': 'Create a purchase invoice, select the supplier, add the bill lines and review totals before saving.',
      'Chart of Accounts': 'Review account codes, names and account groups. Keep control accounts and system accounts intact unless you understand their posting effect.',
      'Journal Entry': 'Use balanced debit and credit lines for adjustments. Review the date, accounts and amounts before posting.',
      'General Ledger': 'Filter ledger activity by account and date range. Open a posting source to trace a balance back to its transaction.',
      'Trial Balance': 'Compare debit and credit balances for the selected reporting period. Investigate any imbalance before relying on the report.',
      'Profit and Loss': 'Review income and expense totals for the selected reporting period.',
      'Balance Sheet': 'Review assets, liabilities and equity as at the selected reporting date.',
      'Users & Access': 'Invite and manage organisation members, assign the permissions they need, and remove access when it is no longer required.',
      'Fiscal Year': 'Maintain the organisation financial year dates before recording transactions in a new period.',
      'Accounting Period': 'Review period dates and controls before closing or reopening an accounting period.',
      'Budget': 'Create a draft budget for a fiscal year, add account amounts for open accounting periods, then approve and close it. Only members with accounting management permission can make changes. Tap a draft budget line to edit its amount or notes.',
      'Products': 'Maintain real product records with unique SKUs, units, categories, product type, cost and selling prices. Deactivate products instead of deleting their history.',
      'Warehouses': 'Maintain active warehouse locations. Existing stock history is preserved when a warehouse is deactivated.',
      'Stock On Hand': 'Review quantities by product and warehouse. Available quantity is on hand minus reserved stock. Record opening counts only from a verified physical count.',
      'Stock Movements': 'Review the recorded stock ledger. Receipts, sales and opening counts are posted through the database movement function, not by editing balances directly.'
    };
    final guide = guides[_page] ?? 'This page does not have a verified workflow guide yet. Unfinished modules are being tracked in TODO.md and are not presented as completed features.';
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$_page tutorial'),
        content: SingleChildScrollView(child: Text(guide)),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
      ),
    );
  }

  Future<void> _showNotifications(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NotificationsSheet(
        organisationId: widget.organisation['id'] as String,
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
    final all = ['Home', 'Customers', 'Suppliers', 'Sales Invoice', 'Purchase Invoice', 'Products', 'Warehouses', 'Stock On Hand', 'Stock Movements', 'Budgeting', 'Budget', 'Setup', 'Users & Access', 'Fiscal Year', 'Accounting Period', ..._accountingNav.map((e) => e.label), ..._accountingNav.expand((e) => e.children)];
    final match = all.where((e) => e.toLowerCase().contains(result.toLowerCase())).firstOrNull;
    if (match == 'Budgeting') {
      _selectPage('Budget');
    } else if (match == 'Setup') {
      _selectPage('Users & Access');
    } else if (match == 'Reports') {
      _selectPage('General Ledger');
    } else if (match != null) {
      _selectPage(match);
    }
  }
}

class _GlassFooterBar extends StatelessWidget {
  const _GlassFooterBar({
    required this.onHome,
    required this.onContact,
    required this.onNotifications,
    required this.onTheme,
    required this.onSearch,
  });

  final VoidCallback onHome;
  final VoidCallback onContact;
  final VoidCallback onNotifications;
  final VoidCallback onTheme;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final foreground = Theme.of(context).colorScheme.onSurface;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            height: 66,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface.withValues(alpha: .82),
              borderRadius: BorderRadius.circular(24),
              boxShadow: const [BoxShadow(color: Color(0x180B1F4D), blurRadius: 24, offset: Offset(0, 8))],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _FooterAction(icon: Icons.home_outlined, label: 'Home', color: foreground, onTap: onHome),
                _FooterAction(icon: Icons.contact_support_outlined, label: 'Contact', color: foreground, onTap: onContact),
                _FooterAction(icon: Icons.notifications_none, label: 'Notifications', color: foreground, onTap: onNotifications),
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: BizFloTheme.mode,
                  builder: (context, mode, _) => _FooterAction(
                    icon: mode == ThemeMode.dark
                        ? Icons.dark_mode_outlined
                        : mode == ThemeMode.light
                            ? Icons.light_mode_outlined
                            : Icons.brightness_auto_outlined,
                    label: 'Theme',
                    color: foreground,
                    onTap: onTheme,
                  ),
                ),
                _FooterAction(icon: Icons.search, label: 'Search', color: foreground, onTap: onSearch),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FooterAction extends StatelessWidget {
  const _FooterAction({required this.icon, required this.label, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Semantics(
          button: true,
          label: label,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 23, color: color),
                ],
              ),
            ),
          ),
        ),
      );
}

class _NotificationsSheet extends StatefulWidget {
  const _NotificationsSheet({required this.organisationId});
  final String organisationId;

  @override
  State<_NotificationsSheet> createState() => _NotificationsSheetState();
}

class _NotificationsSheetState extends State<_NotificationsSheet> {
  late Future<List<Map<String, dynamic>>> _notifications;

  @override
  void initState() {
    super.initState();
    _notifications = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return [];
    final rows = await client
        .from('notifications')
        .select('id, title, body, notification_type, read_at, created_at')
        .eq('organization_id', widget.organisationId)
        .eq('recipient_user_id', user.id)
        .order('created_at', ascending: false)
        .limit(50);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> _markRead(String id) async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return;
    await Supabase.instance.client
        .from('notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', id)
        .eq('organization_id', widget.organisationId)
        .eq('recipient_user_id', user.id);
    if (mounted) setState(() => _notifications = _load());
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Container(
          height: MediaQuery.sizeOf(context).height * .72,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(width: 38, height: 4, decoration: BoxDecoration(color: Theme.of(context).dividerColor, borderRadius: BorderRadius.circular(4))),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                child: Row(children: [
                  Expanded(child: Text('Notifications', style: Theme.of(context).textTheme.titleLarge)),
                  IconButton(onPressed: () => setState(() => _notifications = _load()), icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
                ]),
              ),
              const Divider(height: 1),
              Expanded(
                child: FutureBuilder<List<Map<String, dynamic>>>(
                  future: _notifications,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
                    if (snapshot.hasError) {
                      return Center(child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.cloud_off_outlined, size: 36),
                          const SizedBox(height: 10),
                          const Text('Notifications could not be loaded.'),
                          TextButton(onPressed: () => setState(() => _notifications = _load()), child: const Text('Try again')),
                        ]),
                      ));
                    }
                    final rows = snapshot.data ?? [];
                    if (rows.isEmpty) {
                      return Center(child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.notifications_none, size: 44, color: Theme.of(context).colorScheme.onSurfaceVariant),
                          const SizedBox(height: 12),
                          Text('You’re all caught up', style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 4),
                          Text('New notifications for this organisation will appear here.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
                        ]),
                      ));
                    }
                    return ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: rows.length,
                      separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        final unread = row['read_at'] == null;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: unread ? const Color(0xFFE7EDF9) : Theme.of(context).colorScheme.surfaceContainerHighest,
                            child: Icon(unread ? Icons.notifications_active_outlined : Icons.notifications_none, color: Theme.of(context).colorScheme.primary, size: 19),
                          ),
                          title: Text(row['title'] as String? ?? 'Notification', style: TextStyle(fontWeight: unread ? FontWeight.w700 : FontWeight.w500)),
                          subtitle: Text(row['body'] as String? ?? '', maxLines: 3, overflow: TextOverflow.ellipsis),
                          onTap: unread ? () => _markRead(row['id'] as String) : null,
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
}

class _WorkspaceRail extends StatelessWidget {
  const _WorkspaceRail({required this.workspace, required this.onSelect, required this.onToggleSidebar});
  final String workspace;
  final ValueChanged<String> onSelect;
  final VoidCallback onToggleSidebar;

  @override
  Widget build(BuildContext context) => Container(
        width: 64,
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          children: [
            const SizedBox(height: 8),
            const BizFloMark(size: 34),
            IconButton(
              tooltip: 'Collapse or expand sidebar',
              onPressed: onToggleSidebar,
              icon: const Icon(Icons.menu_open, size: 19),
            ),
            const SizedBox(height: 8),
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
                        color: workspace == item.label ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurfaceVariant,
                        style: IconButton.styleFrom(
                          backgroundColor: workspace == item.label ? Theme.of(context).colorScheme.primaryContainer : Colors.transparent,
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
    required this.onSwitchOrganisation,
  });
  final String workspace;
  final String page;
  final ValueChanged<String> onWorkspace;
  final ValueChanged<String> onPage;
  final VoidCallback onSignOut;
  final VoidCallback onSwitchOrganisation;

  @override
  Widget build(BuildContext context) {
    final items = workspace == 'Overview'
        ? <_NavItem>[_NavItem('Home', Icons.home_outlined)]
        : workspace == 'Sales'
            ? <_NavItem>[
                _NavItem('Customers', Icons.people_outline),
                _NavItem('Sales Invoice', Icons.receipt_long_outlined),
              ]
            : workspace == 'Purchases'
                ? <_NavItem>[
                    _NavItem('Suppliers', Icons.local_shipping_outlined),
                    _NavItem('Purchase Invoice', Icons.description_outlined),
                  ]
                : workspace == 'Stock'
                    ? <_NavItem>[
                        _NavItem('Products', Icons.inventory_2_outlined),
                        _NavItem('Warehouses', Icons.warehouse_outlined),
                        _NavItem('Stock On Hand', Icons.inventory_outlined),
                        _NavItem('Stock Movements', Icons.swap_vert),
                      ]
                : workspace == 'Accounting'
                    ? _accountingNav
                    : workspace == 'Budgeting'
                        ? <_NavItem>[_NavItem('Budget', Icons.pie_chart_outline)]
                        : <_NavItem>[
                            _NavItem('Users & Access', Icons.manage_accounts_outlined),
                            _NavItem('Fiscal Year', Icons.calendar_month_outlined),
                            _NavItem('Accounting Period', Icons.event_note_outlined),
                          ];
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        children: [
          PopupMenuButton<String>(
            tooltip: 'Choose workspace',
            onSelected: onWorkspace,
            itemBuilder: (_) => _workspaces
                .map((item) => PopupMenuItem<String>(
                      value: item.label,
                      child: Row(children: [
                        Icon(item.icon, size: 18),
                        const SizedBox(width: 10),
                        Text(item.label),
                      ]),
                    ))
                .toList(),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Icon(Icons.apps_outlined, size: 22),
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
            color: Theme.of(context).colorScheme.surface,
            child: Column(children: [
              IconButton(
                tooltip: 'Switch organisation',
                onPressed: onSwitchOrganisation,
                icon: const Icon(Icons.swap_horiz, size: 19),
              ),
              IconButton(
                tooltip: 'Sign out',
                onPressed: onSignOut,
                icon: const Icon(Icons.logout, size: 19),
              ),
            ]),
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
              color: selected ? Theme.of(context).colorScheme.primaryContainer : Colors.transparent,
              border: selected ? Border.all(color: Theme.of(context).colorScheme.outlineVariant) : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: item.children.isNotEmpty ? () => onChild(item.children.first) : onTap,
              child: Row(
                children: [
                  Expanded(
                    child: Tooltip(
                      message: item.label,
                      child: Center(
                        child: Icon(item.icon, size: 19, color: selected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                  if (item.children.isNotEmpty)
                    Icon(expanded ? Icons.expand_more : Icons.chevron_right, size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
          if (expanded)
            for (final child in item.children)
              InkWell(
                onTap: () => onChild(child),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Tooltip(
                    message: child,
                    child: Center(
                      child: Icon(
                        child == 'General Ledger' ? Icons.menu_book_outlined
                            : child == 'Trial Balance' ? Icons.balance_outlined
                            : child == 'Profit and Loss' ? Icons.show_chart
                            : Icons.account_balance_outlined,
                        size: 16,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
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
                      Text('Overview', style: Theme.of(context).textTheme.headlineMedium),
                      const SizedBox(height: 16),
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
