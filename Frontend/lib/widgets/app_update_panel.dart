import 'package:flutter/material.dart';

import '../services/app_update_service.dart';

class AppUpdatePanel extends StatelessWidget {
  const AppUpdatePanel({super.key, required this.service});
  final AppUpdateService service;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: service,
    builder: (context, _) {
      final info = service.available;
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.system_update_alt_outlined),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sobre e atualizações',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Atualização segura diretamente pelo servidor Gabiru.',
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: service.phase == AppUpdatePhase.checking
                        ? null
                        : () => service.check(force: true),
                    icon: service.phase == AppUpdatePhase.checking
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    label: const Text('Verificar'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  Chip(
                    avatar: const Icon(Icons.android, size: 17),
                    label: Text(
                      'Instalada: ${service.installedVersion} (${service.installedVersionCode})',
                    ),
                  ),
                  if (service.lastCheck != null)
                    Chip(
                      avatar: const Icon(Icons.schedule, size: 17),
                      label: Text(
                        'Verificada: ${_dateTime(service.lastCheck!)}',
                      ),
                    ),
                ],
              ),
              if (!service.supported) ...[
                const SizedBox(height: 12),
                const Text(
                  'O download e a instalação automática estão disponíveis no aplicativo Android.',
                ),
              ] else if (info == null &&
                  service.phase == AppUpdatePhase.current) ...[
                const SizedBox(height: 12),
                const Text('Você está usando a versão mais recente.'),
              ] else if (info != null) ...[
                const Divider(height: 30),
                Text(
                  service.mandatory
                      ? 'Atualização necessária — ${info.versionName}'
                      : 'Nova versão disponível — ${info.versionName}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${_bytes(info.fileSize)} • ${info.publishedAt == null ? 'Data não informada' : _dateTime(info.publishedAt!.toLocal())}',
                ),
                if (info.releaseNotes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ...info.releaseNotes.map(
                    (note) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('• $note'),
                    ),
                  ),
                ],
                if (service.phase == AppUpdatePhase.downloading ||
                    service.phase == AppUpdatePhase.validating) ...[
                  const SizedBox(height: 14),
                  LinearProgressIndicator(
                    value: service.phase == AppUpdatePhase.validating
                        ? null
                        : service.progress,
                  ),
                  const SizedBox(height: 7),
                  Text(
                    service.phase == AppUpdatePhase.validating
                        ? 'Validando SHA-256 do APK...'
                        : '${service.downloadStatus.isEmpty ? 'Baixando em segundo plano...' : service.downloadStatus}\n'
                              '${(service.progress * 100).toStringAsFixed(0)}% — '
                              '${_bytes(service.receivedBytes)} de ${_bytes(service.totalBytes)}',
                  ),
                ],
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: switch (service.phase) {
                    AppUpdatePhase.ready ||
                    AppUpdatePhase.permissionRequired => FilledButton.icon(
                      onPressed: service.install,
                      icon: const Icon(Icons.install_mobile_outlined),
                      label: Text(
                        service.phase == AppUpdatePhase.permissionRequired
                            ? 'Permitir instalação'
                            : 'Instalar atualização',
                      ),
                    ),
                    AppUpdatePhase.downloading ||
                    AppUpdatePhase.validating => const SizedBox.shrink(),
                    _ => FilledButton.icon(
                      onPressed: service.download,
                      icon: const Icon(Icons.download_outlined),
                      label: const Text('Atualizar agora'),
                    ),
                  },
                ),
              ],
              if (service.error != null) ...[
                const SizedBox(height: 12),
                Text(
                  service.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

String _bytes(num value) {
  if (value <= 0) return 'tamanho não informado';
  final mb = value / 1024 / 1024;
  return '${mb.toStringAsFixed(1)} MB';
}

String _dateTime(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year} '
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
