import 'package:flutter/material.dart';

import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';

class ReceiptNoteSheet extends StatefulWidget {
  const ReceiptNoteSheet({super.key, required this.initialValue});
  final String initialValue;

  @override
  State<ReceiptNoteSheet> createState() => _ReceiptNoteSheetState();
}

class _ReceiptNoteSheetState extends State<ReceiptNoteSheet> {
  late final _note = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context), text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 18, end: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.deliveryNoteText,
                        style: text.titleLarge?.copyWith(fontSize: 21),
                      ),
                    ),
                    const CloseButton(),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        s.reviewNoteHint,
                        style: text.bodySmall?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _note,
                        minLines: 4,
                        maxLines: 7,
                        maxLength: 2000,
                        style: text.bodyMedium,
                        decoration: InputDecoration(
                          hintText: s.reviewNoteHint,
                          contentPadding: const EdgeInsets.all(12),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        s.reviewNoteHelp,
                        style: text.bodySmall?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(s.cancel),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () =>
                            Navigator.pop(context, _note.text.trim()),
                        icon: const Icon(Icons.check_rounded, size: 20),
                        label: Text(s.reviewSaveNote),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
