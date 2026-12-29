import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../api/receipt_evidence.dart';
import '../../api/receipt_sync.dart';
import '../../api/worker_api.dart';
import '../../api/worker_review.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../offline/office_reply_store.dart';
import '../../offline/worker_database.dart';
import '../photos/photo_capture.dart';
import '../photos/receipt_photo_controller.dart';
import '../photos/receipt_photo_evidence.dart';
import '../../shared/widgets/worker_workflow.dart';
import 'office_request_labels.dart';
import 'office_request_screen.dart';
import 'office_requests.dart';
import 'office_sync_status.dart';

class OfficeReplyScreen extends StatefulWidget {
  const OfficeReplyScreen({
    super.key,
    required this.requests,
    required this.review,
    required this.receipt,
    required this.issueId,
    this.photos,
    this.onOpenSync,
  });

  final OfficeRequests requests;
  final WorkerReview review;
  final ReceiptAcknowledgment receipt;
  final String issueId;
  final ReceiptPhotoController? photos;
  final VoidCallback? onOpenSync;

  @override
  State<OfficeReplyScreen> createState() => _OfficeReplyScreenState();
}

class _OfficeReplyScreenState extends State<OfficeReplyScreen> {
  late WorkerReview _review = widget.review;
  late ReceiptAcknowledgment _receipt = widget.receipt;
  late int _base = _review.revision;
  late final _key = widget.requests.key(_review.id, widget.issueId);
  final _note = TextEditingController();
  final _edits = <String, Map<String, String>>{};
  String? _command;
  bool _loading = true;
  Future<ReceiptEvidenceManifest?>? _manifest;
  bool _saving = false;
  bool _capturing = false;
  bool _stale = false;
  bool _refreshFailed = false;
  String? _error;
  int _fieldGeneration = 0;
  Future<void> _writes = Future.value();
  StreamSubscription<OfficeReplyRow?>? _pendingChanges;

