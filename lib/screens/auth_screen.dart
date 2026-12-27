import 'package:material_ui/material_ui.dart';

import '../data/account_controller.dart';
import '../data/api_client.dart';
import 'onboarding_screen.dart';

/// Login / register form. Pops with `true` on success (after first-time setup
/// for newly created accounts).
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.controller});

  final AccountController controller;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _displayName = TextEditingController();

  bool _registering = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _displayName.dispose();
    super.dispose();
  }

  static String? validateUsername(String? value) {
    final String v = (value ?? '').trim();
    if (!RegExp(r'^[A-Za-z0-9_]{3,24}$').hasMatch(v)) {
      return '3-24 characters: letters, numbers, underscore';
    }
    return null;
  }

  static String? validatePassword(String? value) {
    if ((value ?? '').length < 8) return 'At least 8 characters';
    return null;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final String name = _username.text.trim();
      if (_registering) {
        await widget.controller.register(name, _password.text,
            displayName: _displayName.text.trim());
        if (!mounted) return;
        await Navigator.of(context).pushReplacement<bool, bool>(
          MaterialPageRoute<bool>(
            builder: (_) => OnboardingScreen(controller: widget.controller),
          ),
        );
        return;
      }
      await widget.controller.login(name, _password.text);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_registering ? 'Create account' : 'Sign in')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: <Widget>[
                TextFormField(
                  key: const Key('auth_username'),
                  controller: _username,
                  decoration: const InputDecoration(labelText: 'Username'),
                  autocorrect: false,
                  validator: validateUsername,
                ),
                if (_registering)
                  TextFormField(
                    key: const Key('auth_display_name'),
                    controller: _displayName,
                    decoration:
                        const InputDecoration(labelText: 'Display name (optional)'),
                  ),
                TextFormField(
                  key: const Key('auth_password'),
                  controller: _password,
                  decoration: const InputDecoration(labelText: 'Password'),
                  obscureText: true,
                  validator: validatePassword,
                  onFieldSubmitted: (_) => _submit(),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!,
                        key: const Key('auth_error'),
                        style: const TextStyle(color: Colors.redAccent)),
                  ),
                const SizedBox(height: 20),
                FilledButton(
                  key: const Key('auth_submit'),
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_registering ? 'Create account' : 'Sign in'),
                ),
                TextButton(
                  key: const Key('auth_toggle'),
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _registering = !_registering;
                            _error = null;
                          }),
                  child: Text(_registering
                      ? 'Have an account? Sign in'
                      : 'New here? Create an account'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
