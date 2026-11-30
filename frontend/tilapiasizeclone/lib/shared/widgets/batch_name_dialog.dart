import 'package:flutter/material.dart';

import '../../theme/web_colors.dart';

Future<String?> askForBatchName(BuildContext context) {
    var name = '';
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          scrollable: true,
          backgroundColor: WebColors.background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Colors.white24),
          ),
          title: Row(children: [
            Icon(Icons.create_new_folder_outlined, color: context.screenAccent),
            SizedBox(width: 12),
            Expanded(child: Text('Create a new batch', style: TextStyle(color: context.screenInk))),
          ]),
          content: SizedBox(
            width: 420,
            child: TextField(
              autofocus: true,
              maxLength: 160,
              textInputAction: TextInputAction.done,
              style: TextStyle(color: context.screenInk),
              cursorColor: context.screenAccent,
              decoration: InputDecoration(
                labelText: 'Batch name',
                hintText: 'e.g. Pond 2 morning harvest',
                labelStyle: TextStyle(color: context.screenMuted),
                hintStyle: TextStyle(color: context.screenMuted),
                counterStyle: TextStyle(color: context.screenMuted),
                filled: true,
                fillColor: context.screenInk.withValues(alpha: .06),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Colors.white24),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: context.screenAccent, width: 2),
                ),
              ),
              onChanged: (value) => update(() => name = value.trim()),
              onSubmitted: (value) {
                if (value.trim().isNotEmpty) Navigator.pop(dialogContext, value.trim());
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text('Cancel', style: TextStyle(color: context.screenMuted)),
            ),
            FilledButton.icon(
              onPressed: name.isEmpty ? null : () => Navigator.pop(dialogContext, name),
              style: FilledButton.styleFrom(
                backgroundColor: context.screenAccent,
                foregroundColor: WebColors.background,
                disabledForegroundColor: context.screenMuted,
                disabledBackgroundColor: Colors.white12,
              ),
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('Create and save'),
            ),
          ],
        ),
      ),
    );
  }
