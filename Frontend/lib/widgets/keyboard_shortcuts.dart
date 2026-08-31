import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppKeyboardBindings extends StatelessWidget {
  const AppKeyboardBindings({super.key, required this.child});

  final Widget child;

  static const _editingShortcuts = <ShortcutActivator, Intent>{
    SingleActivator(LogicalKeyboardKey.keyC, control: true):
        CopySelectionTextIntent.copy,
    SingleActivator(LogicalKeyboardKey.keyX, control: true):
        CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
    SingleActivator(LogicalKeyboardKey.keyV, control: true): PasteTextIntent(
      SelectionChangedCause.keyboard,
    ),
    SingleActivator(LogicalKeyboardKey.keyA, control: true):
        SelectAllTextIntent(SelectionChangedCause.keyboard),
    SingleActivator(LogicalKeyboardKey.keyC, meta: true):
        CopySelectionTextIntent.copy,
    SingleActivator(LogicalKeyboardKey.keyX, meta: true):
        CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
    SingleActivator(LogicalKeyboardKey.keyV, meta: true): PasteTextIntent(
      SelectionChangedCause.keyboard,
    ),
    SingleActivator(LogicalKeyboardKey.keyA, meta: true): SelectAllTextIntent(
      SelectionChangedCause.keyboard,
    ),
  };

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: _editingShortcuts,
    child: FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(),
      child: child,
    ),
  );
}

Future<void> showKeyboardShortcutsDialog(
  BuildContext context, {
  bool includeFormActions = false,
}) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Row(
      children: [
        Icon(Icons.keyboard_outlined),
        SizedBox(width: 10),
        Text('Atalhos de teclado'),
      ],
    ),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _ShortcutRow(keys: 'Tab', action: 'Próximo campo ou botão'),
            const _ShortcutRow(
              keys: 'Shift + Tab',
              action: 'Campo ou botão anterior',
            ),
            const _ShortcutRow(keys: 'Ctrl + C', action: 'Copiar seleção'),
            const _ShortcutRow(keys: 'Ctrl + V', action: 'Colar'),
            const _ShortcutRow(keys: 'Ctrl + X', action: 'Recortar seleção'),
            const _ShortcutRow(keys: 'Ctrl + A', action: 'Selecionar tudo'),
            if (includeFormActions) ...[
              const Divider(height: 26),
              const _ShortcutRow(
                keys: 'Ctrl + S',
                action: 'Salvar ou continuar cadastro',
              ),
              const _ShortcutRow(
                keys: 'Ctrl + Enter',
                action: 'Executar ação principal',
              ),
              const _ShortcutRow(
                keys: 'Alt + →',
                action: 'Avançar no cadastro',
              ),
              const _ShortcutRow(keys: 'Alt + ←', action: 'Voltar no cadastro'),
              const _ShortcutRow(keys: 'Esc', action: 'Fechar ou cancelar'),
            ] else ...[
              const Divider(height: 26),
              const _ShortcutRow(keys: 'Ctrl + F', action: 'Busca global'),
              const _ShortcutRow(keys: 'Ctrl + N', action: 'Novo cadastro'),
              const _ShortcutRow(keys: 'Ctrl + ,', action: 'Configurações'),
              const _ShortcutRow(keys: 'F1', action: 'Mostrar estes atalhos'),
            ],
          ],
        ),
      ),
    ),
    actions: [
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Entendi'),
      ),
    ],
  ),
);

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({required this.keys, required this.action});

  final String keys;
  final String action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SizedBox(
          width: 118,
          child: Align(
            alignment: Alignment.centerLeft,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  keys,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(action)),
      ],
    ),
  );
}
