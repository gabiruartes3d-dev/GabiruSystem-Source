import 'package:flutter/material.dart';

import 'core/app_controller.dart';
import 'core/app_theme.dart';
import 'screens/auth/forgot_password_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/register_screen.dart';
import 'screens/auth/reset_password_screen.dart';
import 'screens/company_setup_screen.dart';
import 'screens/shell/app_shell.dart';
import 'widgets/keyboard_shortcuts.dart';

class GabiruApp extends StatelessWidget {
  const GabiruApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => MaterialApp(
        title: 'Gabiru System 3D',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: controller.darkMode ? ThemeMode.dark : ThemeMode.light,
        builder: (context, child) =>
            AppKeyboardBindings(child: child ?? const SizedBox.shrink()),
        home: _AppGate(controller: controller),
        routes: {
          '/login': (_) => LoginScreen(controller: controller),
          '/register': (_) => RegisterScreen(controller: controller),
          '/forgot-password': (_) =>
              ForgotPasswordScreen(controller: controller),
          '/reset-password': (_) => ResetPasswordScreen(controller: controller),
        },
      ),
    );
  }
}

class _AppGate extends StatelessWidget {
  const _AppGate({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.initializing) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (controller.requiresBiometricUnlock) {
      return LoginScreen(controller: controller);
    }
    if (!controller.isAuthenticated) {
      return LoginScreen(controller: controller);
    }
    if (controller.needsCompany) {
      return CompanySetupScreen(controller: controller);
    }
    return AppShell(controller: controller);
  }
}
