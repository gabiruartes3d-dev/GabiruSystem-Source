import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/formatters.dart';
import 'keyboard_shortcuts.dart';

class LegacyModalShell extends StatelessWidget {
  const LegacyModalShell({
    super.key,
    required this.title,
    required this.child,
    required this.actions,
    this.maxWidth = 680,
    this.headerPadding = const EdgeInsets.fromLTRB(24, 18, 16, 14),
    this.onClose,
    this.onSubmit,
    this.onNext,
    this.onPrevious,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final double maxWidth;
  final EdgeInsets headerPadding;
  final VoidCallback? onClose;
  final VoidCallback? onSubmit;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  @override
  Widget build(BuildContext context) {
    final close = onClose ?? () => Navigator.pop(context);
    final primaryAction = onSubmit ?? onNext ?? _primaryAction;
    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.escape): close,
      const SingleActivator(LogicalKeyboardKey.f1): () =>
          showKeyboardShortcutsDialog(context, includeFormActions: true),
      if (primaryAction != null) ...{
        const SingleActivator(LogicalKeyboardKey.keyS, control: true):
            primaryAction,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true):
            primaryAction,
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            primaryAction,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true):
            primaryAction,
      },
    };
    final next = onNext ?? _primaryAction;
    if (next != null) {
      bindings[const SingleActivator(
            LogicalKeyboardKey.arrowRight,
            alt: true,
          )] =
          next;
    }
    final previous = onPrevious;
    if (previous != null) {
      bindings[const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true)] =
          previous;
    }
    return CallbackShortcuts(
      bindings: bindings,
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 24,
          ),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: 820),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: headerPadding,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Focus(
                        skipTraversal: true,
                        child: IconButton(
                          onPressed: () => showKeyboardShortcutsDialog(
                            context,
                            includeFormActions: true,
                          ),
                          icon: const Icon(Icons.keyboard_outlined, size: 20),
                          tooltip: 'Atalhos de teclado (F1)',
                        ),
                      ),
                      Focus(
                        skipTraversal: true,
                        child: IconButton(
                          onPressed: close,
                          icon: const Icon(Icons.close, size: 20),
                          tooltip: 'Fechar (Esc)',
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(
                      MediaQuery.sizeOf(context).width < 600 ? 16 : 24,
                    ),
                    child: child,
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: MediaQuery.sizeOf(context).width < 600
                        ? 16
                        : 24,
                    vertical: 14,
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth >= 560) {
                        return Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: actions,
                        );
                      }
                      final compactActions = actions.where((action) {
                        if (action is Spacer) return false;
                        if (action is SizedBox &&
                            action.width != null &&
                            action.height == null) {
                          return false;
                        }
                        return true;
                      }).toList();
                      return Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: compactActions,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  VoidCallback? get _primaryAction {
    for (final action in actions.reversed) {
      if (action is FilledButton && action.onPressed != null) {
        return action.onPressed;
      }
    }
    return null;
  }
}

class FormSection extends StatelessWidget {
  const FormSection({
    super.key,
    required this.title,
    required this.child,
    this.description,
    this.icon,
    this.topPadding = 0,
  });

  final String title;
  final String? description;
  final IconData? icon;
  final Widget child;
  final double topPadding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: topPadding),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 17,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
            ],
            Text(
              title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        if (description != null) ...[
          const SizedBox(height: 3),
          Text(
            description!,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 14),
        child,
      ],
    ),
  );
}

