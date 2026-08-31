import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../widgets/auth_scaffold.dart';
import '../../widgets/feedback.dart';

class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({
    super.key,
    required this.controller,
    this.initialToken,
  });
  final AppController controller;
  final String? initialToken;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  late final TextEditingController _token;
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _token = TextEditingController(
      text: widget.initialToken ?? Uri.base.queryParameters['token'],
    );
  }

  @override
  void dispose() {
    _token.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_token.text.isEmpty ||
        _password.text.length < 8 ||
        _password.text != _confirmation.text) {
      showError(
        context,
        'Confira o token e informe duas senhas iguais com pelo menos 8 caracteres.',
      );
      return;
    }
    setState(() => _loading = true);
    try {
      await widget.controller.api.resetPassword(
        _token.text.trim(),
        _password.text,
      );
      if (!mounted) return;
      showSuccess(context, 'Senha alterada com sucesso.');
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/login',
        (route) => route.isFirst,
      );
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AuthScaffold(
    title: 'Nova senha',
    subtitle: 'Defina uma nova senha para sua conta',
    icon: Icons.password_outlined,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _token,
          decoration: const InputDecoration(
            labelText: 'Token de recuperação',
            prefixIcon: Icon(Icons.vpn_key_outlined),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _password,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Nova senha',
            prefixIcon: Icon(Icons.lock_outline),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _confirmation,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Confirmar senha',
            prefixIcon: Icon(Icons.lock_outline),
          ),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _loading ? null : _submit,
          child: _loading
              ? const CircularProgressIndicator()
              : const Text('Alterar senha'),
        ),
      ],
    ),
  );
}
