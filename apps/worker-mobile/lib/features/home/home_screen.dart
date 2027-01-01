import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../shared/pending_work_counts.dart';
import '../office_requests/office_requests.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/worker_connection_header.dart';
import '../delivery_notes/delivery_note_controller.dart';
import '../photos/receipt_photo_controller.dart';
import '../receiving/receiving_repository.dart';
import 'delivery_note_card.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.receiving,
    required this.onReceiving,
    required this.onSync,
    this.photos,
    this.notes,
    this.requests,
    this.officeEntry,
    this.onDispatch,
    this.onCaptureNote,
  });

  final ReceivingRepository receiving;
  final ReceiptPhotoController? photos;
  final DeliveryNoteController? notes;
  final OfficeRequests? requests;
  final Widget? officeEntry;
  final VoidCallback onReceiving;
  final VoidCallback onSync;
  final VoidCallback? onDispatch;
  final VoidCallback? onCaptureNote;

  Future<({int? orders, PendingWorkCounts work})> _readCounts() async {
    int? orders;
    final counts = await PendingWorkCounts.read(
      receipts: () async {
        final counts = await receiving.homeCounts();
        orders = counts.orders;
        return counts.receipts;
      },
      replies: requests == null
          ? null
          : () async {
              final current = requests!;
              if (!current.active) throw StateError('Inactive worker');
              final pending = await current.drafts.pending(current.owner);
              if (!current.active) throw StateError('Inactive worker');
              return pending.length;
            },
      photos: photos == null
          ? null
          : () async =>
                (await photos!.list()).where((p) => p.fileId == null).length,
      notes: notes == null
          ? null
          : () async =>
                (await notes!.list()).where((p) => p.fileId == null).length,
    );
    return (orders: orders, work: counts);
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([receiving.sync, photos, notes, requests]),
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
              WorkerConnectionHeader(connected: connected),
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
              if (captureCard != null) ...[
                const SizedBox(height: 14),
                captureCard,
              ],
              const SizedBox(height: 16),
              _SyncSummary(
                receipts: counts?.work.receipts,
                replies: counts?.work.replies,
                photos: counts?.work.attachments,
                onTap: onSync,
              ),
            ],
          );
        },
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
            WorkerConnectionHeader.horizontalInset,
            8,
            WorkerConnectionHeader.horizontalInset,
            16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Image.asset(
                  artwork,
                  height: 88,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 18,
                        color: foreground,
                      ),
                    ),
                  ),
                  if (onTap != null)
                    Icon(Icons.chevron_right, color: foreground, size: 20),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  color: foreground,
                ),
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
    required this.replies,
    required this.photos,
    required this.onTap,
  });

  final int? receipts;
  final int? replies;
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
                style: theme.textTheme.titleMedium?.copyWith(fontSize: 18),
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
                      Flexible(
                        child: Text(
                          strings.homeViewDetails,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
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
                icon: Icons.reply_outlined,
                label: strings.workerRepliesWaiting,
                value: replies,
              ),
              const Divider(height: 1, indent: 60, endIndent: 14),
              _SyncCount(
                icon: Icons.photo_outlined,
                photo: true,
                label: strings.workerAttachmentsWaiting,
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
            width: 34,
            height: 34,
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
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            count == null
                ? '—'
                : MaterialLocalizations.of(context).formatDecimal(count),
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 18,
              color: JahezColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}
