import 'package:flutter/material.dart';

import '../../../core/friendly_error.dart';

import '../data/auth_repository.dart';
import 'login_page.dart';

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _sent = false;
  bool _verified = false;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    if (!_email.text.contains('@')) {
      setState(() => _message = 'Enter a valid email address.');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      await AuthRepository().requestPasswordReset(_email.text);
      if (mounted) setState(() { _sent = true; _message = 'If an account exists for this email, a recovery code has been sent.'; });
    } catch (error) {
      if (mounted) setState(() => _message = 'We could not complete that request. Check your details and connection, then try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyCode() async {
    setState(() { _busy = true; _message = null; });
    try {
      await AuthRepository().verifyPasswordResetCode(email: _email.text, code: _code.text);
      if (mounted) setState(() { _verified = true; _message = 'Email verified. Choose a new password.'; });
    } catch (error) {
      if (mounted) setState(() => _message = friendlyErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePassword() async {
    if (_password.text.length < 8 || _password.text != _confirm.text) {
      setState(() => _message = 'Use at least 8 characters and make sure both passwords match.');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final auth = AuthRepository();
      await auth.updatePassword(_password.text);
      await auth.signOut();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password updated. Sign in with your new password.')));
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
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
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.lock_reset_outlined, size: 48),
                  const SizedBox(height: 14),
                  Text('Recover your account', style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
                  const SizedBox(height: 20),
                  TextField(controller: _email, enabled: !_sent, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email address')),
                  if (_sent && !_verified) ...[
                    const SizedBox(height: 12),
                    TextField(controller: _code, keyboardType: TextInputType.number, maxLength: 8, decoration: const InputDecoration(labelText: 'Recovery code', counterText: '')),
                  ],
                  if (_verified) ...[
                    const SizedBox(height: 12),
                    TextField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'New password')),
                    const SizedBox(height: 12),
                    TextField(controller: _confirm, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm new password')),
                  ],
                  if (_message != null) ...[
                    const SizedBox(height: 12),
                    Text(_message!, style: const TextStyle(fontSize: 13, color: Colors.blueGrey)),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _busy ? null : !_sent ? _sendCode : !_verified ? _verifyCode : _savePassword,
                    child: Text(!_sent ? 'Send recovery code' : !_verified ? 'Verify code' : 'Update password'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
