import 'dart:async';

import 'package:flutter/material.dart';

import '../core/formatters.dart';

class AppSearchField extends StatefulWidget {
  const AppSearchField({
    super.key,
    required this.controller,
    this.hintText = 'Buscar...',
    this.labelText,
    this.loading = false,
    this.onChanged,
    this.debounce = const Duration(milliseconds: 300),
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hintText;
  final String? labelText;
  final bool loading;
  final ValueChanged<String>? onChanged;
  final Duration debounce;
  final bool autofocus;

  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void didUpdateWidget(covariant AppSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_refresh);
      widget.controller.addListener(_refresh);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _changed(String value) {
    _timer?.cancel();
    if (widget.onChanged == null) return;
    _timer = Timer(widget.debounce, () => widget.onChanged!(value.trim()));
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    autofocus: widget.autofocus,
    textInputAction: TextInputAction.search,
    onChanged: _changed,
    decoration: InputDecoration(
      labelText: widget.labelText,
      hintText: widget.hintText,
      prefixIcon: const Icon(Icons.search, size: 19),
      suffixIcon: widget.loading
          ? const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox.square(
                dimension: 17,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : widget.controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Limpar busca',
              onPressed: () {
                widget.controller.clear();
                _timer?.cancel();
                widget.onChanged?.call('');
              },
              icon: const Icon(Icons.close, size: 18),
            ),
    ),
  );
}

class AppSearchAutocomplete<T extends Object> extends StatelessWidget {
  const AppSearchAutocomplete({
    super.key,
    required this.options,
    required this.displayStringForOption,
    required this.searchTextForOption,
    required this.onSelected,
    this.onCleared,
    this.initialValue,
    this.hintText = 'Buscar...',
    this.labelText,
    this.emptyText = 'Nenhum resultado encontrado',
    this.validator,
  });

  final List<T> options;
  final String Function(T option) displayStringForOption;
  final String Function(T option) searchTextForOption;
  final ValueChanged<T> onSelected;
  final VoidCallback? onCleared;
  final TextEditingValue? initialValue;
  final String hintText;
  final String? labelText;
  final String emptyText;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) => Autocomplete<T>(
    initialValue: initialValue,
    displayStringForOption: displayStringForOption,
    optionsBuilder: (value) {
      final query = value.text.trim();
      if (query.isEmpty) return options;
      return options.where(
        (option) => searchableTextMatches(searchTextForOption(option), query),
      );
    },
    onSelected: onSelected,
    fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
      return TextFormField(
        controller: controller,
        focusNode: focusNode,
        textInputAction: TextInputAction.search,
        onFieldSubmitted: (_) => onSubmitted(),
        validator: validator,
        decoration: InputDecoration(
          labelText: labelText,
          hintText: hintText,
          prefixIcon: const Icon(Icons.search, size: 19),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Limpar busca',
                    onPressed: () {
                      controller.clear();
                      onCleared?.call();
                      focusNode.requestFocus();
                    },
                    icon: const Icon(Icons.close, size: 18),
                  ),
          ),
        ),
      );
    },
    optionsViewBuilder: (context, onSelected, matches) {
      final items = matches.toList();
      return Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 8,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280, maxWidth: 520),
            child: items.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(emptyText),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final option = items[index];
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.search, size: 18),
                        title: Text(displayStringForOption(option)),
                        subtitle: Text(
                          searchTextForOption(option),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => onSelected(option),
                      );
                    },
                  ),
          ),
        ),
      );
    },
  );
}
