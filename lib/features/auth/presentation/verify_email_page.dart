import 'package:flutter/material.dart';

import '../data/auth_repository.dart';

class VerifyEmailPage extends StatefulWidget {
  const VerifyEmailPage({super.key, required this.email});
  final String email;

  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> {
  bool _busy = false;
  String? _message;
  bool _sent = false;

  Future<void> _resend() async {
    setState(() { _busy = true; _message = null; });
    try {
      await AuthRepository().resendSignUpLink(widget.email);
      if (mounted) setState(() {
        _sent = true;
        _message = 'A fresh confirmation link has been sent. Check your inbox and spam folder.';
      });
    } catch (_) {
      if (mounted) setState(() => _message =
          'We could not send the link. Check your connection and try again in a moment.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Confirm your email')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.mark_email_read_outlined, size: 52),
                      const SizedBox(height: 18),
                      Text('Check your inbox',
                          style: Theme.of(context).textTheme.headlineSmall,
                          textAlign: TextAlign.center),
                      const SizedBox(height: 10),
                      Text(
                        'We sent a confirmation link to ${widget.email}. Open it on this device to confirm your account and return to BizFlo.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 18),
                      if (_message != null)
                        Text(_message!, textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall),
                      FilledButton(
                        onPressed: _busy ? null : _resend,
                        child: Text(_busy ? 'Sending...' : _sent ? 'Resend confirmation link' : 'Send confirmation link again'),
                      ),
                      TextButton(
                        onPressed: _busy ? null : () => Navigator.of(context).pop(),
                        child: const Text('Back to sign in'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
