import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../l10n/generated/worker_strings.dart';

class WorkerPhotoPreview extends StatefulWidget {
  const WorkerPhotoPreview({
    super.key,
    required this.loadPhoto,
    this.compact = false,
  });

  final Future<Uint8List?> Function() loadPhoto;
  final bool compact;

  @override
  State<WorkerPhotoPreview> createState() => _WorkerPhotoPreviewState();
}

class _WorkerPhotoPreviewState extends State<WorkerPhotoPreview> {
  late Future<Uint8List?> _photo = widget.loadPhoto();

  void _retry() {
    final photo = widget.loadPhoto();
    setState(() {
      _photo = photo;
    });
  }

  Widget _unavailable() {
    final strings = WorkerStrings.of(context);
    if (widget.compact) {
      return IconButton(
        onPressed: _retry,
        tooltip: strings.photoUnavailable,
        icon: const Icon(Icons.broken_image_outlined),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.broken_image_outlined, size: 32),
          const SizedBox(height: 8),
          Text(strings.photoUnavailable, textAlign: TextAlign.center),
          TextButton.icon(
            onPressed: _retry,
            icon: const Icon(Icons.refresh),
            label: Text(strings.retry),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _photo,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator.adaptive(),
          ),
        );
      }
      final bytes = snapshot.data;
      if (bytes == null || snapshot.hasError) return _unavailable();
      final label = WorkerStrings.of(context).photoPreview;
      return InkWell(
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => Dialog.fullscreen(
            backgroundColor: Colors.black,
            child: SafeArea(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: InteractiveViewer(
                      maxScale: 5,
                      child: Image.memory(
                        bytes,
                        fit: BoxFit.contain,
                        semanticLabel: label,
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    top: 8,
                    end: 8,
                    child: IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      color: Colors.white,
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            bytes,
            fit: widget.compact ? BoxFit.cover : BoxFit.contain,
            semanticLabel: label,
            cacheWidth: widget.compact ? 210 : null,
            errorBuilder: (_, _, _) => _unavailable(),
          ),
        ),
      );
    },
  );
}
