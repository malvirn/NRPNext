import 'package:flutter/material.dart';

import 'bizflo_mark.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const developerName = 'Malvirn Gomo';
  static const developerEmail = 'malvirngomo8@gmail.com';
  static const developerPhone = '+263711478580';

  Widget _detail(IconData icon, String label, String value) => ListTile(
        leading: Icon(icon),
        title: Text(label),
        subtitle: SelectableText(value),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('About')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const BizFloMark(size: 64),
                      const SizedBox(height: 12),
                      Text('BizFlo ERP', style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 4),
                      const Text('Your Business. Connected. In Control.', textAlign: TextAlign.center),
                      const SizedBox(height: 20),
                      _detail(Icons.person_outline, 'Developer', developerName),
                      _detail(Icons.email_outlined, 'Email', developerEmail),
                      _detail(Icons.phone_outlined, 'Phone', developerPhone),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
