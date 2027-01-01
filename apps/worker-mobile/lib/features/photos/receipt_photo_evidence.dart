import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../api/receipt_evidence.dart';
import '../../api/receipt_sync.dart';
import '../../api/worker_api.dart';
import '../../api/worker_order.dart';
import '../../app/worker_theme.dart';
import '../../shared/widgets/worker_workflow.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../offline/worker_database.dart';
import 'photo_capture.dart';
import 'receipt_photo_controller.dart';

class ReceiptPhotoEvidence extends StatefulWidget {
  const ReceiptPhotoEvidence({
    super.key,
    required this.controller,
    required this.order,
    required this.kinds,
    this.orderLineId,
    this.operationId,
    this.damageNeeded = false,
    this.compact = false,
    this.tileActions = false,
    this.reviewRows = false,
    this.syncedRows = false,
    this.damageReport = false,
    this.entryCards = false,
    this.enabled = true,
    this.acknowledgment,
  });

  final ReceiptPhotoController controller;
  final WorkerOrder order;
  final List<ReceiptPhotoKind> kinds;
  final String? orderLineId;
  final String? operationId;
  final bool damageNeeded;
  final bool compact;
  final bool tileActions;
  final bool reviewRows;
  final bool syncedRows;
  final bool damageReport;
  final bool entryCards;
  final bool enabled;
  final ReceiptAcknowledgment? acknowledgment;

  @override
  State<ReceiptPhotoEvidence> createState() => _ReceiptPhotoEvidenceState();
}

