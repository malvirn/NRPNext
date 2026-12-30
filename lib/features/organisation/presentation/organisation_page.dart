import 'package:flutter/material.dart';

import '../../auth/data/auth_repository.dart';
import '../../auth/presentation/login_page.dart';
import '../../dashboard/presentation/dashboard_page.dart';
import '../data/organisation_repository.dart';

class OrganisationPage extends StatefulWidget {
  const OrganisationPage({super.key});

  @override
  State<OrganisationPage> createState() => _OrganisationPageState();
}

class _OrganisationPageState extends State<OrganisationPage> {
  final _repository = OrganisationRepository();
  late Future<List<Map<String, dynamic>>> _organisations;
  bool _opening = false;
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    _loadOrganisations();
  }

  void _loadOrganisations() {
    _organisations = _repository.myOrganisations();
  }

  Future<void> _refresh() async {
    setState(_loadOrganisations);
    await _organisations;
  }


  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    try {
      await AuthRepository().signOut();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not sign out: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<void> _createOrganisation() async {
    final nameController = TextEditingController();
    final currencyController = TextEditingController(text: 'USD');
    final formKey = GlobalKey<FormState>();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create your organisation'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameController,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Organisation name'),
                validator: (value) => value == null || value.trim().length < 2
                    ? 'Enter at least 2 characters'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: currencyController,
                textCapitalization: TextCapitalization.characters,
                maxLength: 3,
                decoration: const InputDecoration(labelText: 'Base currency'),
                validator: (value) => value == null ||
                        !RegExp(r'^[A-Za-z]{3}
    if (_opening) return;
    final organisation = row['organizations'];
    if (organisation is! Map<String, dynamic>) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Organisation details are unavailable.')),
      );
      return;
    }
    final organisationId = organisation['id'] as String?;
    if (organisationId == null) return;

    setState(() => _opening = true);
    try {
      final permissions =
          await _repository.permissionsForOrganisation(organisationId);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => DashboardPage(
            organisation: organisation,
            permissions: permissions,
            onSwitchOrganisation: (dashboardContext) {
              Navigator.of(dashboardContext).pushReplacement(
                MaterialPageRoute(
                    builder: (_) => const OrganisationPage()),
              );
            },
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open workspace: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Choose organisation'),
          actions: [
            IconButton(
              tooltip: 'Refresh organisations',
              onPressed: _opening ? null : () => _refresh(),
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: 'Sign out',
              onPressed: _signingOut ? null : _signOut,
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
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.cloud_off_outlined, size: 42),
                          const SizedBox(height: 12),
                          const Text('Could not load your organisations.'),
                          const SizedBox(height: 8),
                          Text(snapshot.error.toString(),
                              textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () => _refresh(),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Try again'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final organisations = snapshot.data ?? [];
                if (organisations.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.business_outlined, size: 52),
                            const SizedBox(height: 16),
                            Text(
                              'Welcome to ZimBrain ERP',
                              style: Theme.of(context).textTheme.headlineSmall,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'You are signed in, but this account has no organisation yet. Create your organisation to get started.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 20),
                            FilledButton.icon(
                              onPressed: _opening ? null : _createOrganisation,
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
                      const SizedBox(height: 6),
                      const Text('Choose the organisation you want to work in.'),
                      const SizedBox(height: 18),
                      ...organisations.map((row) {
                        final organisation =
                            row['organizations'] as Map<String, dynamic>?;
                        final name =
                            organisation?['name'] as String? ?? 'Organisation';
                        final currency =
                            organisation?['base_currency'] as String? ?? '';
                        return Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 10),
                            leading: const CircleAvatar(
                              child: Icon(Icons.business_outlined),
                            ),
                            title: Text(name),
                            subtitle: Text(currency),
                            trailing:
                                const Icon(Icons.arrow_forward_ios, size: 16),
                            onTap: _opening ? null : () => _openOrganisation(row),
                          ),
                        );
                      }),
                    ],
                  ),
                );
              },
            ),
            if (_opening)
              const Positioned.fill(
                child: ColoredBox(
                  color: Color(0x55000000),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
          ],
        ),
      );
}
).hasMatch(value.trim())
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
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, [
                  nameController.text.trim(),
                  currencyController.text.trim().toUpperCase(),
                ]);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    nameController.dispose();
    currencyController.dispose();
    if (values == null || !mounted) return;
    setState(() => _opening = true);
    try {
      await _repository.createOrganisation(
        name: values[0],
        baseCurrency: values[1],
      );
      if (!mounted) return;
      setState(_loadOrganisations);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Organisation created.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not create organisation: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openOrganisation(Map<String, dynamic> row) async {
    if (_opening) return;
    final organisation = row['organizations'];
    if (organisation is! Map<String, dynamic>) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Organisation details are unavailable.')),
      );
      return;
    }
    final organisationId = organisation['id'] as String?;
    if (organisationId == null) return;

    setState(() => _opening = true);
    try {
      final permissions =
          await _repository.permissionsForOrganisation(organisationId);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => DashboardPage(
            organisation: organisation,
            permissions: permissions,
            onSwitchOrganisation: (dashboardContext) {
              Navigator.of(dashboardContext).pushReplacement(
                MaterialPageRoute(
                    builder: (_) => const OrganisationPage()),
              );
            },
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open workspace: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Choose organisation'),
          actions: [
            IconButton(
              tooltip: 'Refresh organisations',
              onPressed: _opening ? null : () => _refresh(),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Stack(
          children: [
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _organisations,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.cloud_off_outlined, size: 42),
                          const SizedBox(height: 12),
                          const Text('Could not load your organisations.'),
                          const SizedBox(height: 8),
                          Text(snapshot.error.toString(),
                              textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () => _refresh(),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Try again'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final organisations = snapshot.data ?? [];
                if (organisations.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No active organisation is linked to this account. '
                        'Ask an organisation owner to invite you.',
                        textAlign: TextAlign.center,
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
                      const SizedBox(height: 6),
                      const Text('Choose the organisation you want to work in.'),
                      const SizedBox(height: 18),
                      ...organisations.map((row) {
                        final organisation =
                            row['organizations'] as Map<String, dynamic>?;
                        final name =
                            organisation?['name'] as String? ?? 'Organisation';
                        final currency =
                            organisation?['base_currency'] as String? ?? '';
                        return Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 10),
                            leading: const CircleAvatar(
                              child: Icon(Icons.business_outlined),
                            ),
                            title: Text(name),
                            subtitle: Text(currency),
                            trailing:
                                const Icon(Icons.arrow_forward_ios, size: 16),
                            onTap: _opening ? null : () => _openOrganisation(row),
                          ),
                        );
                      }),
                    ],
                  ),
                );
              },
            ),
            if (_opening)
              const Positioned.fill(
                child: ColoredBox(
                  color: Color(0x55000000),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
          ],
        ),
      );
}
