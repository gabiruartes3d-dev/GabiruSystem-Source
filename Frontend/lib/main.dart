import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'core/api_client.dart';
import 'core/app_controller.dart';

final List<StreamSubscription<Uri>> _appSubscriptions = [];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = AppController(ApiClient());
  AppLinks? appLinks;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    appLinks = AppLinks();
    _appSubscriptions.add(
      appLinks.uriLinkStream.listen((uri) {
        unawaited(
          controller.handleOAuthCallback(uri).onError((error, stackTrace) {
            debugPrint('Falha ao concluir o login Google: $error');
          }),
        );
      }),
    );
  }
  await controller.bootstrap();
  if (appLinks != null) {
    try {
      final initialUri = await appLinks.getInitialLink();
      if (initialUri != null) await controller.handleOAuthCallback(initialUri);
    } catch (error) {
      debugPrint('Falha ao ler o retorno inicial do Google: $error');
    }
  }
  runApp(GabiruApp(controller: controller));
}
