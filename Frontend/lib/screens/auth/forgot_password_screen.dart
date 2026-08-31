import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../widgets/auth_scaffold.dart';
import '../../widgets/feedback.dart';
import 'reset_password_screen.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _email = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_email.text.contains('@')) {
      showError(context, 'Informe um e-mail válido.');
      return;
    }
    setState(() => _loading = true);
    try {
      final result = await widget.controller.api.requestPasswordReset(
        _email.text.trim(),
      );
      if (!mounted) return;
      final devToken = result['dev_reset_token']?.toString();
      showSuccess(
        context,
        'Se o e-mail estiver cadastrado, enviaremos as instruções.',
      );
      if (devToken != null) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => ResetPasswordScreen(
              controller: widget.controller,
              initialToken: devToken,
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AuthScaffold(
    title: 'Recuperar senha',
    subtitle: 'Enviaremos as instruções para seu e-mail',
    icon: Icons.key_outlined,
    footer: TextButton(
      onPressed: () => Navigator.pushReplacementNamed(context, '/login'),
      child: const Text('Voltar para o login'),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'E-mail',
            prefixIcon: Icon(Icons.mail_outline),
          ),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _loading ? null : _submit,
          child: _loading
              ? const CircularProgressIndicator()
              : const Text('Enviar instruções'),
        ),
      ],
    ),
  );
}
