import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/friendly_error.dart';

import '../../auth/data/auth_repository.dart';
import '../../../core/widgets/bizflo_mark.dart';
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
import '../../automotive/presentation/automotive_pages.dart';

class _NavItem {
  const _NavItem(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _categories = <String, List<_NavItem>>{
  'Overview': [
    _NavItem('Home', CupertinoIcons.house),
  ],
  'Sales': [
    _NavItem('Customers', CupertinoIcons.person_2),
    _NavItem('Vehicles', CupertinoIcons.car),
    _NavItem('Sales Invoice', CupertinoIcons.doc_text),
  ],
  'Purchases': [
    _NavItem('Suppliers', CupertinoIcons.cube_box),
    _NavItem('Purchase Invoice', CupertinoIcons.cart),
  ],
  'Stock': [
    _NavItem('Parts Catalogue', CupertinoIcons.wrench),
    _NavItem('Products', CupertinoIcons.tag),
    _NavItem('Warehouses', CupertinoIcons.building_2_fill),
    _NavItem('Stock On Hand', CupertinoIcons.square_stack_3d_up),
    _NavItem('Stock Movements', CupertinoIcons.arrow_right_arrow_left),
  ],
  'Accounting': [
    _NavItem('Chart of Accounts', CupertinoIcons.list_bullet_indent),
    _NavItem('Journal Entry', CupertinoIcons.square_pencil),
    _NavItem('General Ledger', CupertinoIcons.book),
    _NavItem('Trial Balance', CupertinoIcons.equal_square),
    _NavItem('Profit and Loss', CupertinoIcons.graph_square),
    _NavItem('Balance Sheet', CupertinoIcons.chart_bar_square),
  ],
  'Budgeting': [
    _NavItem('Budget', CupertinoIcons.chart_pie),
  ],
  'Setup': [
    _NavItem('Users & Access', CupertinoIcons.person_crop_circle_badge_checkmark),
    _NavItem('Fiscal Year', CupertinoIcons.calendar),
    _NavItem('Accounting Period', CupertinoIcons.clock),
  ],
};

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
      extendBody: true,
      drawer: compact
          ? Drawer(
              width: 272,
              backgroundColor: Colors.transparent,
              child: SafeArea(
                child: _SideNavigation(
                  page: _page,
                  onPage: (v) { _selectPage(v); Navigator.pop(context); },
                  onSignOut: () => _signOut(context),
                  onSwitchOrganisation: () => widget.onSwitchOrganisation(context),
                ),
              ),
            )
          : null,
      bottomNavigationBar: _GlassFooterBar(
        atHome: _page == 'Home',
        onHome: () => _selectPage('Home'),
        onSearch: () => _showSearch(context),
        onNotifications: () => _showNotifications(context),
        onTheme: _toggleTheme,
      ),
      body: Stack(
        children: [
          const Positioned.fill(child: _Backdrop()),
          Builder(builder: (context) => SafeArea(
            top: false,
            child: Row(
        children: [
          if (!compact && !_sidebarCollapsed)
            SizedBox(
              width: 248,
              child: _SideNavigation(
                page: _page,
                onPage: _selectPage,
                onSignOut: () => _signOut(context),
                onSwitchOrganisation: () => widget.onSwitchOrganisation(context),
                onCollapse: () => setState(() => _sidebarCollapsed = true),
              ),
            ),
          Expanded(
            child: AnimatedSwitcher(
              duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
              child: KeyedSubtree(
                key: ValueKey(_page),
                child: _page == 'Customers'
                ? CustomerSupplierPage(organisationId: widget.organisation['id'] as String, purchase: false, permissions: widget.permissions)
                : _page == 'Vehicles'
                    ? AutomotiveVehiclesPage(organisationId: widget.organisation['id'] as String, permissions: widget.permissions)
                : _page == 'Parts Catalogue'
                    ? AutomotivePartsCataloguePage(
                        organisationId: widget.organisation['id'] as String,
                        currencyCode: widget.organisation['base_currency'] as String? ?? 'USD',
                        permissions: widget.permissions,
                        onManageProducts: () => _selectPage('Products'),
                      )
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
                    ? AutomotiveDashboardPage(
                        organisationId: widget.organisation['id'] as String,
                        organisationName: organisationName,
                        onOpen: _selectPage,
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ))),
          if (compact || _sidebarCollapsed)
            Positioned(
              top: 8,
              left: 8,
              child: SafeArea(
                child: Material(
                  color: Theme.of(context).colorScheme.surface.withValues(alpha: .88),
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: 'Open navigation',
                    onPressed: () => compact ? _scaffoldKey.currentState?.openDrawer() : setState(() => _sidebarCollapsed = false),
                    icon: const Icon(CupertinoIcons.line_horizontal_3),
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
      'Vehicles': 'Register each customer vehicle using its registration, make, model, year, VIN and engine number. Vehicles stay linked to their customer for future workshop history.',
      'Parts Catalogue': 'Search active parts by name, SKU, barcode or vehicle compatibility. Add make, model, year range and engine fitments to each product. Use Manage parts to maintain product prices and stock details.',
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
    final all = ['Home', 'Customers', 'Vehicles', 'Suppliers', 'Sales Invoice', 'Purchase Invoice', 'Parts Catalogue', 'Products', 'Warehouses', 'Stock On Hand', 'Stock Movements', 'Budgeting', 'Budget', 'Setup', 'Users & Access', 'Fiscal Year', 'Accounting Period', ..._categories['Accounting']!.map((e) => e.label)];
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

/// Frosted panel used by the sidebar and footer.
class _Glass extends StatelessWidget {
  const _Glass({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: .55),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: scheme.onSurface.withValues(alpha: .14)),
          ),
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    );
  }
}

/// Soft grey shapes so the glass has something to blur.
class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    Widget blob(Alignment at, double size) => Align(
          alignment: at,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(shape: BoxShape.circle, color: ink.withValues(alpha: .12)),
          ),
        );
    return IgnorePointer(
      child: Stack(children: [blob(Alignment.topLeft, 260), blob(Alignment.bottomLeft, 200), blob(Alignment.bottomRight, 240)]),
    );
  }
}

class _GlassFooterBar extends StatelessWidget {
  const _GlassFooterBar({required this.atHome, required this.onHome, required this.onSearch, required this.onNotifications, required this.onTheme});
  final bool atHome;
  final VoidCallback onHome;
  final VoidCallback onSearch;
  final VoidCallback onNotifications;
  final VoidCallback onTheme;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: _Glass(
          child: SizedBox(
            height: 60,
            child: Row(children: [
              _FooterAction(icon: atHome ? CupertinoIcons.house_fill : CupertinoIcons.house, label: 'Home', onTap: onHome),
              _FooterAction(icon: CupertinoIcons.search, label: 'Search', onTap: onSearch),
              _FooterAction(icon: CupertinoIcons.heart, label: 'Notifications', onTap: onNotifications),
              ValueListenableBuilder<ThemeMode>(
                valueListenable: BizFloTheme.mode,
                builder: (context, mode, _) => _FooterAction(
                  icon: mode == ThemeMode.dark
                      ? CupertinoIcons.moon
                      : mode == ThemeMode.light
                          ? CupertinoIcons.sun_max
                          : CupertinoIcons.circle_lefthalf_fill,
                  label: 'Theme',
                  onTap: onTheme,
                ),
              ),
            ]),
          ),
        ),
      );
}

class _FooterAction extends StatelessWidget {
  const _FooterAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Semantics(
          button: true,
          label: label,
          child: Tooltip(
            message: label,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Center(child: Icon(icon, size: 27, color: Theme.of(context).colorScheme.onSurface)),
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
                            backgroundColor: unread ? Theme.of(context).colorScheme.primaryContainer : Theme.of(context).colorScheme.surfaceContainerHighest,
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

class _SideNavigation extends StatelessWidget {
  const _SideNavigation({required this.page, required this.onPage, required this.onSignOut, required this.onSwitchOrganisation, this.onCollapse});
  final String page;
  final ValueChanged<String> onPage;
  final VoidCallback onSignOut;
  final VoidCallback onSwitchOrganisation;
  final VoidCallback? onCollapse;

  Widget _tile(BuildContext context, IconData icon, String label, VoidCallback onTap, {bool selected = false}) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.surface : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? scheme.onSurface : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Icon(icon, size: 21, color: color),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: TextStyle(color: color, fontWeight: selected ? FontWeight.w700 : FontWeight.w500))),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(8),
        child: _Glass(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(children: [
                const BizFloMark(size: 32),
                const SizedBox(width: 10),
                Expanded(child: Text('BizFlo', style: Theme.of(context).textTheme.titleLarge)),
                if (onCollapse != null) IconButton(tooltip: 'Hide sidebar', onPressed: onCollapse, icon: const Icon(CupertinoIcons.sidebar_left, size: 20)),
              ]),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final category in _categories.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
                      child: Text(category.key, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ),
                    for (final item in category.value) _tile(context, item.icon, item.label, () => onPage(item.label), selected: page == item.label),
                  ],
                ]),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(children: [
                _tile(context, CupertinoIcons.arrow_2_squarepath, 'Switch organisation', onSwitchOrganisation),
                _tile(context, CupertinoIcons.square_arrow_right, 'Sign out', onSignOut),
              ]),
            ),
          ]),
        ),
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
                      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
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
                      Icon(Icons.play_circle_fill, size: 40),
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
    return _SectionCard(title: 'Shortcuts', child: Wrap(spacing: 10, runSpacing: 10, children: names.map((name) => OutlinedButton.icon(onPressed: () => onOpen(name), icon: const Icon(Icons.open_in_new, size: 14), label: Text(name))).toList()));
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
