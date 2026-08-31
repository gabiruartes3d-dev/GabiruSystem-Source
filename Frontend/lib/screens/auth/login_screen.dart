import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_controller.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/feedback.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _biometricLoading = false;
  bool _checkingBiometrics = true;
  bool _useBiometrics = false;
  bool _obscure = true;
  bool _autoPrompted = false;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    _email.text = widget.controller.biometricEmail ?? '';
    _useBiometrics = widget.controller.biometricEnabled;
    widget.controller.addListener(_handleAuthenticationChanged);
    unawaited(_prepareBiometrics());
  }

  Future<void> _prepareBiometrics() async {
    await widget.controller.refreshBiometricAvailability();
    if (!mounted) return;
    setState(() {
      _checkingBiometrics = false;
      if (!widget.controller.biometricAvailable) _useBiometrics = false;
    });
    if (widget.controller.canLoginWithBiometrics && !_autoPrompted) {
      _autoPrompted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_biometricLogin());
      });
    }
  }

  void _handleAuthenticationChanged() {
    if (!mounted || !widget.controller.isAuthenticated) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.popUntil(context, (route) => route.isFirst);
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleAuthenticationChanged);
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);
    final requestedBiometrics = _isAndroid && _useBiometrics;
    try {
      final activated = await widget.controller.login(
        _email.text,
        _password.text,
        enableBiometrics: requestedBiometrics,
      );
      if (requestedBiometrics && !activated && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Login realizado. A digital não foi ativada; tente novamente no próximo acesso.',
            ),
          ),
        );
      }
      if (mounted) Navigator.popUntil(context, (route) => route.isFirst);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _biometricLogin() async {
    if (_biometricLoading || !widget.controller.canLoginWithBiometrics) return;
    setState(() => _biometricLoading = true);
    try {
      final authenticated = await widget.controller.loginWithBiometrics();
      if (authenticated && mounted) {
        Navigator.popUntil(context, (route) => route.isFirst);
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _biometricLoading = false);
    }
  }

  Future<void> _google() async {
    final returnUrl = _isAndroid
        ? 'gabirusystem://oauth/callback'
        : kIsWeb
        ? Uri.base.toString()
        : Uri.base.origin;
    final opened = await launchUrl(
      widget.controller.api.googleLoginUri(returnUrl, android: _isAndroid),
      mode: _isAndroid
          ? LaunchMode.externalApplication
          : LaunchMode.platformDefault,
      webOnlyWindowName: kIsWeb ? '_self' : null,
    );
    if (!opened && mounted) {
      showError(context, 'Não foi possível abrir o login do Google.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF07172D),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF07172D), Color(0xFF0D2E52), Color(0xFF07101F)],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: wide ? 36 : 18,
                  vertical: wide ? 34 : 20,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight - (wide ? 68 : 40),
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1080),
                      child: wide
                          ? Row(
                              children: [
                                const Expanded(child: _BrandPanel()),
                                const SizedBox(width: 44),
                                SizedBox(
                                  width: 470,
                                  child: _loginCard(context, colors),
                                ),
                              ],
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const BrandLogo(height: 126),
                                const SizedBox(height: 18),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 480,
                                  ),
                                  child: _loginCard(context, colors),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _loginCard(BuildContext context, ColorScheme colors) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      color: dark ? const Color(0xFF151A23) : Colors.white,
      elevation: 18,
      shadowColor: Colors.black.withValues(alpha: .26),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).width < 430 ? 22 : 32,
        ),
        child: AutofillGroup(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.controller.canLoginWithBiometrics
                                ? 'Acesso protegido'
                                : 'Bem-vindo de volta',
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            widget.controller.canLoginWithBiometrics
                                ? 'Confirme sua identidade ou entre com sua senha.'
                                : 'Entre para acompanhar produção, custos e vendas.',
                            style: TextStyle(
                              height: 1.4,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (Navigator.canPop(context))
                      IconButton(
                        onPressed: () => Navigator.maybePop(context),
                        tooltip: 'Voltar',
                        icon: const Icon(Icons.close),
                      ),
                  ],
                ),
                if (widget.controller.canLoginWithBiometrics) ...[
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _biometricLoading ? null : _biometricLogin,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                      backgroundColor: const Color(0xFF0D6EA8),
                      foregroundColor: Colors.white,
                    ),
                    icon: _biometricLoading
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.fingerprint, size: 26),
                    label: Text(
                      widget.controller.biometricEmail?.isNotEmpty == true
                          ? 'Entrar com digital'
                          : 'Usar minha digital',
                    ),
                  ),
                  const _DividerLabel('ou use sua senha'),
                ] else ...[
                  const SizedBox(height: 24),
                ],
                if (kIsWeb || _isAndroid) ...[
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _google,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                    icon: const Icon(Icons.g_mobiledata, size: 28),
                    label: const Text('Continuar com Google'),
                  ),
                  const _DividerLabel('ou entre com seu e-mail'),
                ],
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(
                    labelText: 'E-mail',
                    hintText: 'voce@empresa.com',
                    prefixIcon: Icon(Icons.mail_outline),
                  ),
                  validator: (value) => value?.contains('@') == true
                      ? null
                      : 'Informe um e-mail válido.',
                ),
                const SizedBox(height: 15),
                TextFormField(
                  controller: _password,
                  obscureText: _obscure,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: 'Senha',
                    hintText: 'Digite sua senha',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscure = !_obscure),
                      tooltip: _obscure ? 'Mostrar senha' : 'Ocultar senha',
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (value) =>
                      value?.isNotEmpty == true ? null : 'Informe sua senha.',
                  onFieldSubmitted: (_) => _submit(),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () =>
                        Navigator.pushNamed(context, '/forgot-password'),
                    child: const Text('Esqueci minha senha'),
                  ),
                ),
                if (_isAndroid) _biometricPreference(colors),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _loading ? null : _submit,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: const Color(0xFF0D6EA8),
                    foregroundColor: Colors.white,
                  ),
                  iconAlignment: IconAlignment.end,
                  icon: _loading
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.arrow_forward, size: 19),
                  label: const Text('Entrar no sistema'),
                ),
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Ainda não tem conta?',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                    TextButton(
                      onPressed: () =>
                          Navigator.pushReplacementNamed(context, '/register'),
                      child: const Text('Criar conta'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _biometricPreference(ColorScheme colors) {
    if (_checkingBiometrics) {
      return const LinearProgressIndicator(minHeight: 2);
    }
    if (!widget.controller.biometricAvailable) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: .5),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.fingerprint, color: colors.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Para usar a digital, cadastre uma biometria nas configurações do Android.',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return SwitchListTile.adaptive(
      value: _useBiometrics,
      onChanged: (value) => setState(() => _useBiometrics = value),
      contentPadding: EdgeInsets.zero,
      secondary: const Icon(Icons.fingerprint),
      title: const Text(
        'Ativar entrada com digital',
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      subtitle: const Text(
        'Você confirmará a digital depois deste login.',
        style: TextStyle(fontSize: 11),
      ),
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      BrandLogo(height: 220),
      SizedBox(height: 26),
      Text(
        'Sua produção 3D\nsob controle.',
        style: TextStyle(
          color: Colors.white,
          fontSize: 42,
          height: 1.08,
          fontWeight: FontWeight.w800,
        ),
      ),
      SizedBox(height: 18),
      SizedBox(
        width: 450,
        child: Text(
          'Produtos, equipamentos, orçamentos, estoque e financeiro em um único sistema.',
          style: TextStyle(color: Color(0xFFC4D8EB), fontSize: 17, height: 1.5),
        ),
      ),
    ],
  );
}

class _DividerLabel extends StatelessWidget {
  const _DividerLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 19),
    child: Row(
      children: [
        const Expanded(child: Divider()),
        Flexible(
          flex: 5,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        const Expanded(child: Divider()),
      ],
    ),
  );
}
