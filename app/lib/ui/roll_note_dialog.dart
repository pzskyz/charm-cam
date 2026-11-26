import 'package:flutter/material.dart';

/// Asks for a roll note; null = cancelled, '' = cleared.
Future<String?> editRollNote(BuildContext context, String current) {
  final ctl = TextEditingController(text: current);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Roll note'),
      content: TextField(
        key: const Key('note-field'),
        controller: ctl,
        autofocus: true,
        maxLength: 120,
        decoration: const InputDecoration(hintText: 'Where, when, who… (goes into the photos\' description)'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(key: const Key('note-save'), onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Save')),
      ],
    ),
  );
}