  OfficeReplyStore get store => widget.requests.drafts;
  bool get _active => widget.requests.active;
  ReviewJson? get _issue => _review.issue(widget.issueId);
  bool get _returned => _issue?['status'] == 'returned';
  bool get _needsRebase => _stale || _base != _review.revision;
  bool get _editable =>
      !_loading &&
      !_saving &&
      _command == null &&
      _returned &&
      !_needsRebase &&
      _active;

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  Future<void> _restore() async {
    try {
      final saved = await store.read(_key);
      if (!mounted || !_active) return;
      if (saved != null) {
        final data = jsonDecode(saved.draft) as ReviewJson;
        _note.text = data['note'] as String;
        for (final entry in (data['edits'] as Map).entries) {
          _edits[entry.key as String] = Map<String, String>.from(
            entry.value as Map,
          );
        }
        _base = saved.revision;
        _command = saved.outgoing;
        _stale = saved.needsRebase;
      }
      try {
        _manifest = widget.photos?.evidence(widget.receipt.id);
      } catch (_) {
        _manifest = null;
      }
      setState(() => _loading = false);
      _observePending();
      if (_needsRebase && _command == null) await _reload();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'storage';
        });
      }
    }
  }

  void _observePending() {
    if (_command == null || _pendingChanges != null || !_active) return;
    _pendingChanges = store
        .watch(_key)
        .listen(
          (row) {
            if (!mounted ||
                !_active ||
                _saving ||
                _command == null ||
                row?.outgoing == _command) {
              return;
            }
            if (row == null && ModalRoute.of(context)?.isCurrent == true) {
              Navigator.pop(context);
              return;
            }
            setState(() {
              _command = row?.outgoing;
              _stale = row?.needsRebase ?? false;
              _error = row != null && !_stale ? 'send' : null;
            });
            unawaited(_reload());
          },
          onError: (Object _) {
            if (mounted && _active) setState(() => _error = 'storage');
          },
        );
  }

  @override
  void dispose() {
    _pendingChanges?.cancel();
    _note.dispose();
    super.dispose();
  }

  Future<void> _saveDraft({bool rebase = false}) {
    final revision = rebase ? _review.revision : _base;
    final draft = <String, Object?>{
      'note': _note.text,
      'edits': _edits.map(
        (id, values) => MapEntry(id, Map<String, String>.of(values)),
      ),
    };
    final write = _writes.then((_) async {
      if (_active) {
        await store.save(
          _key,
          revision,
          draft,
          rebase: rebase,
          active: () => _active,
        );
      }
    });
    _writes = write.then<void>(
      (_) {},
      onError: (Object _) {
        if (mounted) setState(() => _error = 'storage');
      },
    );
    return write;
  }

  void _persistEdit() {
    // _writes handles the storage failure and keeps the queue usable.
    unawaited(_saveDraft().then<void>((_) {}, onError: (Object _) {}));
  }

  Future<void> _reload() async {
    try {
      final (review, receipt) = await widget.requests.detail(
        _review.id,
        requireOnline: true,
      );
      if (!mounted || !_active) return;
      setState(() {
        _review = review;
        _receipt = receipt;
        _refreshFailed = false;
        _fieldGeneration++;
      });
    } on ApiFailure catch (error) {
      if (!mounted || !_active) return;
      if (error.status == 403 || error.status == 404) {
        Navigator.pop(context);
      } else {
        setState(() => _refreshFailed = true);
      }
    } catch (_) {
      if (mounted) setState(() => _refreshFailed = true);
    }
  }

  Iterable<String> get _unavailableEdits {
    final current = _review
        .relevantLines(_review.latestLines, _issue)
        .map((line) => line['receiptLineId'])
        .toSet();
    return _edits.keys.where((id) => !current.contains(id));
  }

  Future<void> _rebase() async {
    if (_refreshFailed ||
        widget.requests.offline ||
        _unavailableEdits.isNotEmpty) {
      return;
    }
    setState(() => _saving = true);
    try {
      await _saveDraft(rebase: true);
      if (!mounted || !_active) return;
      setState(() {
        _base = _review.revision;
        _stale = false;
        _saving = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _edit(ReviewJson line, String field, String value) {
    final id = line['receiptLineId'] as String;
    final next = _edits.putIfAbsent(id, () => {});
    if (value ==
        ((line[field] ?? (line['deliveryGoods'] as Map?)?[field])?.toString() ??
            '')) {
      next.remove(field);
    } else {
      next[field] = value;
    }
    if (next.isEmpty) _edits.remove(id);
    setState(() => _error = null);
    _persistEdit();
  }

  List<ReviewJson> _corrections() {
    return [
      for (final entry in _edits.entries) _correction(entry.key, entry.value),
    ];
  }

  ReviewJson _correction(String id, Map<String, String> edits) {
    final fields = <String, Object?>{
      'receiptLineId': id,
      for (final e in edits.entries)
        e.key: officeCorrectionValue(e.key, e.value),
    };
    if (!_review.customerDelivery) return fields;
    final line = _review.latestLines.firstWhere(
      (r) => r['receiptLineId'] == id,
    );
    for (final (basis, value) in [
      ('cbmBasis', 'cbmValue'),
      ('weightBasis', 'weightValue'),
    ]) {
      if (edits.containsKey(basis) || edits.containsKey(value)) {
        final selected = _value(line, basis);
        fields[basis] = selected.isEmpty ? null : selected;
        fields[value] = selected.isEmpty || selected == 'per_carton_dimensions'
            ? null
            : officeCorrectionValue(value, _value(line, value));
        if (selected.isNotEmpty &&
            selected != 'per_carton_dimensions' &&
            fields[value] == null) {
          throw const FormatException();
        }
        if (basis == 'cbmBasis' && selected != 'per_carton_dimensions') {
          fields.addAll({'lengthCm': null, 'widthCm': null, 'heightCm': null});
        }
      }
    }
    return fields;
  }

  Widget _measurementBasis(WorkerStrings s, ReviewJson line, String field) {
    final options = {
      '': s.deliveryBasisUnknown,
      'row_total': s.deliveryBasisRowTotal,
      'per_carton': s.deliveryBasisPerCarton,
      if (field == 'cbmBasis')
        'per_carton_dimensions': s.deliveryBasisDimensions,
    };
    return DropdownButtonFormField<String>(
      key: ValueKey((line['receiptLineId'], field, _fieldGeneration)),
      initialValue: _value(line, field),
      decoration: InputDecoration(
        labelText: field == 'cbmBasis'
            ? s.deliveryVolumeBasis
            : s.deliveryWeightBasis,
      ),
      onChanged: _editable ? (v) => _edit(line, field, v!) : null,
      items: [
        for (final e in options.entries)
          DropdownMenuItem(value: e.key, child: Text(e.value)),
      ],
    );
  }

  Future<void> _send() async {
    if (_saving || !_active || (_command == null && !_editable)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      var command = _command;
      if (command == null) {
        final note = _note.text.trim();
        if (note.isEmpty ||
            note.length > 2000 ||
            _unavailableEdits.isNotEmpty) {
          throw const FormatException();
        }
        if (_review.customerDelivery && _issue != null) {
          final requested = officeEvidenceRequests(_review, _receipt, _issue);
          final local = await widget.photos?.list() ?? [];
          ReceiptEvidenceManifest? manifest;
          try {
            manifest = await _manifest;
          } catch (_) {}
          for (final req in requested) {
            final attached = local.any(
              (photo) => matchesOfficeEvidence(photo, _receipt, req),
            );
            if (!attached &&
                !(manifest?.fulfilled(widget.issueId, req.kind.purpose) ??
                    false)) {
              if (mounted) setState(() => _error = 'required_photo');
              return;
            }
          }
        }
        final corrections = _corrections();
        await _saveDraft();
        if (!_active) return;
        command = await store.freeze(
          _key,
          _base,
          note,
          corrections,
          active: () => _active,
        );
        _command = command;
      }
      await widget.requests.send(_key, command);
      if (mounted && _active) Navigator.pop(context);
    } on FormatException {
      if (mounted) {
        setState(() => _error = _command == null ? 'invalid' : 'send');
      }
    } on ApiFailure catch (error) {
      if (!mounted || !_active) return;
      if (error.status == 403 || error.status == 404) {
        Navigator.pop(context);
        return;
      }
      if (error.code == 'STALE_REVIEW') {
        setState(() {
          _command = null;
          _stale = true;
        });
        await _reload();
      } else {
        final saved = await store.read(_key);
        if (mounted && _active) {
          setState(() {
            _command = saved?.outgoing;
            _error = 'send';
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = _command == null ? 'storage' : 'send');
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        _observePending();
      }
    }
  }

  String _value(ReviewJson line, String field) =>
      _edits[line['receiptLineId']]?[field] ??
      (line[field] ?? (line['deliveryGoods'] as Map?)?[field])?.toString() ??
      '';

  Widget _field(WorkerStrings s, ReviewJson line, String field) {
    final number =
        field != 'modelNo' && field != 'observation' && field != 'observedName';
    return TextFormField(
      key: ValueKey((line['receiptLineId'], field, _fieldGeneration)),
      enabled: _editable,
      initialValue: _value(line, field),
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: _review.customerDelivery && field == 'cartons'
            ? s.deliveryCartonsCounted
            : reviewField(s, field),
      ),
      onChanged: (value) => _edit(line, field, value),
    );
  }

  Future<void> _capture(ReceiptEvidenceRequest request) async {
    final photos = widget.photos;
    if (photos == null || _capturing || !_active) return;
    setState(() => _capturing = true);
    try {
      final source = await choosePhotoSource(context);
      if (source == null || !mounted || !_active) return;
      await photos.captureReviewEvidence(
        scope: widget.requests.scope,
        source: source,
        receipt: _receipt,
        request: request,
      );
    } catch (_) {
      if (mounted) setState(() => _error = 'photo');
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Widget _evidence(
    WorkerStrings s,
    List<ReceiptEvidenceRequest> requests,
    List<ReceiptPhoto> local,
    ReceiptEvidenceManifest? manifest,
  ) {
    final photos = widget.photos;
    if (requests.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        WorkflowSection(s.workflowRequestedEvidence),
        for (final request in requests)
          Builder(
            builder: (context) {
              final matching = local.where(
                (photo) => matchesOfficeEvidence(photo, _receipt, request),
              );
              final uploaded =
                  matching.any((photo) => photo.fileId != null) ||
                  (manifest?.fulfilled(widget.issueId, request.kind.purpose) ??
                      false);
              final queued = matching.any(
                (photo) => photo.failureStatus == null,
              );
              final uploading = matching.any(
                (photo) => photo.id == photos?.uploadingId,
              );
              final failed = matching.isNotEmpty && !queued && !uploaded;
              final status = uploaded
                  ? s.officePhotoSent
                  : queued
                  ? s.officePhotoQueued
                  : failed
                  ? s.officePhotoFailed
                  : s.officePhotoMissing;
              return WorkflowPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Row(
                      spacing: 8,
                      children: [
                        WorkflowIcon(
                          uploaded
                              ? Icons.check_circle_outline
                              : Icons.image_outlined,
                          tone: uploaded
                              ? WorkerTone.success
                              : WorkerTone.accent,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                officeEvidenceName(s, request),
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              Text(
                                officeEvidenceScope(s, _receipt, request),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (uploading)
                          const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          Flexible(
                            child: WorkflowBadge(
                              status,
                              tone: uploaded
                                  ? WorkerTone.success
                                  : WorkerTone.attention,
                            ),
                          ),
                      ],
                    ),
                    if (_editable && photos != null)
                      Wrap(
                        spacing: 8,
                        children: [
                          if (!uploaded)
                            OutlinedButton.icon(
                              onPressed: _capturing
                                  ? null
                                  : () => _capture(request),
                              icon: const Icon(Icons.photo_camera_outlined),
                              label: Text(s.officeAddPhoto),
                            ),
                          if (failed &&
                              matching.any((photo) => photo.retryable))
                            TextButton(
                              onPressed: photos.kick,
                              child: Text(s.retry),
                            ),
                        ],
                      ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    if (photos == null) return _screen(context, const [], null);
    return ListenableBuilder(
      listenable: photos,
      builder: (context, _) => FutureBuilder(
        future: photos.list(),
        builder: (context, snapshot) => FutureBuilder(
          future: _manifest,
          builder: (context, manifest) =>
              _screen(context, snapshot.data ?? const [], manifest.data),
        ),
      ),
    );
  }

  Widget _screen(
    BuildContext context,
    List<ReceiptPhoto> local,
    ReceiptEvidenceManifest? manifest,
  ) {
    final s = WorkerStrings.of(context);
    final requested = officeEvidenceRequests(_review, _receipt, _issue);
    final missingPhoto =
        _review.customerDelivery &&
        requested.any(
          (req) =>
              !local.any(
                (photo) => matchesOfficeEvidence(photo, _receipt, req),
              ) &&
              !(manifest?.fulfilled(widget.issueId, req.kind.purpose) ?? false),
        );
    final t = Theme.of(context).textTheme;
    final packs = _review.relevantLines(_review.latestLines, _issue);
    final notice = switch (_error) {
      'storage' => s.officeSaveFailed,
      'invalid' => s.officeInvalid,
      'send' => s.officeReplyFailed,
      'photo' => s.officePhotoFailed,
      'required_photo' => s.officeAttachToSend,
      _ => null,
    };
    final question = _review.question(widget.issueId);
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      appBar: AppBar(backgroundColor: workerWorkflowBackground),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                children: [
                  WorkflowHeading(
                    s.officeReply,
                    subtitle: '${_receipt.number} · ${s.officeRevision(_base)}',
                  ),
                  OfficeSyncStatus(
                    requests: widget.requests,
                    reviewId: _review.id,
                  ),
                  if (_command == null && question != null) ...[
                    const SizedBox(height: 12),
                    WorkflowNotice(
                      title: s.officeQuestion,
                      message: question['note'] as String?,
                      metadata: reviewEventMetadata(context, _review, question),
                      icon: Icons.chat_bubble_outline,
                      tone: WorkerTone.accent,
                    ),
                  ],
                  if (notice != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(notice),
                    ),
                  if (_command != null) ...[
                    const SizedBox(height: 12),
                    WorkflowNotice(
                      title: s.workflowReplyQueued,
                      message: s.officeReplay,
                      icon: Icons.cloud_off_outlined,
                      tone: WorkerTone.attention,
                    ),
                  ] else if (_needsRebase) ...[
                    const SizedBox(height: 12),
                    Text(s.officeStale),
                    if (_refreshFailed)
                      TextButton(onPressed: _reload, child: Text(s.retry))
                    else ...[
                      OfficeComparison(
                        review: _review,
                        issue: _issue,
                        lines: _review.latestLines,
                      ),
                      if (_unavailableEdits.isNotEmpty) ...[
                        Text(s.officeLineUnavailable),
                        TextButton(
                          onPressed: () {
                            for (final id in _unavailableEdits.toList()) {
                              _edits.remove(id);
                            }
                            setState(() => _fieldGeneration++);
                            _persistEdit();
                          },
                          child: Text(s.officeClearEdits),
                        ),
                      ],
                      if (_returned)
                        OutlinedButton(
                          onPressed: _saving || _unavailableEdits.isNotEmpty
                              ? null
                              : _rebase,
                          child: Text(s.officeRebase),
                        ),
                    ],
                  ],
                  if (!_returned && _command == null) ...[
                    const SizedBox(height: 12),
                    Text(s.officeReplyClosed),
                  ],
                  for (final (index, line) in packs.indexed) ...[
                    const SizedBox(height: 14),
                    WorkflowPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          if (_review.customerDelivery)
                            Text(
                              officeEvidenceScope(s, _receipt, (
                                kind: ReceiptPhotoKind.line,
                                receiptLineId: line['receiptLineId'] as String,
                              )),
                              style: t.bodySmall,
                            )
                          else
                            Text(
                              packs.length > 1
                                  ? s.officePack(index + 1)
                                  : s.officePacking,
                              style: t.titleMedium,
                            ),
                          if (_review.productFor(line) case final product?)
                            ReviewProductRow(product: product)
                          else if (line['observedName'] case final String name)
                            Text(name, style: t.titleMedium),
                          if (line['modelNo'] case final String model)
                            Text(
                              model,
                              style: t.bodySmall?.copyWith(
                                color: JahezColors.muted,
                              ),
                            ),
                          const Divider(height: 1),
                          if (_review.customerDelivery) ...[
                            _field(s, line, 'cartons'),
                            Row(
                              spacing: 8,
                              children: [
                                Expanded(child: Text(s.officeCarrierLabel)),
                                Text(
                                  _value(line, 'declaredCartons').isEmpty
                                      ? s.deliveryBasisUnknown
                                      : _value(line, 'declaredCartons'),
                                ),
                              ],
                            ),
                          ] else ...[
                            Row(
                              spacing: 8,
                              children: [
                                Expanded(child: _field(s, line, 'cartons')),
                                const Text('×'),
                                Expanded(
                                  child: _field(s, line, 'unitsPerCarton'),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Expanded(child: Text(s.officePieces)),
                                Text(_previewTotal(line)),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  _evidence(s, requested, local, manifest),
                  const SizedBox(height: 12),
                  WorkflowSection(s.officeNoteRequired),
                  TextFormField(
                    controller: _note,
                    enabled: _editable,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 2000,
                    decoration: InputDecoration(
                      hintText: s.officeNote,
                      alignLabelWithHint: true,
                    ),
                    onChanged: (_) {
                      setState(() => _error = null);
                      _persistEdit();
                    },
                  ),
                  for (final line in packs) ...[
                    const SizedBox(height: 8),
                    WorkflowPanel(
                      padding: EdgeInsets.zero,
                      child: ExpansionTile(
                        childrenPadding: const EdgeInsets.fromLTRB(
                          12,
                          0,
                          12,
                          12,
                        ),
                        shape: const Border(),
                        collapsedShape: const Border(),
                        title: Text(
                          packs.length > 1
                              ? '${s.officeOtherFields} · ${line['observedName'] ?? line['modelNo'] ?? s.officePacking}'
                              : s.officeOtherFields,
                        ),
                        children: [
                          for (final field in [
                            'totalUnits',
                            'modelNo',
                            if (line['unexpectedKind'] != null ||
                                _review.customerDelivery)
                              'observedName',
                            if (_review.customerDelivery) 'unitsPerCarton',
                            if (!_review.customerDelivery) ...[
                              'lengthCm',
                              'widthCm',
                              'heightCm',
                            ],
                            if (!_review.customerDelivery) 'weightKg',
                            'observation',
                          ])
                            Padding(
                              padding: const EdgeInsets.only(bottom: 9),
                              child: _field(s, line, field),
                            ),
                          if (_review.customerDelivery) ...[
                            _measurementBasis(s, line, 'cbmBasis'),
                            const SizedBox(height: 9),
                            if (_value(line, 'cbmBasis') ==
                                'per_carton_dimensions')
                              for (final field in [
                                'lengthCm',
                                'widthCm',
                                'heightCm',
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 9),
                                  child: _field(s, line, field),
                                )
                            else if (_value(line, 'cbmBasis').isNotEmpty)
                              _field(s, line, 'cbmValue'),
                            const SizedBox(height: 9),
                            _measurementBasis(s, line, 'weightBasis'),
                            const SizedBox(height: 9),
                            if (_value(line, 'weightBasis').isNotEmpty)
                              _field(s, line, 'weightValue'),
                            const SizedBox(height: 9),
                          ],
                          DropdownButtonFormField<String>(
                            key: ValueKey((
                              line['receiptLineId'],
                              _fieldGeneration,
                            )),
                            initialValue: _value(line, 'condition'),
                            decoration: InputDecoration(
                              labelText: s.officeCondition,
                            ),
                            items: [
                              DropdownMenuItem(
                                value: 'ok',
                                child: Text(s.officeGood),
                              ),
                              DropdownMenuItem(
                                value: 'damaged',
                                child: Text(s.officeDamaged),
                              ),
                            ],
                            onChanged: _editable
                                ? (value) => _edit(line, 'condition', value!)
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
      bottomNavigationBar: _loading
          ? null
          : WorkflowFooter(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_command != null && widget.onOpenSync != null)
                    OutlinedButton.icon(
                      onPressed: widget.onOpenSync,
                      icon: const Icon(Icons.cloud_upload_outlined),
                      label: Text(s.workflowViewSync),
                    ),
                  if (_review.customerDelivery &&
                      _editable &&
                      (missingPhoto || _note.text.trim().isEmpty))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        missingPhoto
                            ? s.officeAttachToSend
                            : s.officeNoteToSend,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  if (_command == null || widget.onOpenSync == null)
                    FilledButton(
                      onPressed:
                          _saving ||
                              _command == null &&
                                  (!_editable ||
                                      _review.customerDelivery &&
                                          (missingPhoto ||
                                              _note.text.trim().isEmpty))
                          ? null
                          : _send,
                      child: _saving
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _command == null
                                  ? s.officeSend
                                  : s.officeRetryReply,
                            ),
                    ),
                ],
              ),
            ),
    );
  }

  String _previewTotal(ReviewJson line) {
    final values = _edits[line['receiptLineId']];
    if (values == null ||
        (!values.containsKey('cartons') &&
            !values.containsKey('unitsPerCarton'))) {
      return _value(line, 'totalUnits');
    }
    final cartons = int.tryParse(_value(line, 'cartons'));
    final units = int.tryParse(_value(line, 'unitsPerCarton'));
    final explicit = values['totalUnits'];
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return cartons != null && units != null ? (cartons * units).toString() : '';
  }
}

Object? officeCorrectionValue(String field, String input) {
  final value = input.trim();
  switch (field) {
    case 'cartons':
    case 'unitsPerCarton':
    case 'totalUnits':
      if (value.isEmpty && field != 'cartons') return null;
      final count = int.tryParse(value);
      if (count == null || count <= 0 || count > 2147483647) {
        throw const FormatException();
      }
      return count;
    case 'cbmBasis':
    case 'weightBasis':
      if (value.isEmpty) return null;
      if (value == 'row_total' ||
          value == 'per_carton' ||
          field == 'cbmBasis' && value == 'per_carton_dimensions') {
        return value;
      }
      throw const FormatException();
    case 'cbmValue':
    case 'weightValue':
    case 'lengthCm':
    case 'widthCm':
    case 'heightCm':
    case 'weightKg':
      if (value.isEmpty) return null;
      final measurement = double.tryParse(value.replaceAll(',', '.'));
      final max = field == 'cbmValue'
          ? 1000000
          : field == 'weightKg' || field == 'weightValue'
          ? 1000000000
          : 100000000;
      if (measurement == null ||
          !measurement.isFinite ||
          measurement < 0 ||
          measurement >= max) {
        throw const FormatException();
      }
      return measurement;
    case 'condition':
      if (value != 'ok' && value != 'damaged') throw const FormatException();
      return value;
    case 'modelNo':
    case 'observedName':
    case 'observation':
      if (value.length > 2000) throw const FormatException();
      return value.isEmpty ? null : value;
    default:
      throw const FormatException();
  }
}
