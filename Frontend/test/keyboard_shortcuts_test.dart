import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/widgets/keyboard_shortcuts.dart';
import 'package:gabiru_app/widgets/legacy_form.dart';

void main() {
  testWidgets('Tab e Shift Tab percorrem os campos do cadastro', (
    tester,
  ) async {
    final first = FocusNode();
    final second = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    await tester.pumpWidget(
      _form(
        child: Column(
          children: [
            TextField(focusNode: first, autofocus: true),
            TextField(focusNode: second),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(first.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(second.hasFocus, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(first.hasFocus, isTrue);
  });

  testWidgets('Ctrl C e Ctrl V copiam e colam entre campos', (tester) async {
    var clipboardText = '';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboardText = (call.arguments as Map)['text']?.toString() ?? '';
          }
          if (call.method == 'Clipboard.getData') {
            return {'text': clipboardText};
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final source = TextEditingController(text: 'Gabiru 3D');
    final target = TextEditingController();
    addTearDown(source.dispose);
    addTearDown(target.dispose);

    await tester.pumpWidget(
      _form(
        child: Column(
          children: [
            TextField(controller: source),
            TextField(controller: target),
          ],
        ),
      ),
    );
    await tester.tap(find.byType(TextField).first);
    source.selection = const TextSelection(baseOffset: 0, extentOffset: 9);
    await _controlShortcut(tester, LogicalKeyboardKey.keyC);
    expect(clipboardText, 'Gabiru 3D');

    await tester.tap(find.byType(TextField).last);
    await _controlShortcut(tester, LogicalKeyboardKey.keyV);
    await tester.pump();
    expect(target.text, 'Gabiru 3D');
  });

  testWidgets('Ctrl S executa a ação principal do cadastro', (tester) async {
    var saved = false;
    await tester.pumpWidget(
      _form(
        onSave: () => saved = true,
        child: const TextField(autofocus: true),
      ),
    );
    await tester.pump();
    await _controlShortcut(tester, LogicalKeyboardKey.keyS);
    expect(saved, isTrue);
  });
}

Widget _form({required Widget child, VoidCallback? onSave}) => MaterialApp(
  home: Scaffold(
    body: AppKeyboardBindings(
      child: LegacyModalShell(
        title: 'Cadastro',
        onSubmit: onSave,
        actions: [
          FilledButton(onPressed: onSave ?? () {}, child: const Text('Salvar')),
        ],
        child: child,
      ),
    ),
  ),
);

Future<void> _controlShortcut(
  WidgetTester tester,
  LogicalKeyboardKey key,
) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}
