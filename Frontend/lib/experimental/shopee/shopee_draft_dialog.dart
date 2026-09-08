import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/formatters.dart';
import '../../widgets/legacy_form.dart';
import 'shopee_api.dart';

class ShopeeDraftDialog extends StatefulWidget {
  const ShopeeDraftDialog({super.key, required this.api, required this.detail});
  final ShopeeApi api;
  final Map<String, dynamic> detail;
  @override
  State<ShopeeDraftDialog> createState() => _ShopeeDraftDialogState();
}

class _ShopeeDraftDialogState extends State<ShopeeDraftDialog> {
  final _form = GlobalKey<FormState>();
  final _fields = <String, TextEditingController>{};
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final product = widget.detail['product'] as Map;
    final initial =
        widget.detail['draft'] as Map? ??
        {
          'title': product['name'],
          'description': product['description'],
          'price': product['price'] ?? 0,
          'stock': product['stock'] ?? 0,
          'weightKg': asDouble(product['weightGrams']) / 1000,
          'images': [
            if ((product['imageUrl']?.toString() ?? '').isNotEmpty)
              product['imageUrl'],
          ],
        };
    for (final field in [
      'title',
      'description',
      'categoryId',
      'brand',
      'logistics',
    ]) {
      _fields[field] = TextEditingController(
        text: initial[field]?.toString() ?? '',
      );
    }
    for (final field in [
      'price',
      'stock',
      'weightKg',
      'lengthCm',
      'widthCm',
      'heightCm',
    ]) {
      _fields[field] = TextEditingController(
        text: field == 'price'
            ? formatMoney(initial[field] ?? 0)
            : (initial[field] ?? 0).toString().replaceAll('.', ','),
      );
    }
    _fields['images'] = TextEditingController(
      text: (initial['images'] as List? ?? []).join('\n'),
    );
    _fields['attributes'] = TextEditingController(
      text: const JsonEncoder.withIndent(
        '  ',
      ).convert(initial['attributes'] ?? {}),
    );
    _fields['variations'] = TextEditingController(
      text: const JsonEncoder.withIndent(
        '  ',
      ).convert(initial['variations'] ?? []),
    );
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    try {
      final attributes = jsonDecode(_fields['attributes']!.text);
      final variations = jsonDecode(_fields['variations']!.text);
      if (attributes is! Map || variations is! List) {
        throw const FormatException();
      }
      final draft = <String, dynamic>{
        for (final key in [
          'title',
          'description',
          'categoryId',
          'brand',
          'logistics',
        ])
          key: _fields[key]!.text.trim(),
        for (final key in [
          'price',
          'weightKg',
          'lengthCm',
          'widthCm',
          'heightCm',
        ])
          key: asDouble(_fields[key]!.text),
        'stock': int.parse(_fields['stock']!.text),
        'images': _fields['images']!.text
            .split('\n')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList(),
        'attributes': attributes,
        'variations': variations,
      };
      setState(() {
        _saving = true;
        _error = null;
      });
      await widget.api.saveDraft(
        (widget.detail['product'] as Map)['id'].toString(),
        draft,
      );
      if (mounted) Navigator.pop(context, true);
    } on FormatException {
      if (mounted) {
        setState(
          () => _error =
              'Confira os atributos (objeto JSON), variações (lista JSON) e estoque inteiro.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = shopeeError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _text(
    String key,
    String label, {
    int lines = 1,
    int maxLength = 200,
    bool upper = true,
  }) => TextFormField(
    controller: _fields[key],
    maxLines: lines,
    maxLength: maxLength,
    enabled: !_saving,
    textCapitalization: upper
        ? TextCapitalization.characters
        : TextCapitalization.none,
    inputFormatters: upper ? [const UpperCaseTextFormatter()] : null,
    decoration: InputDecoration(
      labelText: label,
      alignLabelWithHint: lines > 1,
    ),
    validator: (value) => key == 'title' && (value?.trim().isEmpty ?? true)
        ? 'Informe o título.'
        : null,
  );

  Widget _number(String key, String label) => TextFormField(
    controller: _fields[key],
    enabled: !_saving,
    keyboardType: TextInputType.numberWithOptions(decimal: key != 'stock'),
    inputFormatters: key == 'price'
        ? [const MoneyInputFormatter()]
        : key == 'stock'
        ? [FilteringTextInputFormatter.digitsOnly]
        : null,
    decoration: InputDecoration(labelText: label),
    validator: (value) {
      final number = tryParseLocalizedNumber(value ?? '');
      if (number == null || !number.isFinite || number < 0) {
        return 'Informe um número válido.';
      }
      if (key == 'stock' && int.tryParse(value ?? '') == null) {
        return 'Use quantidade inteira.';
      }
      return null;
    },
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: LegacyModalShell(
      title: 'Preparar publicação na Shopee',
      onClose: () {
        if (!_saving) Navigator.pop(context);
      },
      onSubmit: _saving ? null : _save,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon: const Icon(Icons.save_outlined),
          label: Text(_saving ? 'Salvando...' : 'Salvar rascunho'),
        ),
      ],
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Este rascunho pertence somente à Shopee. O cadastro interno não será alterado e nenhum produto será publicado nesta etapa.',
            ),
            const SizedBox(height: 20),
            _text('title', 'Título na Shopee', maxLength: 256),
            const SizedBox(height: 12),
            _text(
              'description',
              'Descrição na Shopee',
              lines: 4,
              maxLength: 10000,
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: 16,
                runSpacing: 20,
                children: [
                  for (final entry in const {
                    'price': 'Preço (R\$)',
                    'stock': 'Estoque (un.)',
                    'weightKg': 'Peso (kg)',
                    'lengthCm': 'Comprimento (cm)',
                    'widthCm': 'Largura (cm)',
                    'heightCm': 'Altura (cm)',
                  }.entries)
                    SizedBox(
                      width: constraints.maxWidth < 400
                          ? constraints.maxWidth
                          : (constraints.maxWidth - 16) / 2,
                      child: _number(entry.key, entry.value),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _text(
              'categoryId',
              'Categoria Shopee (ID)',
              maxLength: 100,
              upper: false,
            ),
            const SizedBox(height: 12),
            _text('brand', 'Marca'),
            const SizedBox(height: 12),
            _text('logistics', 'Logística', lines: 2, maxLength: 1000),
            const SizedBox(height: 12),
            _text(
              'images',
              'Imagens — uma URL HTTPS por linha (até 9)',
              lines: 3,
              maxLength: 18440,
              upper: false,
            ),
            const SizedBox(height: 12),
            ExpansionTile(
              title: const Text('Campos avançados da Shopee'),
              subtitle: const Text('Atributos e variações em JSON para testes'),
              childrenPadding: const EdgeInsets.only(top: 16),
              children: [
                _text(
                  'attributes',
                  'Atributos (objeto JSON)',
                  lines: 4,
                  maxLength: 16000,
                  upper: false,
                ),
                const SizedBox(height: 12),
                _text(
                  'variations',
                  'Variações (lista JSON)',
                  lines: 4,
                  maxLength: 32000,
                  upper: false,
                ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
