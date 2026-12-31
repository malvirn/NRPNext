import 'package:flutter/material.dart';

import '../../../core/widgets/bizflo_states.dart';

import '../../auth/data/auth_repository.dart';
import '../../auth/presentation/login_page.dart';
import '../../dashboard/presentation/dashboard_page.dart';
import '../data/organisation_repository.dart';
import '../../../core/widgets/about_page.dart';

class OrganisationPage extends StatefulWidget {
  const OrganisationPage({super.key, this.autoOpenSingleOrganisation = true});

  final bool autoOpenSingleOrganisation;

  @override
  State<OrganisationPage> createState() => _OrganisationPageState();
}

class _OrganisationPageState extends State<OrganisationPage> {
  final _repository = OrganisationRepository();
  late Future<List<Map<String, dynamic>>> _organisations;
  bool _busy = false;
  late bool _autoOpened = !widget.autoOpenSingleOrganisation;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _organisations = _repository.myOrganisations();
  }

  Future<void> _refresh() async {
    setState(_load);
    await _organisations;
  }

  Future<void> _signOut() async {
    setState(() => _busy = true);
    try {
      await AuthRepository().signOut();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
    } catch (error) {
      if (mounted) _message('Could not sign out. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _createOrganisation() async {
    final name = TextEditingController();
    final currency = TextEditingController(text: 'USD');
    final form = GlobalKey<FormState>();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
    insetPadding: MediaQuery.sizeOf(context).width < 600
        ? EdgeInsets.zero
        : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    scrollable: true,
        title: const Text('Create organisation'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Organisation name'),
                validator: (value) => value == null || value.trim().length < 2
                    ? 'Enter at least 2 characters'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: currency,
                maxLength: 3,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Base currency'),
                validator: (value) => value == null ||
                        !RegExp(r'^[A-Za-z]{3}$').hasMatch(value.trim())
                    ? 'Enter a 3-letter currency code'
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialogContext, [
                  name.text.trim(),
                  currency.text.trim().toUpperCase(),
                ]);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    name.dispose();
    currency.dispose();
    if (values == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await _repository.createOrganisation(
        name: values[0],
        baseCurrency: values[1],
      );
      if (!mounted) return;
      setState(_load);
      _message('Organisation created. Open it to continue.');
    } catch (error) {
      if (mounted) _message('Could not create the organisation. Check the name and connection, then try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openOrganisation(Map<String, dynamic> row) async {
    final organisation = row['organizations'];
    if (organisation is! Map<String, dynamic>) {
      _message('Organisation details are unavailable.');
      return;
    }
    final id = organisation['id'] as String?;
    if (id == null) return;
    setState(() => _busy = true);
    try {
      final permissions = await _repository.permissionsForOrganisation(id);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => DashboardPage(
            organisation: organisation,
            permissions: permissions,
            onSwitchOrganisation: (dashboardContext) {
              Navigator.of(dashboardContext).pushReplacement(
                MaterialPageRoute(builder: (_) => const OrganisationPage(autoOpenSingleOrganisation: false)),
              );
            },
          ),
        ),
      );
    } catch (error) {
      if (mounted) _message('Could not open this organisation. Refresh and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Choose organisation'),
        actions: [
          IconButton(
            tooltip: 'About',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AboutPage())),
            icon: const Icon(Icons.info_outline),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: _busy ? null : _signOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Stack(
        children: [
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _organisations,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const BizFloLoadingState(rows: 3);
              }
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined, size: 44),
                        const SizedBox(height: 12),
                        const Text('Could not load organisations.'),
                        const SizedBox(height: 8),
                        const Text('Check your connection and try again. If the problem continues, sign out and back in.',
                            textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final rows = snapshot.data ?? [];
              if (rows.length == 1 && !_autoOpened) {
                _autoOpened = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _openOrganisation(rows.first);
                });
                return const Center(child: CircularProgressIndicator());
              }
              if (rows.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.business_outlined, size: 56),
                          const SizedBox(height: 18),
                          Text('Welcome to BizFlo ERP',
                              style: Theme.of(context).textTheme.headlineSmall),
                          const SizedBox(height: 8),
                          const Text(
                            'Your account is signed in. Create your organisation to open your ERP home page.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed: _busy ? null : _createOrganisation,
                            icon: const Icon(Icons.add_business),
                            label: const Text('Create organisation'),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text('Your workspaces',
                        style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 8),
                    const Text('Choose the organisation you want to work in.'),
                    const SizedBox(height: 16),
                    ...rows.map((row) {
                      final organisation =
                          row['organizations'] as Map<String, dynamic>?;
                      return Card(
                        child: ListTile(
                          leading: const CircleAvatar(
                            child: Icon(Icons.business_outlined),
                          ),
                          title: Text(organisation?['name'] as String? ??
                              'Organisation'),
                          subtitle: Text(
                              organisation?['base_currency'] as String? ?? ''),
                          trailing:
                              const Icon(Icons.arrow_forward_ios, size: 16),
                          onTap:
                              _busy ? null : () => _openOrganisation(row),
                        ),
                      );
                    }),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _createOrganisation,
                      icon: const Icon(Icons.add_business),
                      label: const Text('Add organisation'),
                    ),
                  ],
                ),
              );
            },
          ),
          if (_busy)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x33000000),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }
}