class _ReceiptPhotoEvidenceState extends State<ReceiptPhotoEvidence> {
  bool _busy = false;
  Future<List<ReceiptEvidenceRequest>>? _requests;
  Future<ReceiptEvidenceManifest?>? _manifest;

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  @override
  void didUpdateWidget(ReceiptPhotoEvidence oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.acknowledgment?.id != widget.acknowledgment?.id ||
        oldWidget.acknowledgment?.reviewId != widget.acknowledgment?.reviewId) {
      _loadRequests();
    }
  }

  void _loadRequests() {
    final receipt = widget.acknowledgment;
    _requests = receipt == null ? null : widget.controller.requests(receipt);
    try {
      _manifest = receipt == null
          ? null
          : widget.controller.evidence(receipt.id);
    } catch (_) {
      _manifest = null;
    }
  }

  Future<({List<ReceiptPhoto> photos, ReceiptEvidenceManifest? manifest})>
  _load() async {
    final photos = await widget.controller.list(
      operationId: widget.operationId,
      orderId: widget.operationId == null ? widget.order.id : null,
    );
    ReceiptEvidenceManifest? manifest;
    final future = _manifest;
    if (future != null) {
      try {
        manifest = await future;
      } catch (_) {
        manifest = null;
      }
    }
    return (photos: photos, manifest: manifest);
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => FutureBuilder(
        future: _load(),
        builder: (context, snapshot) {
          final manifest = snapshot.data?.manifest;
          final snapshotPhotos =
              snapshot.data?.photos ?? const <ReceiptPhoto>[];
          final photos =
              snapshot.data?.photos
                  .where(
                    (photo) =>
                        photo.orderLineId == widget.orderLineId &&
                        widget.kinds.any((kind) => kind.name == photo.kind),
                  )
                  .toList() ??
              const <ReceiptPhoto>[];
          final remoteIds = {for (final photo in snapshotPhotos) photo.id};
          Set<String>? lineIds;
          if (widget.orderLineId != null && widget.acknowledgment != null) {
            lineIds = {
              for (final line in widget.acknowledgment!.lines)
                if (line['orderLineId'] == widget.orderLineId ||
                    line['id'] == widget.orderLineId)
                  line['id'] as String,
            };
          }
          Widget remoteWrap({
            Set<String>? ids,
            List<ReceiptPhotoKind>? kinds,
          }) => RemoteEvidenceWrap(
            controller: controller,
            manifest: manifest,
            receiptLineIds: ids,
            kinds: kinds ?? widget.kinds,
            excludeUploadIds: remoteIds,
          );
          if (widget.entryCards) {
            return WorkflowPanel(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final kind in widget.kinds) ...[
                    if (kind != widget.kinds.first) const Divider(height: 1),
                    _entryPhotoCard(
                      strings,
                      kind,
                      photos.where((photo) => photo.kind == kind.name).toList(),
                      snapshot.hasData && !snapshot.hasError,
                    ),
                  ],
                  if (_busy || (!snapshot.hasData && !snapshot.hasError))
                    const LinearProgressIndicator(),
                  if (snapshot.hasError) Text(strings.photoUnavailable),
                ],
              ),
            );
          }
          if (widget.damageReport) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Text(
                  strings.damagePhoto,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (snapshot.hasError) Text(strings.photoUnavailable),
                if (photos.isEmpty && snapshot.hasData)
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: JahezColors.lavender,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      spacing: 8,
                      children: [
                        const Icon(
                          Icons.photo_camera_outlined,
                          color: JahezColors.deep,
                          size: 32,
                        ),
                        Text(
                          strings.damagePhotoMissing,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                for (final photo in photos)
                  _galleryPhoto(photo, Icons.delete_outline),
                remoteWrap(
                  ids: lineIds,
                  kinds: const [ReceiptPhotoKind.damage],
                ),
                if (_busy || (!snapshot.hasData && !snapshot.hasError))
                  const LinearProgressIndicator(),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: JahezColors.lavender,
                  ),
                  onPressed: _busy
                      ? null
                      : () => _capture(ReceiptPhotoKind.damage),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(strings.addDamagePhoto),
                ),
              ],
            );
          }
          if (widget.compact &&
              widget.kinds.contains(ReceiptPhotoKind.receipt)) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                if (widget.reviewRows)
                  _compactActions(context, strings, photos)
                else
                  Text(
                    strings.receiptPhotos,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                if (snapshot.hasError) Text(strings.photoUnavailable),
                if (photos.any(
                  (photo) => photo.kind == ReceiptPhotoKind.receipt.name,
                ))
                  (widget.syncedRows ? _syncedThumbnails : _gallery)(
                    photos
                        .where(
                          (photo) =>
                              photo.kind == ReceiptPhotoKind.receipt.name,
                        )
                        .toList(),
                  ),
                if (_busy) const LinearProgressIndicator(),
                if (!widget.reviewRows)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: JahezColors.lavender,
                    ),
                    onPressed: _busy
                        ? null
                        : () => _capture(ReceiptPhotoKind.receipt),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(strings.addReceiptPhoto),
                  ),
                if (_requests case final requests?)
                  FutureBuilder(
                    future: requests,
                    builder: (context, snapshot) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (snapshot.hasError)
                            Text(strings.evidenceRequestsUnavailable),
                          for (final request
                              in snapshot.data ??
                                  const <ReceiptEvidenceRequest>[])
                            _requestRow(
                              strings,
                              request,
                              snapshotPhotos,
                              manifest,
                            ),
                          if (!widget.syncedRows)
                            TextButton.icon(
                              onPressed:
                                  snapshot.connectionState ==
                                      ConnectionState.waiting
                                  ? null
                                  : () => setState(_loadRequests),
                              icon: const Icon(Icons.refresh),
                              label: Text(strings.refreshEvidenceRequests),
                            ),
                        ],
                      );
                    },
                  ),
                remoteWrap(),
                for (final kind in widget.kinds.where(
                  (kind) => kind.isPaperwork,
                ))
                  _itemPhotoSection(
                    strings,
                    kind,
                    photos.where((photo) => photo.kind == kind.name).toList(),
                    snapshot.hasData,
                    showAction: !widget.reviewRows,
                  ),
              ],
            );
          }
          if (widget.operationId != null && widget.orderLineId != null) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(height: 1),
                  for (final kind in widget.kinds)
                    _itemPhotoSection(
                      strings,
                      kind,
                      photos.where((photo) => photo.kind == kind.name).toList(),
                      snapshot.hasData,
                    ),
                  remoteWrap(ids: lineIds),
                  if (snapshot.hasError) Text(strings.photoUnavailable),
                  if (_busy) const LinearProgressIndicator(),
                ],
              ),
            );
          }
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.compact)
                _compactActions(context, strings, photos)
              else ...[
                if (widget.kinds.contains(ReceiptPhotoKind.receipt))
                  Text(
                    strings.receiptPhotos,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                for (final kind in widget.kinds)
                  TextButton.icon(
                    onPressed: _busy ? null : () => _capture(kind),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(_addLabel(strings, kind)),
                  ),
              ],
              if (_busy) const LinearProgressIndicator(),
              if (snapshot.hasError) Text(strings.photoUnavailable),
              if (widget.damageNeeded &&
                  snapshot.hasData &&
                  !photos.any(
                    (photo) => photo.kind == ReceiptPhotoKind.damage.name,
                  ))
                Text(strings.damagePhotoMissing),
              if (photos.isNotEmpty) const SizedBox(height: 8),
              if (photos.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final photo in photos) _preview(context, photo),
                  ],
                ),
              remoteWrap(ids: lineIds),
            ],
          );
          return widget.compact
              ? content
              : Card(
                  color: JahezColors.lavender,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: content,
                  ),
                );
        },
      ),
    );
  }

  Widget _entryPhotoCard(
    WorkerStrings strings,
    ReceiptPhotoKind kind,
    List<ReceiptPhoto> photos,
    bool loaded,
  ) {
    final locked = _busy || !widget.enabled || !loaded;
    final title = kind == ReceiptPhotoKind.receipt
        ? strings.reviewReceiptPhoto
        : photoKindLabel(strings, kind.name);
    final icon = switch (kind) {
      ReceiptPhotoKind.supplierReceipt => Icons.receipt_long_outlined,
      ReceiptPhotoKind.supplierInvoice => Icons.description_outlined,
      ReceiptPhotoKind.cartonLabel => Icons.inventory_2_outlined,
      ReceiptPhotoKind.customerMark => Icons.branding_watermark_outlined,
      ReceiptPhotoKind.damage => Icons.warning_amber_rounded,
      _ => Icons.photo_camera_outlined,
    };
    return Column(
      children: [
        for (var i = 0; i < (photos.isEmpty ? 1 : photos.length); i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: JahezColors.lavender,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: JahezColors.deep, size: 23),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        photos.isEmpty
                            ? strings.reviewNotAdded
                            : _status(strings, photos[i]),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                      if (photos.isNotEmpty)
                        Wrap(
                          spacing: 2,
                          children: [
                            if (widget.operationId == null)
                              IconButton(
                                key: ValueKey(
                                  'receiving-photo-delete-${photos[i].id}',
                                ),
                                tooltip: strings.removePhoto,
                                color: const Color(0xFFB14C49),
                                visualDensity: VisualDensity.compact,
                                onPressed: locked
                                    ? null
                                    : () => _remove(photos[i].id),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 20,
                                ),
                              ),
                            if (i == photos.length - 1)
                              IconButton(
                                tooltip: _addLabel(strings, kind),
                                visualDensity: VisualDensity.compact,
                                onPressed: locked ? null : () => _capture(kind),
                                icon: const Icon(
                                  Icons.add_a_photo_outlined,
                                  size: 20,
                                ),
                              ),
                            if (photos[i].retryable &&
                                photos[i].failureStatus != null)
                              IconButton(
                                tooltip: strings.retry,
                                visualDensity: VisualDensity.compact,
                                onPressed:
                                    locked ||
                                        widget.controller.uploadingId != null
                                    ? null
                                    : widget.controller.kick,
                                icon: const Icon(Icons.refresh, size: 20),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (photos.isEmpty)
                  IconButton(
                    key: ValueKey('receiving-photo-add-${kind.name}'),
                    tooltip: _addLabel(strings, kind),
                    onPressed: locked ? null : () => _capture(kind),
                    color: JahezColors.deep,
                    icon: const Icon(Icons.photo_camera_outlined, size: 27),
                  )
                else
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: _photoImage(photos[i]),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _requestRow(
    WorkerStrings strings,
    ReceiptEvidenceRequest request,
    List<ReceiptPhoto> photos,
    ReceiptEvidenceManifest? manifest,
  ) {
    final ack = widget.acknowledgment!;
    final orderLineId =
        ack.lines
                .where((line) => line['id'] == request.receiptLineId)
                .firstOrNull?['orderLineId']
            as String?;
    final matching = photos.where(
      (photo) =>
          photo.kind == request.kind.name &&
          (request.receiptLineId == null ||
              photo.entityId == request.receiptLineId ||
              (photo.entityId == ack.id && photo.orderLineId == null)),
    );
    final confirmed =
        matching.any((photo) => photo.fileId != null) ||
        (manifest
                ?.entriesFor(request.kind.purpose, request.receiptLineId)
                .isNotEmpty ??
            false);
    final pending = matching
        .where((photo) => photo.fileId == null && photo.retryable)
        .lastOrNull;
    final failed = matching
        .where((photo) => photo.fileId == null && !photo.retryable)
        .lastOrNull;
    final isRetryableFailure = pending?.failureStatus != null;
    final latest = pending ?? failed;
    final canCapture =
        !confirmed &&
        pending == null &&
        (request.receiptLineId == null || orderLineId != null);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        confirmed ? Icons.check_circle_outline : Icons.assignment_outlined,
        color: JahezColors.deep,
      ),
      title: Text(
        '${strings.evidenceRequested} · ${photoKindLabel(strings, request.kind.name)}',
      ),
      subtitle: Text(
        confirmed
            ? strings.photoUploaded
            : latest != null
            ? _status(strings, latest)
            : strings.evidenceUploadUnconfirmed,
      ),
      trailing: !confirmed && isRetryableFailure
          ? IconButton(
              onPressed: widget.controller.uploadingId == null
                  ? widget.controller.kick
                  : null,
              icon: const Icon(Icons.refresh),
              tooltip: strings.retry,
            )
          : canCapture
          ? IconButton(
              onPressed: _busy
                  ? null
                  : () => _capture(
                      request.kind,
                      receiptLineId: request.receiptLineId,
                      orderLineId: orderLineId,
                    ),
              icon: const Icon(Icons.add_a_photo_outlined),
              tooltip: _addLabel(strings, request.kind),
            )
          : null,
    );
  }

  Widget _itemPhotoSection(
    WorkerStrings strings,
    ReceiptPhotoKind kind,
    List<ReceiptPhoto> photos,
    bool loaded, {
    bool showAction = true,
  }) {
    final damage = kind == ReceiptPhotoKind.damage;
    final icon = switch (kind) {
      ReceiptPhotoKind.line ||
      ReceiptPhotoKind.cartonLabel ||
      ReceiptPhotoKind.customerMark => Icons.inventory_2_outlined,
      ReceiptPhotoKind.piece => Icons.category_outlined,
      ReceiptPhotoKind.damage => Icons.warning_amber_rounded,
      ReceiptPhotoKind.receipt ||
      ReceiptPhotoKind.supplierReceipt ||
      ReceiptPhotoKind.supplierInvoice => Icons.receipt_long_outlined,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showAction)
          ListTile(
            contentPadding: EdgeInsets.zero,
            minTileHeight: 48,
            leading: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: damage ? const Color(0xffffeddf) : JahezColors.lavender,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                size: 19,
                color: damage ? const Color(0xff995400) : JahezColors.deep,
              ),
            ),
            title: Text(
              photoKindLabel(strings, kind.name),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            subtitle: kind.isPaperwork && photos.isNotEmpty
                ? Text(_status(strings, photos.last))
                : damage && widget.damageNeeded && loaded && photos.isEmpty
                ? Text(strings.damagePhotoMissing)
                : null,
            trailing: Tooltip(
              message: _addLabel(strings, kind),
              child: const Icon(
                Icons.add_a_photo_outlined,
                size: 21,
                color: JahezColors.deep,
              ),
            ),
            enabled: !_busy,
            onTap: _busy ? null : () => _capture(kind),
          ),
        if (kind.isPaperwork &&
            photos.any(
              (photo) => photo.retryable && photo.failureStatus != null,
            ))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: widget.controller.uploadingId == null
                  ? widget.controller.kick
                  : null,
              icon: const Icon(Icons.refresh),
              label: Text(strings.retry),
            ),
          ),
        if (widget.syncedRows)
          _syncedThumbnails(photos)
        else if (photos.any(
          (photo) => !kind.isPaperwork || photo.fileId == null,
        ))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _gallery(
              photos
                  .where((photo) => !kind.isPaperwork || photo.fileId == null)
                  .toList(),
            ),
          ),
      ],
    );
  }

  Widget _syncedThumbnails(List<ReceiptPhoto> photos) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final photo in photos.skip(1))
        SizedBox(
          width: 56,
          height: 56,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: _photoImage(photo),
          ),
        ),
    ],
  );

  String _compactStatus(
    WorkerStrings strings,
    ReceiptPhotoKind kind,
    List<ReceiptPhoto> photos,
  ) {
    final matching = photos.where((photo) => photo.kind == kind.name).toList();
    if (matching.isEmpty) return strings.reviewNotAdded;
    if (widget.syncedRows || kind.isPaperwork) {
      final pending = widget.syncedRows
          ? matching.where((photo) => photo.fileId == null).firstOrNull
          : null;
      final status = _status(strings, pending ?? matching.last);
      return widget.syncedRows && kind == ReceiptPhotoKind.receipt
          ? '${strings.checkPhotoCount(matching.length)} · $status'
          : status;
    }
    return strings.checkPhotoCount(matching.length);
  }

  String _status(WorkerStrings strings, ReceiptPhoto photo) {
    if (photo.fileId != null) return strings.photoUploaded;
    if (widget.controller.uploadingId == photo.id) {
      return strings.photoUploading;
    }
    if (!photo.retryable) return strings.photoNeedsReview;
    if (photo.failureStatus != null) return strings.syncUploadFailed;
    return widget.acknowledgment != null
        ? strings.photoWaitingUpload
        : strings.photoWaitingReceipt;
  }

  Widget _gallery(List<ReceiptPhoto> photos) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth < 240
          ? constraints.maxWidth
          : (constraints.maxWidth - 8) / 2;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final photo in photos)
            SizedBox(width: width, child: _galleryPhoto(photo, Icons.close)),
        ],
      );
    },
  );

  Widget _compactActions(
    BuildContext context,
    WorkerStrings strings,
    List<ReceiptPhoto> photos,
  ) {
    if (widget.tileActions) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final stacked =
              constraints.maxWidth < 280 ||
              MediaQuery.textScalerOf(context).scale(12) > 18;
          final width = stacked
              ? constraints.maxWidth
              : (constraints.maxWidth - 10) / 2;
          final text = Theme.of(context).textTheme;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final kind in widget.kinds)
                SizedBox(
                  width: width,
                  child: Material(
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                      side: const BorderSide(color: JahezColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Semantics(
                      button: true,
                      enabled: !_busy,
                      child: InkWell(
                        onTap: _busy ? null : () => _capture(kind),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 75),
                          child: Padding(
                            padding: const EdgeInsets.all(11),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.photo_camera_outlined,
                                  size: 24,
                                  color: JahezColors.deep,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        photoKindLabel(strings, kind.name),
                                        style: text.titleSmall?.copyWith(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        photos.any(
                                              (photo) =>
                                                  photo.kind == kind.name,
                                            )
                                            ? strings.checkPhotoCount(
                                                photos
                                                    .where(
                                                      (photo) =>
                                                          photo.kind ==
                                                          kind.name,
                                                    )
                                                    .length,
                                              )
                                            : strings.checkAddPhoto,
                                        style: text.bodySmall?.copyWith(
                                          fontSize: 11,
                                          color: JahezColors.deep,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.reviewRows
                    ? strings.receiptPhotos
                    : strings.receivingPhotos,
                style: widget.reviewRows
                    ? Theme.of(
                        context,
                      ).textTheme.titleMedium?.copyWith(fontSize: 17)
                    : Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (widget.syncedRows && _requests != null)
              FutureBuilder(
                future: _requests,
                builder: (context, snapshot) => IconButton(
                  tooltip: strings.refreshEvidenceRequests,
                  onPressed: snapshot.connectionState == ConnectionState.waiting
                      ? null
                      : () => setState(_loadRequests),
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: JahezColors.deep,
                    size: 21,
                  ),
                ),
              ),
          ],
        ),
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: JahezColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (index, kind) in widget.kinds.indexed) ...[
                if (index > 0)
                  const Divider(height: 1, indent: 12, endIndent: 12),
                ListTile(
                  leading: Container(
                    width: 38,
                    height: 34,
                    decoration: BoxDecoration(
                      color: JahezColors.lavender,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      widget.reviewRows
                          ? kind == ReceiptPhotoKind.receipt
                                ? Icons.photo_camera_outlined
                                : kind == ReceiptPhotoKind.supplierInvoice
                                ? Icons.description_outlined
                                : Icons.receipt_long_outlined
                          : Icons.image_outlined,
                      size: widget.reviewRows ? 20 : null,
                      color: JahezColors.deep,
                    ),
                  ),
                  title: Text(
                    widget.reviewRows && kind == ReceiptPhotoKind.receipt
                        ? strings.reviewReceiptPhoto
                        : photoKindLabel(strings, kind.name),
                    style: widget.reviewRows
                        ? Theme.of(
                            context,
                          ).textTheme.titleSmall?.copyWith(fontSize: 14)
                        : null,
                  ),
                  subtitle: widget.reviewRows
                      ? Text(
                          _compactStatus(strings, kind, photos),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                fontSize: 11,
                                color: JahezColors.muted,
                              ),
                        )
                      : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.syncedRows &&
                          photos.any((photo) => photo.kind == kind.name)) ...[
                        SizedBox(
                          width: 38,
                          height: 38,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(7),
                            child: _photoImage(
                              photos.firstWhere(
                                (photo) => photo.kind == kind.name,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Icon(
                        widget.syncedRows
                            ? Icons.add_a_photo_outlined
                            : Icons.photo_camera_outlined,
                        color: JahezColors.deep,
                        size: widget.syncedRows ? 21 : null,
                      ),
                    ],
                  ),
                  onTap: _busy ? null : () => _capture(kind),
                  enabled: !_busy,
                  minTileHeight: 48,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _galleryPhoto(ReceiptPhoto photo, IconData icon) {
    final strings = WorkerStrings.of(context);
    return AspectRatio(
      aspectRatio: 1.4,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: JahezColors.lavender,
              child: _photoImage(photo, large: true),
            ),
            if (widget.operationId == null)
              PositionedDirectional(
                top: 8,
                end: 8,
                child: IconButton.filled(
                  tooltip: strings.removePhoto,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: JahezColors.ink,
                  ),
                  onPressed: _busy ? null : () => _remove(photo.id),
                  icon: Icon(icon),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _preview(BuildContext context, ReceiptPhoto photo) {
    final strings = WorkerStrings.of(context);
    return SizedBox(
      width: 105,
      child: Column(
        children: [
          SizedBox(width: 105, height: 62, child: _photoImage(photo)),
          Text(
            photoKindLabel(strings, photo.kind),
            textAlign: TextAlign.center,
          ),
          if (widget.operationId == null)
            IconButton(
              tooltip: strings.removePhoto,
              onPressed: _busy ? null : () => _remove(photo.id),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
    );
  }

  Widget _photoImage(ReceiptPhoto photo, {bool large = false}) {
    return _PhotoPreview(
      key: ValueKey((widget.controller, photo.id, photo.fileId)),
      controller: widget.controller,
      photo: photo,
      large: large,
    );
  }

  Future<void> _remove(String id) async {
    try {
      await widget.controller.removeDraft(id);
    } catch (_) {
      _showError();
    }
  }

  Future<void> _capture(
    ReceiptPhotoKind kind, {
    String? receiptLineId,
    String? orderLineId,
  }) async {
    final source = await choosePhotoSource(context);
    if (source == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.controller.capture(
        source: source,
        order: widget.order,
        kind: kind,
        orderLineId: orderLineId ?? widget.orderLineId,
        receiptLineId: receiptLineId,
        operationId: widget.operationId,
      );
    } catch (_) {
      _showError();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(WorkerStrings.of(context).photoUnavailable)),
    );
  }
}

class _PhotoPreview extends StatefulWidget {
  const _PhotoPreview({
    super.key,
    required this.controller,
    required this.photo,
    required this.large,
  });
  final ReceiptPhotoController controller;
  final ReceiptPhoto photo;
  final bool large;

  @override
  State<_PhotoPreview> createState() => _PhotoPreviewState();
}

class _PhotoPreviewState extends State<_PhotoPreview> {
  late Future<Uint8List?> _bytes = widget.controller.preview(widget.photo);

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return FutureBuilder(
      future: _bytes,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        if (bytes == null) {
          return Center(
            child: IconButton(
              tooltip: strings.photoUnavailable,
              icon: const Icon(Icons.refresh),
              onPressed: () {
                final bytes = widget.controller.preview(widget.photo);
                setState(() {
                  _bytes = bytes;
                });
              },
            ),
          );
        }
        return InkWell(
          onTap: () => showDialog<void>(
            context: context,
            builder: (context) => Dialog(
              child: InteractiveViewer(
                child: Image.memory(bytes, semanticLabel: strings.photoPreview),
              ),
            ),
          ),
          child: Image.memory(
            bytes,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Tooltip(
              message: strings.photoUnavailable,
              child: const Icon(Icons.broken_image_outlined),
            ),
            cacheWidth: widget.large ? 720 : 210,
            semanticLabel: strings.photoPreview,
          ),
        );
      },
    );
  }
}

class RemoteEvidenceWrap extends StatelessWidget {
  const RemoteEvidenceWrap({
    super.key,
    required this.controller,
    required this.manifest,
    this.receiptLineIds,
    this.kinds,
    this.excludeUploadIds = const {},
    this.includeReceiptEvidence = false,
    this.entryScopeLabels,
    this.showHeading = true,
    this.onlyUploadIds,
    this.rows = false,
  });

  final ReceiptPhotoController controller;
  final ReceiptEvidenceManifest? manifest;
  final Set<String>? receiptLineIds;
  final List<ReceiptPhotoKind>? kinds;
  final Set<String> excludeUploadIds;
  final bool includeReceiptEvidence;
  final Map<String, String>? entryScopeLabels;
  final bool showHeading;
  final Set<String>? onlyUploadIds;
  final bool rows;

  @override
  Widget build(BuildContext context) {
    final manifest = this.manifest;
    if (manifest == null) return const SizedBox.shrink();
    final entries = manifest.entries
        .where(
          (entry) =>
              !excludeUploadIds.contains(entry.uploadId) &&
              (onlyUploadIds?.contains(entry.uploadId) ?? true) &&
              (kinds == null ||
                  kinds!.any((kind) => kind.purpose == entry.purpose)) &&
              (receiptLineIds == null
                  ? entry.receiptLevel || entry.entityId == null
                  : receiptLineIds!.contains(entry.entityId) ||
                        includeReceiptEvidence && entry.receiptLevel),
        )
        .toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    final strings = WorkerStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (showHeading)
          Text(
            strings.evidenceServerConfirmed,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        if (rows) ...[
          for (final entry in entries)
            _RemoteTile(
              key: ValueKey(entry.id),
              controller: controller,
              entry: entry,
              rowTitle: entry.purpose == 'receipt_photo'
                  ? entry.receiptLevel
                        ? strings.officeReceiptPhoto
                        : strings.workflowItemPhoto
                  : photoKindLabel(
                      strings,
                      ReceiptPhotoKind.values
                          .firstWhere(
                            (kind) => kind.purpose == entry.purpose,
                            orElse: () => ReceiptPhotoKind.receipt,
                          )
                          .name,
                    ),
              rowScope: entry.receiptLevel
                  ? strings.officeWholeDelivery
                  : entryScopeLabels?[entry.entityId],
            ),
          Text(
            strings.deliveryStatusTapPhoto,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: JahezColors.muted),
          ),
        ] else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in entries)
                SizedBox(
                  width: 105,
                  child: Column(
                    children: [
                      SizedBox(
                        width: 105,
                        height: 62,
                        child: _RemoteTile(
                          key: ValueKey(entry.id),
                          controller: controller,
                          entry: entry,
                        ),
                      ),
                      Text(
                        entry.purpose == 'receipt_photo'
                            ? entry.receiptLevel
                                  ? strings.officeReceiptPhoto
                                  : strings.workflowItemPhoto
                            : photoKindLabel(
                                strings,
                                ReceiptPhotoKind.values
                                    .firstWhere(
                                      (kind) => kind.purpose == entry.purpose,
                                      orElse: () => ReceiptPhotoKind.receipt,
                                    )
                                    .name,
                              ),
                        textAlign: TextAlign.center,
                      ),
                      if (entryScopeLabels != null)
                        Text(
                          entry.receiptLevel
                              ? strings.officeWholeDelivery
                              : entryScopeLabels![entry.entityId] ??
                                    strings.workflowItemPhoto,
                          style: Theme.of(context).textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _RemoteTile extends StatefulWidget {
  const _RemoteTile({
    super.key,
    required this.controller,
    required this.entry,
    this.rowTitle,
    this.rowScope,
  });
  final ReceiptPhotoController controller;
  final RemoteEvidenceEntry entry;
  final String? rowTitle;
  final String? rowScope;

  @override
  State<_RemoteTile> createState() => _RemoteTileState();
}

class _RemoteTileState extends State<_RemoteTile> {
  late Future<Uint8List?> _bytes = widget.controller.previewRemote(
    widget.entry,
  );

  Widget _layout(Widget preview, VoidCallback? open) {
    final title = widget.rowTitle;
    if (title == null) return preview;
    final text = Theme.of(context).textTheme;
    return WorkflowPanel(
      child: Row(
        spacing: 12,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(width: 76, height: 90, child: preview),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (widget.rowScope case final scope?)
                  Text(
                    scope,
                    style: text.bodySmall?.copyWith(color: JahezColors.muted),
                  ),
                TextButton.icon(
                  onPressed: open,
                  icon: const Icon(Icons.open_in_full, size: 16),
                  label: Text(WorkerStrings.of(context).receiptViewPhoto),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return FutureBuilder(
      future: _bytes,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _layout(
            const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator.adaptive(),
              ),
            ),
            null,
          );
        }
        final bytes = snapshot.data;
        if (bytes == null) {
          final offline =
              snapshot.error is ApiFailure &&
              (snapshot.error as ApiFailure).unavailable;
          return _layout(
            Center(
              child: Tooltip(
                message: offline
                    ? strings.evidencePreviewOffline
                    : strings.photoUnavailable,
                child: IconButton(
                  icon: Icon(
                    offline ? Icons.cloud_off_outlined : Icons.refresh,
                  ),
                  onPressed: offline
                      ? null
                      : () => setState(
                          () => _bytes = widget.controller.previewRemote(
                            widget.entry,
                          ),
                        ),
                ),
              ),
            ),
            null,
          );
        }
        void open() => showDialog<void>(
          context: context,
          builder: (context) => Dialog(
            child: InteractiveViewer(
              child: Image.memory(bytes, semanticLabel: strings.photoPreview),
            ),
          ),
        );
        return _layout(
          InkWell(
            onTap: open,
            child: Image.memory(
              bytes,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Tooltip(
                message: strings.photoUnavailable,
                child: const Icon(Icons.broken_image_outlined),
              ),
              cacheWidth: 210,
              semanticLabel: strings.photoPreview,
            ),
          ),
          open,
        );
      },
    );
  }
}

String _addLabel(WorkerStrings strings, ReceiptPhotoKind kind) =>
    switch (kind) {
      ReceiptPhotoKind.receipt => strings.addReceiptPhoto,
      ReceiptPhotoKind.line => strings.addLinePhoto,
      ReceiptPhotoKind.piece => strings.addPiecePhoto,
      ReceiptPhotoKind.damage => strings.addDamagePhoto,
      ReceiptPhotoKind.cartonLabel => strings.deliveryCartonLabel,
      ReceiptPhotoKind.customerMark => strings.deliveryCustomerMark,
      ReceiptPhotoKind.supplierReceipt => strings.supplierReceiptPhoto,
      ReceiptPhotoKind.supplierInvoice => strings.supplierInvoicePhoto,
    };

String photoKindLabel(WorkerStrings strings, String kind) =>
    switch (ReceiptPhotoKind.values.byName(kind)) {
      ReceiptPhotoKind.receipt => strings.receiptPhotos,
      ReceiptPhotoKind.line => strings.linePhotos,
      ReceiptPhotoKind.piece => strings.piecePhoto,
      ReceiptPhotoKind.damage => strings.damagePhoto,
      ReceiptPhotoKind.cartonLabel => strings.deliveryCartonLabel,
      ReceiptPhotoKind.customerMark => strings.deliveryCustomerMark,
      ReceiptPhotoKind.supplierReceipt => strings.supplierReceiptPhoto,
      ReceiptPhotoKind.supplierInvoice => strings.supplierInvoicePhoto,
    };
