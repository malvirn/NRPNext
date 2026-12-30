import 'package:flutter/material.dart';

import '../data/organisation_repository.dart';

class OrganisationPage extends StatefulWidget {
  const OrganisationPage({super.key});

  @override
  State<OrganisationPage> createState() => _OrganisationPageState();
}

class _OrganisationPageState extends State<OrganisationPage> {
  late final Future<List<Map<String, dynamic>>> _organisations =
      OrganisationRepository().myOrganisations();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Choose organisation')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _organisations,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Could not load organisations: ${snapshot.error}'));
          }
          final organisations = snapshot.data ?? [];
          if (organisations.isEmpty) {
            return const Center(child: Text(
              'No active organisation is linked to this account.'));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: organisations.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final row = organisations[index];
              final org = row['organizations'] as Map<String, dynamic>;
              return Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.business)),
                  title: Text(org['name'] as String? ?? 'Organisation'),
                  subtitle: Text(org['base_currency'] as String? ?? ''),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(
                        'Selected ${org['name']}. Dashboard is the next milestone.')),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
