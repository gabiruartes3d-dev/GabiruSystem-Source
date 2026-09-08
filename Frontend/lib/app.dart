import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/app_controller.dart';
import 'core/app_theme.dart';
import 'experimental/experimental_registry.dart';
import 'screens/auth/forgot_password_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/register_screen.dart';
import 'screens/auth/reset_password_screen.dart';
import 'screens/company_setup_screen.dart';
import 'screens/shell/app_shell.dart';
import 'services/app_update_service.dart';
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
        builder: (context, child) {
          final scheme = Theme.of(context).colorScheme;
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              systemNavigationBarColor: scheme.surfaceContainer,
              systemNavigationBarDividerColor: scheme.surfaceContainer,
              systemNavigationBarIconBrightness: isDark
                  ? Brightness.light
                  : Brightness.dark,
              systemNavigationBarContrastEnforced: false,
            ),
            child: AppKeyboardBindings(child: child ?? const SizedBox.shrink()),
          );
        },
        home: _UpdateGate(
          controller: controller,
          child: _AppGate(controller: controller),
        ),
        routes: {
          ...experimentalRoutes(controller.api),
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

class _UpdateGate extends StatelessWidget {
  const _UpdateGate({required this.controller, required this.child});

  final AppController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller.updates,
    builder: (context, _) {
      final updates = controller.updates;
      final info = updates.available;
      if (!updates.mandatory || info == null) return child;

      final downloading =
          updates.phase == AppUpdatePhase.downloading ||
          updates.phase == AppUpdatePhase.validating;
      final ready = updates.phase == AppUpdatePhase.ready;
      final permissionRequired =
          updates.phase == AppUpdatePhase.permissionRequired;
      final busy = downloading || updates.phase == AppUpdatePhase.installing;
      final actionLabel = ready
          ? 'Instalar atualização'
          : permissionRequired
          ? 'Permitir instalação'
          : downloading
          ? 'Baixando atualização...'
          : 'Baixar atualização';

      return PopScope(
        canPop: false,
        child: Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Icon(
                            Icons.system_security_update_warning_outlined,
                            size: 54,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Atualização obrigatória',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'A versão ${info.versionName} é necessária para continuar usando o Gabiru System.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Versão instalada: ${updates.installedVersion}\nNova versão: ${info.versionName}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (info.releaseNotes.isNotEmpty) ...[
                            const SizedBox(height: 18),
                            const Text(
                              'Novidades',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 6),
                            ...info.releaseNotes.map((note) => Text('• $note')),
                          ],
                          if (downloading) ...[
                            const SizedBox(height: 18),
                            LinearProgressIndicator(
                              value: updates.progress > 0
                                  ? updates.progress.clamp(0.0, 1.0)
                                  : null,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              updates.downloadStatus.isNotEmpty
                                  ? updates.downloadStatus
                                  : 'Preparando o download...',
                              textAlign: TextAlign.center,
                            ),
                          ],
                          if (updates.error?.isNotEmpty == true) ...[
                            const SizedBox(height: 14),
                            Text(
                              'Não foi possível atualizar. Confira a conexão e tente novamente.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ],
                          const SizedBox(height: 22),
                          FilledButton.icon(
                            onPressed: busy
                                ? null
                                : () async {
                                    if (ready || permissionRequired) {
                                      await updates.install();
                                    } else if (updates.phase ==
                                        AppUpdatePhase.error) {
                                      await updates.check(force: true);
                                    } else {
                                      await updates.download();
                                    }
                                  },
                            icon: busy
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Icon(
                                    ready
                                        ? Icons.install_mobile_outlined
                                        : Icons.download_outlined,
                                  ),
                            label: Text(actionLabel),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _AppGate extends StatelessWidget {
  const _AppGate({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    late final Widget screen;
    late final String screenKey;
    if (controller.initializing) {
      screen = const Scaffold(body: Center(child: CircularProgressIndicator()));
      screenKey = 'initializing';
    } else if (controller.requiresBiometricUnlock ||
        !controller.isAuthenticated) {
      screen = LoginScreen(controller: controller);
      screenKey = 'login';
    } else if (controller.needsCompany) {
      screen = CompanySetupScreen(controller: controller);
      screenKey = 'company-setup';
    } else {
      screen = AppShell(controller: controller);
      screenKey = 'app-shell';
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: KeyedSubtree(key: ValueKey(screenKey), child: screen),
    );
  }
}