class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.child,
    this.required = false,
    this.helper,
  });

  final String label;
  final Widget child;
  final bool required;
  final String? helper;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text.rich(
        TextSpan(
          children: [
            TextSpan(text: label),
            if (required)
              TextSpan(
                text: ' *',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
      const SizedBox(height: 6),
      child,
      if (helper != null) ...[
        const SizedBox(height: 5),
        Text(
          helper!,
          style: TextStyle(
            fontSize: 11,
            height: 1.3,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ],
  );
}

class MoneyField extends StatelessWidget {
  const MoneyField({
    super.key,
    required this.controller,
    this.enabled = true,
    this.labelText,
    this.onChanged,
    this.validator,
  });

  final TextEditingController controller;
  final bool enabled;
  final String? labelText;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: enabled,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: const [MoneyInputFormatter()],
    decoration: InputDecoration(
      labelText: labelText,
      prefixText: 'R\$ ',
      hintText: '0,00',
    ),
    onChanged: onChanged,
    validator: validator,
  );
}

class LegacyStepIndicator extends StatelessWidget {
  const LegacyStepIndicator({
    super.key,
    required this.labels,
    required this.current,
    this.onSelected,
  });

  final List<String> labels;
  final int current;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 560) {
        const spacing = 6.0;
        final columns = labels.length <= 4 ? 2 : 3;
        final width =
            (constraints.maxWidth - (columns - 1) * spacing) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: List.generate(labels.length, (step) {
            final selected = step == current;
            final completed = step < current;
            return SizedBox(
              width: width,
              child: InkWell(
                onTap: onSelected == null ? null : () => onSelected!(step),
                borderRadius: BorderRadius.circular(9),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? Theme.of(
                            context,
                          ).colorScheme.primaryContainer.withValues(alpha: .7)
                        : null,
                    border: Border.all(
                      color: selected || completed
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected || completed
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest,
                          shape: BoxShape.circle,
                        ),
                        child: completed
                            ? Icon(
                                Icons.check,
                                size: 14,
                                color: Theme.of(context).colorScheme.onPrimary,
                              )
                            : Text(
                                '${step + 1}',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: selected
                                      ? Theme.of(context).colorScheme.onPrimary
                                      : Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          labels[step],
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        );
      }

      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List.generate(labels.length * 2 - 1, (index) {
          if (index.isOdd) {
            final lineIndex = index ~/ 2;
            return Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.only(top: 16, left: 4, right: 4),
                color: lineIndex < current
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.outlineVariant,
              ),
            );
          }
          final step = index ~/ 2;
          final active = step <= current;
          return SizedBox(
            width: 76,
            child: Column(
              children: [
                InkWell(
                  onTap: onSelected == null ? null : () => onSelected!(step),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: step < current
                        ? Icon(
                            Icons.check,
                            size: 17,
                            color: Theme.of(context).colorScheme.onPrimary,
                          )
                        : Text(
                            '${step + 1}',
                            style: TextStyle(
                              color: active
                                  ? Theme.of(context).colorScheme.onPrimary
                                  : Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  labels[step],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: step == current
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: step == current
                        ? Theme.of(context).colorScheme.onSurface
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }),
      );
    },
  );
}

class LegacyColorPicker extends StatelessWidget {
  const LegacyColorPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  static const colors = [
    '#000000',
    '#FFFFFF',
    '#808080',
    '#C0C0C0',
    '#800000',
    '#808000',
    '#008000',
    '#008080',
    '#000080',
    '#0000FF',
    '#800080',
    '#FF0000',
    '#FF8C00',
    '#FFFF00',
    '#00FF00',
    '#00FFFF',
    '#FF00FF',
    '#FFA500',
    '#A52A2A',
    '#D2691E',
    '#228B22',
    '#4B0082',
    '#EE82EE',
    '#FF1493',
    '#FF69B4',
    '#DC143C',
    '#B22222',
    '#8B0000',
    '#2E8B57',
    '#006400',
    '#556B2F',
    '#6B8E23',
    '#9ACD32',
    '#DAA520',
    '#FFD700',
    '#4169E1',
    '#1E90FF',
    '#00BFFF',
    '#87CEEB',
    '#4682B4',
    '#483D8B',
    '#6A5ACD',
    '#7B68EE',
    '#9370DB',
    '#8A2BE2',
    '#9400D3',
    '#9932CC',
    '#BA55D3',
    '#DA70D6',
    '#FFB6C1',
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 7,
        runSpacing: 7,
        children: colors.map((hex) {
          final selected = value.toUpperCase() == hex;
          final color = _parseColor(hex);
          return Tooltip(
            message: hex,
            child: InkWell(
              onTap: () => onChanged(hex),
              borderRadius: BorderRadius.circular(7),
              child: Container(
                width: 27,
                height: 27,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: selected
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.outlineVariant,
                    width: selected ? 3 : 1,
                  ),
                ),
                child: selected
                    ? Icon(
                        Icons.check,
                        size: 16,
                        color: color.computeLuminance() > .45
                            ? Colors.black
                            : Colors.white,
                      )
                    : null,
              ),
            ),
          );
        }).toList(),
      ),
      const SizedBox(height: 10),
      TextFormField(
        initialValue: value,
        decoration: InputDecoration(
          prefixIcon: Padding(
            padding: const EdgeInsets.all(10),
            child: Container(
              decoration: BoxDecoration(
                color: _parseColor(value),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
          ),
          hintText: '#3b82f6',
        ),
        onChanged: (text) {
          if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(text)) onChanged(text);
        },
      ),
    ],
  );
}

Color _parseColor(String value) {
  final clean = value.replaceFirst('#', '');
  final parsed = int.tryParse(clean, radix: 16) ?? 0x3B82F6;
  return Color(0xFF000000 | parsed);
}
