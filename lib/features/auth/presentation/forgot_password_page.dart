import 'package:flutter/material.dart';

import '../../../core/friendly_error.dart';
import '../data/auth_repository.dart';

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final _email = TextEditingController();
  bool _sent = false;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _sendLink() async {
    if (!_email.text.trim().contains('@')) {
      setState(() => _message = 'Enter a valid email address.');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      await AuthRepository().requestPasswordReset(_email.text.trim());
      if (mounted) setState(() {
        _sent = true;
        _message = 'If an account exists for this address, a secure password reset link has been sent.';
      });
    } catch (error) {
      if (mounted) setState(() => _message = friendlyErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reset password')),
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
                      const Icon(Icons.lock_reset_outlined, size: 52),
                      const SizedBox(height: 16),
                      Text('Recover your account',
                          style: Theme.of(context).textTheme.headlineSmall,
                          textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      Text(
                        _sent
                            ? 'Open the email link on this device. You will choose a new password on the secure BizFlo page.'
                            : 'Enter your account email and we will send you a secure password reset link.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: _email,
                        enabled: !_sent && !_busy,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(labelText: 'Email address'),
                      ),
                      if (_message != null) ...[
                        const SizedBox(height: 14),
                        Text(_message!, textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: _busy ? null : _sent ? null : _sendLink,
                        child: Text(_busy ? 'Sending...' : 'Send reset link'),
                      ),
                      if (_sent)
                        TextButton(
                          onPressed: _busy ? null : _sendLink,
                          child: const Text('Send another link'),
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
