import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/local_file_picker.dart';
import 'feedback.dart';

class AppVersionAdminPanel extends StatefulWidget {
  const AppVersionAdminPanel({
    super.key,
    required this.api,
    required this.currentVersionCode,
  });
  final ApiClient api;
  final int currentVersionCode;

  @override
  State<AppVersionAdminPanel> createState() => _AppVersionAdminPanelState();
}

class _AppVersionAdminPanelState extends State<AppVersionAdminPanel> {
  final _version = TextEditingController();
  final _code = TextEditingController();
  final _minimum = TextEditingController();
  final _notes = TextEditingController();
  PickedLocalFile? _apk;
  String _level = 'optional';
  bool _mandatory = false;
  bool _publishing = false;

  @override
  void initState() {
    super.initState();
    _code.text = '${widget.currentVersionCode + 1}';
    _minimum.text = '${widget.currentVersionCode}';
    _loadCurrentVersionCode();
  }

  Future<void> _loadCurrentVersionCode() async {
    try {
      final response = await widget.api.request('/api/app/version');
      if (response is! Map || !mounted) return;
      final current = int.tryParse('${response['versionCode']}');
      if (current == null || current < 0) return;
      setState(() {
        _code.text = '${current + 1}';
        _minimum.text = '$current';
      });
    } catch (_) {
      // Keep the editable fallback values if the current catalog is unavailable.
    }
  }

  @override
  void dispose() {
    _version.dispose();
    _code.dispose();
    _minimum.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _selectApk() async {
    final selected = await pickApkFile();
    if (selected != null && mounted) setState(() => _apk = selected);
  }

  Future<void> _publish() async {
    final apk = _apk;
    final code = int.tryParse(_code.text);
    final minimum = int.tryParse(_minimum.text);
    if (apk == null ||
        _version.text.trim().isEmpty ||
        code == null ||
        minimum == null) {
      showError(context, 'Selecione o APK e preencha versão e códigos.');
      return;
    }
    setState(() => _publishing = true);
    try {
      await widget.api.publishAppVersion(
        fileName: apk.name,
        bytes: apk.bytes,
        versionName: _version.text.trim(),
        versionCode: code,
        minimumVersionCode: minimum,
        level: _level,
        mandatory: _mandatory,
        releaseNotes: _notes.text
            .split('\n')
            .map((line) => line.trim().replaceFirst(RegExp(r'^[-•]\s*'), ''))
            .where((line) => line.isNotEmpty)
            .toList(),
      );
      if (!mounted) return;
      showSuccess(
        context,
        'Versão ${_version.text.trim()} publicada e ativada.',
      );
      setState(() {
        _apk = null;
        _notes.clear();
      });
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: ExpansionTile(
      leading: const Icon(Icons.admin_panel_settings_outlined),
      title: const Text(
        'Publicar nova versão do Android',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: const Text('Disponível somente para o dono do SaaS.'),
      childrenPadding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(
                  Icons.key_outlined,
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Publique somente APK assinado com a mesma chave das versões anteriores.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            SizedBox(
              width: 180,
              child: TextField(
                controller: _version,
                decoration: const InputDecoration(
                  labelText: 'Versão',
                  hintText: '1.3.0',
                ),
              ),
            ),
            SizedBox(
              width: 150,
              child: TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Código'),
              ),
            ),
            SizedBox(
              width: 190,
              child: TextField(
                controller: _minimum,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Código mínimo'),
              ),
            ),
            SizedBox(
              width: 190,
              child: DropdownButtonFormField<String>(
                initialValue: _level,
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: const [
                  DropdownMenuItem(value: 'optional', child: Text('Opcional')),
                  DropdownMenuItem(
                    value: 'recommended',
                    child: Text('Recomendada'),
                  ),
                  DropdownMenuItem(
                    value: 'mandatory',
                    child: Text('Obrigatória'),
                  ),
                ],
                onChanged: (value) => setState(() {
                  _level = value ?? 'optional';
                  _mandatory = _level == 'mandatory';
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _notes,
          minLines: 3,
          maxLines: 6,
          decoration: const InputDecoration(
            labelText: 'Notas da versão',
            hintText: 'Uma novidade ou correção por linha',
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: _publishing ? null : _selectApk,
              icon: const Icon(Icons.android),
              label: Text(_apk == null ? 'Selecionar APK' : 'Trocar APK'),
            ),
            if (_apk != null)
              Chip(
                avatar: const Icon(Icons.android, size: 17),
                label: Text(
                  '${_apk!.name} • ${(_apk!.bytes.length / 1024 / 1024).toStringAsFixed(1)} MB',
                ),
              ),
            FilledButton.icon(
              onPressed: _publishing ? null : _publish,
              icon: _publishing
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_upload_outlined),
              label: Text(_publishing ? 'Publicando...' : 'Publicar versão'),
            ),
          ],
        ),
      ],
    ),
  );
}
