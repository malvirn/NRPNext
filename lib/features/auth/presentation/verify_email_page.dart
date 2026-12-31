import 'package:flutter/material.dart';

import '../../../core/friendly_error.dart';

import '../data/auth_repository.dart';

class VerifyEmailPage extends StatefulWidget {
  const VerifyEmailPage({super.key, required this.email});
  final String email;

  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() { _code.dispose(); super.dispose(); }

  Future<void> _verify() async {
    if (_code.text.trim().length < 6) {
      setState(() => _error = 'Enter the verification code from your email.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await AuthRepository().verifySignUpCode(email: widget.email, code: _code.text);
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (error) {
      if (mounted) setState(() => _error = friendlyErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    setState(() { _busy = true; _error = null; });
    try {
      await AuthRepository().resendSignUpCode(widget.email);
      if (mounted) setState(() => _error = 'A new code has been sent to your email.');
    } catch (error) {
      if (mounted) setState(() => _error = friendlyErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Verify email')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.mark_email_read_outlined, size: 48),
                  const SizedBox(height: 16),
                  Text('Check your inbox', style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text('Enter the verification code sent to ${widget.email}.', textAlign: TextAlign.center),
                  const SizedBox(height: 22),
                  TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    maxLength: 8,
                    decoration: const InputDecoration(labelText: 'Email verification code', counterText: ''),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Colors.red)),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _busy ? null : _verify, child: const Text('Verify email')),
                  TextButton(onPressed: _busy ? null : _resend, child: const Text('Resend code')),
                ],
              ),
            ),
          ),
        ),
      );
}
