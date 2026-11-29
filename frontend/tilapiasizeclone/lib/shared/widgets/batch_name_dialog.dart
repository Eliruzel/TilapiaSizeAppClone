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
          title: const Row(children: [
            Icon(Icons.create_new_folder_outlined, color: WebColors.accent),
            SizedBox(width: 12),
            Expanded(child: Text('Create a new batch', style: TextStyle(color: Colors.white))),
          ]),
          content: SizedBox(
            width: 420,
            child: TextField(
              autofocus: true,
              maxLength: 160,
              textInputAction: TextInputAction.done,
              style: const TextStyle(color: Colors.white),
              cursorColor: WebColors.accent,
              decoration: InputDecoration(
                labelText: 'Batch name',
                hintText: 'e.g. Pond 2 morning harvest',
                labelStyle: const TextStyle(color: WebColors.muted),
                hintStyle: const TextStyle(color: WebColors.muted),
                counterStyle: const TextStyle(color: WebColors.muted),
                filled: true,
                fillColor: Colors.white.withValues(alpha: .06),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Colors.white24),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: WebColors.accent, width: 2),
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
              child: const Text('Cancel', style: TextStyle(color: WebColors.muted)),
            ),
            FilledButton.icon(
              onPressed: name.isEmpty ? null : () => Navigator.pop(dialogContext, name),
              style: FilledButton.styleFrom(
                backgroundColor: WebColors.accent,
                foregroundColor: WebColors.background,
                disabledForegroundColor: WebColors.muted,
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
