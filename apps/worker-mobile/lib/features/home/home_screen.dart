import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../delivery_notes/delivery_note_controller.dart';
import '../photos/receipt_photo_controller.dart';
import '../receiving/receiving_repository.dart';
import 'delivery_note_card.dart';

const _workflowCardHorizontalPadding = 12.0;

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.receiving,
    required this.onReceiving,
    required this.onSync,
    this.photos,
    this.notes,
    this.officeEntry,
    this.onDispatch,
    this.onCaptureNote,
  });

  final ReceivingRepository receiving;
  final ReceiptPhotoController? photos;
  final DeliveryNoteController? notes;
  final Widget? officeEntry;
  final VoidCallback onReceiving;
  final VoidCallback onSync;
  final VoidCallback? onDispatch;
  final VoidCallback? onCaptureNote;

  Future<({int orders, int receipts, int photos})> _readCounts() async {
    final (counts, receiptPhotos, deliveryNotes) = await (
      receiving.homeCounts(),
      photos?.list() ?? Future.value([]),
      notes?.list() ?? Future.value([]),
    ).wait;
    return (
      orders: counts.orders,
      receipts: counts.receipts,
      photos:
          receiptPhotos.where((photo) => photo.fileId == null).length +
          deliveryNotes.where((note) => note.fileId == null).length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([receiving.sync, photos, notes]),
      child: onCaptureNote == null
          ? null
          : DeliveryNoteCard(onTap: onCaptureNote!),
      builder: (context, captureCard) => FutureBuilder(
        future: _readCounts(),
        builder: (context, snapshot) {
          final counts = snapshot.data;
          final connected = receiving.sync.lastCheckSucceeded;
          final orders = counts?.orders;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _workflowCardHorizontalPadding,
                ),
                child: Row(
                  children: [
                    Image.asset(
                      'assets/brand/jahez-icon-brand.png',
                      width: 60,
                      height: 47,
                      excludeFromSemantics: true,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: _ConnectionBadge(connected: connected),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _WorkflowCards(
                receivingSubtitle: switch ((orders, connected)) {
                  (final int count, true) => strings.homeOrdersWaiting(count),
                  (final int count, _) when count > 0 =>
                    strings.homeOrdersOnDevice(count),
                  _ => strings.ordersWaiting,
                },
                onReceiving: onReceiving,
                onDispatch: onDispatch,
              ),
              if (officeEntry != null) ...[
                const SizedBox(height: 14),
                officeEntry!,
              ],
              const SizedBox(height: 24),
              _SyncSummary(
                receipts: counts?.receipts,
                photos: counts?.photos,
                onTap: onSync,
              ),
              if (captureCard != null) ...[
                const SizedBox(height: 16),
                captureCard,
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ConnectionBadge extends StatelessWidget {
  const _ConnectionBadge({required this.connected});

  final bool? connected;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final (label, color) = switch (connected) {
      true => (strings.homeOnline, const Color(0xff00875a)),
      false => (strings.homeSyncUnavailable, const Color(0xffa35d00)),
      null => (strings.homeCheckingConnection, JahezColors.muted),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 12, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 10, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label, style: Theme.of(context).textTheme.labelLarge),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkflowCards extends StatelessWidget {
  const _WorkflowCards({
    required this.receivingSubtitle,
    required this.onReceiving,
    this.onDispatch,
  });

  final String receivingSubtitle;
  final VoidCallback onReceiving;
  final VoidCallback? onDispatch;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final receiving = _WorkflowCard(
      artwork: 'assets/brand/home-receiving.png',
      title: strings.receiving,
      subtitle: receivingSubtitle,
      primary: true,
      onTap: onReceiving,
    );
    final dispatch = _WorkflowCard(
      artwork: 'assets/brand/home-dispatch.png',
      title: strings.dispatch,
      subtitle: onDispatch == null
          ? strings.comingSoon
          : strings.dispatchFromStock,
      onTap: onDispatch,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final sideBySide =
            box.maxWidth >= 330 &&
            MediaQuery.textScalerOf(context).scale(16) <= 22;
        return sideBySide
            ? IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: receiving),
                    const SizedBox(width: 8),
                    Expanded(child: dispatch),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [receiving, const SizedBox(height: 8), dispatch],
              );
      },
    );
  }
}

class _WorkflowCard extends StatelessWidget {
  const _WorkflowCard({
    required this.artwork,
    required this.title,
    required this.subtitle,
    this.primary = false,
    this.onTap,
  });

  final String artwork;
  final String title;
  final String subtitle;
  final bool primary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = primary ? Colors.white : JahezColors.ink;
    return Material(
      color: primary ? const Color(0xff4f1cc6) : const Color(0xffece4fd),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            _workflowCardHorizontalPadding,
            8,
            _workflowCardHorizontalPadding,
            16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Image.asset(
                  artwork,
                  height: 115,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(color: foreground),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SyncSummary extends StatelessWidget {
  const _SyncSummary({
    required this.receipts,
    required this.photos,
    required this.onTap,
  });

  final int? receipts;
  final int? photos;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              child: Text(
                strings.syncAndUploads,
                style: theme.textTheme.titleLarge,
              ),
            ),
            Flexible(
              flex: 2,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: onTap,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text(strings.homeViewDetails)),
                      const Icon(Icons.chevron_right, size: 18),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: JahezColors.border),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              _SyncCount(
                icon: Icons.receipt_long_outlined,
                label: strings.homeReceiptsPending,
                value: receipts,
              ),
              const Divider(height: 1, indent: 60, endIndent: 14),
              _SyncCount(
                icon: Icons.photo_outlined,
                photo: true,
                label: strings.homePhotosWaiting,
                value: photos,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SyncCount extends StatelessWidget {
  const _SyncCount({
    required this.icon,
    required this.label,
    required this.value,
    this.photo = false,
  });

  final IconData icon;
  final String label;
  final int? value;
  final bool photo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = value;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: photo ? const Color(0xffffeadb) : JahezColors.lavender,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              color: photo ? const Color(0xffa04c19) : JahezColors.deep,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
          const SizedBox(width: 12),
          Text(
            count == null
                ? '—'
                : MaterialLocalizations.of(context).formatDecimal(count),
            style: theme.textTheme.titleLarge?.copyWith(color: JahezColors.ink),
          ),
        ],
      ),
    );
  }
}
