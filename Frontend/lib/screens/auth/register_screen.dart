import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../widgets/auth_scaffold.dart';
import '../../widgets/feedback.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _otp = TextEditingController();
  bool _loading = false;
  bool _awaitingOtp = false;
  String? _devOtp;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    _otp.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      final result = await widget.controller.register(
        _email.text,
        _password.text,
      );
      setState(() {
        _awaitingOtp = true;
        _devOtp = result['dev_otp']?.toString();
      });
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verify() async {
    if (_otp.text.trim().length != 6) {
      showError(context, 'Informe o código de seis dígitos.');
      return;
    }
    setState(() => _loading = true);
    try {
      await widget.controller.verifyOtp(_email.text, _otp.text);
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resend() async {
    try {
      final result = await widget.controller.api.resendOtp(_email.text);
      setState(() => _devOtp = result['dev_otp']?.toString());
      if (mounted) showSuccess(context, 'Novo código enviado.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_awaitingOtp) {
      return AuthScaffold(
        title: 'Verifique seu e-mail',
        subtitle: 'Enviamos um código para ${_email.text}',
        icon: Icons.mark_email_read_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_devOtp != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Ambiente local: use o código $_devOtp.',
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _otp,
              autofocus: true,
              maxLength: 6,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 24,
                letterSpacing: 10,
                fontWeight: FontWeight.w700,
              ),
              decoration: const InputDecoration(
                labelText: 'Código de verificação',
                counterText: '',
              ),
              onSubmitted: (_) => _verify(),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _loading ? null : _verify,
              child: _loading
                  ? const CircularProgressIndicator()
                  : const Text('Verificar'),
            ),
            TextButton(
              onPressed: _resend,
              child: const Text('Reenviar código'),
            ),
          ],
        ),
      );
    }

    return AuthScaffold(
      title: 'Crie sua conta',
      subtitle: 'Comece a organizar sua produção',
      icon: Icons.person_add_alt_1,
      footer: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('Já tem conta? '),
          TextButton(
            onPressed: () => Navigator.pushReplacementNamed(context, '/login'),
            child: const Text('Entrar'),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'E-mail',
                prefixIcon: Icon(Icons.mail_outline),
              ),
              validator: (value) => value?.contains('@') == true
                  ? null
                  : 'Informe um e-mail válido.',
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Senha',
                prefixIcon: Icon(Icons.lock_outline),
              ),
              validator: (value) => (value?.length ?? 0) >= 8
                  ? null
                  : 'Use pelo menos 8 caracteres.',
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _confirmation,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Confirmar senha',
                prefixIcon: Icon(Icons.lock_outline),
              ),
              validator: (value) =>
                  value == _password.text ? null : 'As senhas não coincidem.',
              onFieldSubmitted: (_) => _register(),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _loading ? null : _register,
              child: _loading
                  ? const CircularProgressIndicator()
                  : const Text('Criar conta'),
            ),
          ],
        ),
      ),
    );
  }
}
