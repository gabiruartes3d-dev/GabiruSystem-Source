import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/app_theme.dart';

void main() {
  group('contraste dos campos no modo escuro', () {
    final theme = AppTheme.dark();
    final scheme = theme.colorScheme;
    final fill = theme.inputDecorationTheme.fillColor!;

    test('texto, dicas e ícones permanecem legíveis', () {
      expect(
        _contrast(theme.textTheme.titleMedium!.color!, fill),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(theme.inputDecorationTheme.hintStyle!.color!, fill),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(theme.inputDecorationTheme.labelStyle!.color!, fill),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(theme.inputDecorationTheme.prefixIconColor!, fill),
        greaterThanOrEqualTo(4.5),
      );
      expect(_contrast(theme.disabledColor, fill), greaterThanOrEqualTo(4.5));
    });

    test(
      'menus, calendários e chips usam texto claro em superfície escura',
      () {
        expect(
          _contrast(
            theme.popupMenuTheme.textStyle!.color!,
            theme.popupMenuTheme.color!,
          ),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrast(scheme.onSurface, theme.datePickerTheme.backgroundColor!),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrast(
            theme.chipTheme.labelStyle!.color!,
            theme.chipTheme.backgroundColor!,
          ),
          greaterThanOrEqualTo(4.5),
        );
      },
    );
  });
}

double _contrast(Color a, Color b) {
  final aLuminance = a.computeLuminance();
  final bLuminance = b.computeLuminance();
  final lighter = aLuminance >= bLuminance ? aLuminance : bLuminance;
  final darker = aLuminance >= bLuminance ? bLuminance : aLuminance;
  return (lighter + .05) / (darker + .05);
}
