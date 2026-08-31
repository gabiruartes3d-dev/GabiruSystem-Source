import 'package:flutter/material.dart';

const recordDeleteColor = Color(0xFFEF4444);

class EditRecordMenuItem extends PopupMenuItem<String> {
  const EditRecordMenuItem({super.key})
    : super(
        value: 'edit',
        child: const Row(
          children: [
            Icon(Icons.edit_outlined, size: 18),
            SizedBox(width: 10),
            Text('Editar'),
          ],
        ),
      );
}

class DeleteRecordMenuItem extends PopupMenuItem<String> {
  const DeleteRecordMenuItem({super.key})
    : super(
        value: 'delete',
        child: const Row(
          children: [
            Icon(Icons.delete_outline, size: 18, color: recordDeleteColor),
            SizedBox(width: 10),
            Text('Excluir', style: TextStyle(color: recordDeleteColor)),
          ],
        ),
      );
}

ButtonStyle destructiveFilledButtonStyle(BuildContext context) =>
    FilledButton.styleFrom(
      backgroundColor: Theme.of(context).colorScheme.error,
      foregroundColor: Theme.of(context).colorScheme.onError,
    );
