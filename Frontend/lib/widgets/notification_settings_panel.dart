import 'package:flutter/material.dart';

import '../services/notification_service.dart';
import 'feedback.dart';

class NotificationSettingsPanel extends StatefulWidget {
  const NotificationSettingsPanel({super.key, required this.service});
  final NotificationService service;

  @override
  State<NotificationSettingsPanel> createState() =>
      _NotificationSettingsPanelState();
}

class _NotificationSettingsPanelState extends State<NotificationSettingsPanel> {
  late NotificationPreferences _value;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _value = widget.service.preferences;
  }

  @override
  void didUpdateWidget(covariant NotificationSettingsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service.preferences != widget.service.preferences) {
      _value = widget.service.preferences;
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.service.savePreferences(_value);
      await widget.service.requestAndroidPermission();
      if (mounted) showSuccess(context, 'Preferências de notificação salvas.');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<String?> _pickTime(String current) async {
    final parts = current.split(':');
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.first) ?? 8,
        minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
      ),
    );
    return selected == null
        ? null
        : '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.notifications_active_outlined),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Notificações e prazos',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text('Escolha os alertas que realmente ajudam no seu dia.'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: notificationCategories.entries.map((entry) {
              final enabled = _value.enabledCategories.contains(entry.key);
              return FilterChip(
                selected: enabled,
                avatar: Icon(
                  enabled ? Icons.check : Icons.notifications_off_outlined,
                  size: 17,
                ),
                label: Text(entry.value),
                onSelected: (selected) {
                  final categories = {..._value.enabledCategories};
                  selected
                      ? categories.add(entry.key)
                      : categories.remove(entry.key);
                  setState(
                    () =>
                        _value = _value.copyWith(enabledCategories: categories),
                  );
                },
              );
            }).toList(),
          ),
          const Divider(height: 30),
          const Text(
            'Avisar sobre pedidos',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final day in const [3, 1, 0])
                FilterChip(
                  selected: _value.orderLeadDays.contains(day),
                  label: Text(day == 0 ? 'No dia' : '$day dia(s) antes'),
                  onSelected: (selected) {
                    final days = [..._value.orderLeadDays];
                    selected ? days.add(day) : days.remove(day);
                    days.sort((a, b) => b.compareTo(a));
                    setState(
                      () => _value = _value.copyWith(orderLeadDays: days),
                    );
                  },
                ),
              FilterChip(
                selected: _value.alertOverdue,
                label: const Text('Quando atrasar'),
                onSelected: (selected) => setState(
                  () => _value = _value.copyWith(alertOverdue: selected),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<int>(
            initialValue: _value.productionSafetyMinutes,
            decoration: const InputDecoration(
              labelText: 'Margem de segurança da produção',
              prefixIcon: Icon(Icons.security_outlined),
            ),
            items: const [60, 120, 180, 360, 720, 1440]
                .map(
                  (minutes) => DropdownMenuItem(
                    value: minutes,
                    child: Text(
                      minutes < 1440 ? '${minutes ~/ 60} hora(s)' : '1 dia',
                    ),
                  ),
                )
                .toList(),
            onChanged: (value) => setState(
              () => _value = _value.copyWith(productionSafetyMinutes: value),
            ),
          ),
          const Divider(height: 30),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _value.quietEnabled,
            onChanged: (value) =>
                setState(() => _value = _value.copyWith(quietEnabled: value)),
            title: const Text('Não perturbe'),
            subtitle: Text(
              'Silenciar alertas comuns das ${_value.quietStart} às ${_value.quietEnd}.',
            ),
            secondary: const Icon(Icons.bedtime_outlined),
          ),
          if (_value.quietEnabled) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final time = await _pickTime(_value.quietStart);
                    if (time != null && mounted) {
                      setState(
                        () => _value = _value.copyWith(quietStart: time),
                      );
                    }
                  },
                  icon: const Icon(Icons.nightlight_outlined),
                  label: Text('Início: ${_value.quietStart}'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final time = await _pickTime(_value.quietEnd);
                    if (time != null && mounted) {
                      setState(() => _value = _value.copyWith(quietEnd: time));
                    }
                  },
                  icon: const Icon(Icons.wb_sunny_outlined),
                  label: Text('Fim: ${_value.quietEnd}'),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _value.urgentDuringQuiet,
              onChanged: (value) => setState(
                () => _value = _value.copyWith(urgentDuringQuiet: value),
              ),
              title: const Text('Permitir alertas urgentes'),
              subtitle: const Text(
                'Alertas críticos continuam aparecendo durante o período silencioso.',
              ),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _value.dailySummary,
            onChanged: (value) =>
                setState(() => _value = _value.copyWith(dailySummary: value)),
            title: const Text('Resumo diário'),
            subtitle: Text(
              'Resumo dos itens importantes às ${_value.dailySummaryTime}.',
            ),
            secondary: const Icon(Icons.today_outlined),
          ),
          if (_value.dailySummary)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () async {
                  final time = await _pickTime(_value.dailySummaryTime);
                  if (time != null && mounted) {
                    setState(
                      () => _value = _value.copyWith(dailySummaryTime: time),
                    );
                  }
                },
                icon: const Icon(Icons.schedule),
                label: Text('Horário: ${_value.dailySummaryTime}'),
              ),
            ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(_saving ? 'Salvando...' : 'Salvar notificações'),
            ),
          ),
        ],
      ),
    ),
  );
}
