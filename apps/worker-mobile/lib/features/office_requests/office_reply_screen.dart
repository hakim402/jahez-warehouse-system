import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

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
import '../../shared/widgets/worker_workflow.dart';
import '../../shared/widgets/worker_photo_preview.dart';
import 'office_detail_link.dart';
import '../../shared/widgets/worker_basis_selector.dart';
import 'office_request_labels.dart';
import 'office_request_screen.dart' show OfficeComparison;
import '../../shared/widgets/product_thumbnail.dart';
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
  Map<String, Map<String, String>>? _drawerEdits;
  final _totalOnly = <String, bool>{};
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
    if (!_editable) return;
    final id = line['receiptLineId'] as String;
    final target = _drawerEdits ?? _edits;
    final next = target.putIfAbsent(id, () => {});
    if (value ==
        ((line[field] ?? (line['deliveryGoods'] as Map?)?[field])?.toString() ??
            '')) {
      next.remove(field);
    } else {
      next[field] = value;
    }
    if (next.isEmpty) target.remove(id);
    setState(() => _error = null);
    if (_drawerEdits == null) _persistEdit();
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
    final current = _review.latestLines.firstWhere(
      (line) => line['receiptLineId'] == id,
    );
    if (edits.keys.any(
          const {'cartons', 'unitsPerCarton', 'totalUnits'}.contains,
        ) &&
        _value(current, 'unitsPerCarton').isNotEmpty) {
      fields['totalUnits'] = officeCorrectionValue(
        'totalUnits',
        _previewTotal(current),
      );
    }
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

  Widget _measurementBasis(
    WorkerStrings s,
    ReviewJson line,
    String field,
    VoidCallback refresh,
  ) {
    final options = {
      '': s.deliveryBasisUnknown,
      'row_total': s.deliveryBasisRowTotal,
      'per_carton': s.deliveryBasisPerCarton,
      if (field == 'cbmBasis')
        'per_carton_dimensions': s.deliveryBasisDimensions,
    };
    return WorkerBasisSelector(
      key: ValueKey((line['receiptLineId'], field)),
      label: field == 'cbmBasis'
          ? s.deliveryVolumeBasis
          : s.deliveryWeightBasis,
      value: options.containsKey(_value(line, field))
          ? _value(line, field)
          : '',
      options: options,
      onChanged: !_editable
          ? null
          : (value) {
              _edit(line, field, value);
              refresh();
            },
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
      (_drawerEdits ?? _edits)[line['receiptLineId']]?[field] ??
      (line[field] ?? (line['deliveryGoods'] as Map?)?[field])?.toString() ??
      '';

  String? _fieldError(WorkerStrings s, ReviewJson line, String field) {
    final value = _value(line, field).trim();
    final basis = _value(line, 'cbmBasis');
    final required =
        (field == 'cbmValue' &&
            basis.isNotEmpty &&
            basis != 'per_carton_dimensions') ||
        (const ['lengthCm', 'widthCm', 'heightCm'].contains(field) &&
            basis == 'per_carton_dimensions') ||
        (field == 'weightValue' && _value(line, 'weightBasis').isNotEmpty);
    if (required && value.isEmpty) return s.deliveryRequired;
    if (const {'cartons', 'unitsPerCarton', 'totalUnits'}.contains(field)) {
      final total = int.tryParse(_previewTotal(line));
      if (total != null && (total <= 0 || total > 2147483647)) {
        return s.workerInvalidValue;
      }
    }
    try {
      officeCorrectionValue(field, value);
    } on FormatException {
      return s.workerInvalidValue;
    }
    return null;
  }

  Future<bool> _saveDrawer(ReviewJson line, bool measurements) async {
    if (!_editable || _drawerEdits == null) return false;
    final s = WorkerStrings.of(context);
    final fields = measurements
        ? [
            'cbmBasis',
            'cbmValue',
            'lengthCm',
            'widthCm',
            'heightCm',
            'weightBasis',
            'weightValue',
          ]
        : ['observedName', 'modelNo', 'observation', 'condition'];
    if (fields.any((field) => _fieldError(s, line, field) != null)) {
      return false;
    }
    if (measurements) {
      final basis = _value(line, 'cbmBasis');
      final required = [
        if (basis == 'per_carton_dimensions') ...[
          'lengthCm',
          'widthCm',
          'heightCm',
        ] else if (basis.isNotEmpty)
          'cbmValue',
        if (_value(line, 'weightBasis').isNotEmpty) 'weightValue',
      ];
      if (required.any((field) => _value(line, field).trim().isEmpty)) {
        setState(() => _error = 'invalid');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.workerMeasurementsRequired)));
        return false;
      }
    }
    final previous = {
      for (final e in _edits.entries) e.key: Map<String, String>.of(e.value),
    };
    _edits
      ..clear()
      ..addAll(_drawerEdits!);
    try {
      await _saveDraft();
    } catch (_) {
      _edits
        ..clear()
        ..addAll(previous);
      return false;
    }
    if (!mounted || !_active) return false;
    _drawerEdits = null;
    setState(() {});
    return true;
  }

  Widget _field(
    WorkerStrings s,
    ReviewJson line,
    String field, {
    bool topLabel = false,
    VoidCallback? onEdited,
  }) {
    final number =
        field != 'modelNo' && field != 'observation' && field != 'observedName';
    final label = _review.customerDelivery && field == 'cartons'
        ? s.deliveryCountedCartons
        : reviewField(s, field);
    final input = TextFormField(
      key: ValueKey((line['receiptLineId'], field, _fieldGeneration)),
      enabled: _editable,
      initialValue: _value(line, field),
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: topLabel ? null : label,
        errorText: _fieldError(s, line, field),
      ),
      onChanged: (value) {
        _edit(line, field, value);
        onEdited?.call();
      },
    );
    if (!topLabel) return input;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: JahezColors.muted),
        ),
        const SizedBox(height: 6),
        input,
      ],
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
    final missing = requests
        .where(
          (req) =>
              !local.any(
                (photo) => matchesOfficeEvidence(photo, _receipt, req),
              ) &&
              !(manifest?.fulfilled(widget.issueId, req.kind.purpose) ?? false),
        )
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkflowSection(
          requests.length == 1
              ? s.officeRequestedPhoto
              : s.officeRequestedPhotos,
          trailing: missing == 0
              ? null
              : WorkflowBadge(
                  s.replyMissingPhotos(missing),
                  tone: WorkerTone.attention,
                ),
        ),
        WorkflowPanel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, request) in requests.indexed) ...[
                if (index > 0)
                  const Divider(height: 1, color: JahezColors.border),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Builder(
                    builder: (context) {
                      final matching = local.where(
                        (photo) =>
                            matchesOfficeEvidence(photo, _receipt, request),
                      );
                      final uploaded =
                          matching.any((photo) => photo.fileId != null) ||
                          (manifest?.fulfilled(
                                widget.issueId,
                                request.kind.purpose,
                              ) ??
                              false);
                      final queued = matching.any(
                        (photo) => photo.failureStatus == null,
                      );
                      final uploading = matching.any(
                        (photo) => photo.id == photos?.uploadingId,
                      );
                      final failed =
                          matching.isNotEmpty && !queued && !uploaded;
                      final status = uploaded
                          ? s.officePhotoSent
                          : queued
                          ? s.officePhotoQueued
                          : failed
                          ? s.officePhotoFailed
                          : s.officePhotoMissing;
                      final recent = matching.lastOrNull;
                      final confirmed = manifest
                          ?.entriesFor(
                            request.kind.purpose,
                            request.receiptLineId,
                          )
                          .firstOrNull;

                      final action = uploading
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : !_editable || photos == null
                          ? null
                          : failed && matching.any((photo) => photo.retryable)
                          ? TextButton(
                              onPressed: photos.kick,
                              child: Text(s.retry),
                            )
                          : uploaded
                          ? TextButton(
                              onPressed: _capturing
                                  ? null
                                  : () => _capture(request),
                              child: Text(s.officeReplacePhoto),
                            )
                          : OutlinedButton.icon(
                              onPressed: _capturing
                                  ? null
                                  : () => _capture(request),
                              icon: const Icon(
                                Icons.photo_camera_outlined,
                                size: 17,
                              ),
                              label: Text(s.officeAddPhoto),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                            );
                      final information = Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 10,
                        children: [
                          if (photos != null &&
                              (recent != null || confirmed != null))
                            _ReplyPhotoThumbnail(
                              key: ValueKey((
                                recent?.id,
                                recent?.fileId,
                                confirmed?.id,
                              )),
                              load: () => recent != null
                                  ? photos.preview(recent)
                                  : photos.previewRemote(confirmed!),
                            )
                          else
                            const WorkflowIcon(Icons.image_outlined),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  officeEvidenceName(s, request),
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  officeEvidenceScope(s, _receipt, request),
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: JahezColors.muted),
                                ),
                                const SizedBox(height: 5),
                                WorkflowBadge(
                                  status,
                                  tone: uploaded
                                      ? WorkerTone.success
                                      : WorkerTone.attention,
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                      return LayoutBuilder(
                        builder: (context, constraints) {
                          final stacked =
                              constraints.maxWidth < 300 ||
                              MediaQuery.textScalerOf(context).scale(14) > 19;
                          if (stacked) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                information,
                                if (action != null)
                                  Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: action,
                                  ),
                              ],
                            );
                          }
                          return Row(
                            spacing: 8,
                            children: [
                              Expanded(child: information),
                              ?action,
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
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
      appBar: AppBar(
        backgroundColor: workerWorkflowBackground,
        centerTitle: true,
        title: Text(s.officeReply),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                children: [
                  WorkflowPanel(
                    color: JahezColors.lavender,
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      spacing: 12,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _receipt.number,
                                style: t.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                s.officeRevision(_base),
                                style: t.bodyMedium?.copyWith(
                                  color: JahezColors.muted,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                s.replyUpdateHint,
                                style: t.bodySmall?.copyWith(
                                  color: JahezColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Image.asset(
                          'assets/brand/receiving-review.png',
                          width: 64,
                          height: 72,
                          excludeFromSemantics: true,
                        ),
                      ],
                    ),
                  ),
                  if (widget.requests.offline ||
                      widget.requests.cachedDetails.contains(_review.id))
                    OfficeSyncStatus(
                      requests: widget.requests,
                      reviewId: _review.id,
                    ),
                  if (_command == null && question != null) ...[
                    const SizedBox(height: 12),
                    WorkflowPanel(
                      padding: EdgeInsets.zero,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: BorderDirectional(
                            start: BorderSide(
                              color: WorkerTone.attention.foreground,
                              width: 3,
                            ),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            spacing: 12,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const WorkflowIcon(
                                Icons.chat_bubble_outline,
                                tone: WorkerTone.attention,
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.reviewOfficeRequest,
                                      style: t.titleMedium,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      reviewEventMetadata(
                                        context,
                                        _review,
                                        question,
                                      ),
                                      style: t.bodySmall?.copyWith(
                                        color: JahezColors.muted,
                                      ),
                                    ),
                                    if (question['note']
                                        case final String note) ...[
                                      const SizedBox(height: 10),
                                      Text(note, style: t.bodyMedium),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  WorkflowSection(
                    s.officeYourReply,
                    trailing: Text(
                      s.deliveryRequired,
                      style: t.bodySmall?.copyWith(color: JahezColors.muted),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _note,
                    enabled: _editable,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 2000,
                    decoration: InputDecoration(
                      hintText: s.replyNoteHint,
                      counterText: '',
                      alignLabelWithHint: true,
                    ),
                    onChanged: (_) {
                      setState(() => _error = null);
                      _persistEdit();
                    },
                  ),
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
                  WorkflowSection(s.deliverySummaryGoods),
                  for (final (index, line) in packs.indexed) ...[
                    if (index > 0) const SizedBox(height: 12),
                    WorkflowPanel(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _goodsHeading(context, s, line, index),
                          const Divider(height: 24, color: JahezColors.border),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 12,
                            children: [
                              Expanded(
                                child: _field(
                                  s,
                                  line,
                                  'cartons',
                                  topLabel: true,
                                ),
                              ),
                              Expanded(
                                child: _field(
                                  s,
                                  line,
                                  _usesTotal(line)
                                      ? 'totalUnits'
                                      : 'unitsPerCarton',
                                  topLabel: true,
                                ),
                              ),
                            ],
                          ),
                          TextButton(
                            onPressed: !_editable
                                ? null
                                : () {
                                    final total = _previewTotal(line);
                                    final totalOnly = _usesTotal(line);
                                    if (totalOnly) {
                                      _totalOnly[line['receiptLineId']
                                              as String] =
                                          false;
                                      _edit(line, 'unitsPerCarton', '');
                                      _edit(line, 'totalUnits', '');
                                    } else {
                                      _totalOnly[line['receiptLineId']
                                              as String] =
                                          true;
                                      _edit(line, 'unitsPerCarton', '');
                                      _edit(line, 'totalUnits', total);
                                    }
                                    setState(() => _fieldGeneration++);
                                  },
                            child: Text(
                              _usesTotal(line) ? s.countByPack : s.countOnly,
                            ),
                          ),
                          const SizedBox(height: 12),
                          WorkflowPanel(
                            color: JahezColors.lavender,
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              children: [
                                Expanded(child: Text(s.officeObservedTotal)),
                                Text(
                                  _previewTotal(line).isEmpty
                                      ? '—'
                                      : _previewTotal(line),
                                  style: t.titleSmall,
                                ),
                              ],
                            ),
                          ),
                          if (_review.customerDelivery)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Expanded(child: Text(s.officeCarrierLabel)),
                                  Flexible(
                                    child: Text(
                                      _value(line, 'declaredCartons').isEmpty
                                          ? s.deliveryBasisUnknown
                                          : _value(line, 'declaredCartons'),
                                      style: t.titleSmall,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          for (final measurements in [true, false]) ...[
                            const Divider(height: 1, color: JahezColors.border),
                            OfficeDetailLink(
                              icon: measurements
                                  ? Icons.straighten
                                  : Icons.inventory_2_outlined,
                              onOpen: () => _drawerEdits = {
                                for (final entry in _edits.entries)
                                  entry.key: Map<String, String>.of(
                                    entry.value,
                                  ),
                              },
                              onSave: () => _saveDrawer(line, measurements),
                              onClosed: () {
                                _drawerEdits = null;
                                if (mounted) setState(() => _fieldGeneration++);
                              },
                              title: measurements
                                  ? s.sizeAndWeight
                                  : s.requestProductDetails,
                              editable: _editable,
                              subtitle:
                                  '${_receipt.number} · ${s.officeRevision(_base)}',
                              body: StatefulBuilder(
                                builder: (context, update) => _observedFields(
                                  s,
                                  line,
                                  () => update(() {}),
                                  measurements: measurements,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  _evidence(s, requested, local, manifest),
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
                  if (_editable && (missingPhoto || _note.text.trim().isEmpty))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        missingPhoto && _note.text.trim().isEmpty
                            ? s.replyCompleteRequired
                            : missingPhoto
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
                                      missingPhoto ||
                                      _note.text.trim().isEmpty ||
                                      !_validCorrections)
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

  Widget _goodsHeading(
    BuildContext context,
    WorkerStrings s,
    ReviewJson line,
    int index,
  ) {
    final product = _review.productFor(line);
    final name =
        product?.nameFor(Localizations.localeOf(context).languageCode) ??
        line['observedName']?.toString() ??
        s.officePacking;
    final model = _value(line, 'modelNo');
    final fallback = const WorkflowIcon(Icons.inventory_2_outlined);
    final t = Theme.of(context).textTheme;
    return Row(
      spacing: 10,
      children: [
        if (product?.photoUrl case final reference?)
          ProductThumbnail(reference: reference, size: 42, fallback: fallback)
        else
          fallback,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: t.titleMedium),
              Text(
                [
                  if (model.isNotEmpty) '${s.officeModel} $model',
                  s.deliveryRowShort(index + 1),
                ].join(' · '),
                style: t.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _observedFields(
    WorkerStrings s,
    ReviewJson line,
    VoidCallback refresh, {
    required bool measurements,
  }) {
    final text = Theme.of(context).textTheme;
    Widget field(String name) =>
        _field(s, line, name, topLabel: true, onEdited: refresh);
    final totals = _review.customerDelivery && measurements
        ? _measurementTotals(s, line)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkflowPanel(
          color: JahezColors.lavender,
          child: Row(
            spacing: 10,
            children: [
              const WorkflowIcon(Icons.inventory_2_outlined),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _value(line, 'observedName').isEmpty
                          ? s.workflowItemPhoto
                          : _value(line, 'observedName'),
                      style: text.titleMedium,
                    ),
                    Text(
                      [
                        if (_value(line, 'modelNo').isNotEmpty)
                          s.receivingModel(_value(line, 'modelNo')),
                        s.dispatchCartons(
                          int.tryParse(_value(line, 'cartons')) ?? 0,
                        ),
                      ].join(' · '),
                      style: text.bodySmall?.copyWith(color: JahezColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (measurements) ...[
          if (!_review.customerDelivery) ...[
            WorkflowSection(s.deliverySizeSection),
            WorkflowPanel(
              child: Column(
                spacing: 12,
                children: [
                  for (final name in [
                    'lengthCm',
                    'widthCm',
                    'heightCm',
                    'weightKg',
                  ])
                    field(name),
                ],
              ),
            ),
          ] else ...[
            WorkflowSection(s.deliveryVolume),
            _measurementBasis(s, line, 'cbmBasis', refresh),
            const SizedBox(height: 12),
            if (_value(line, 'cbmBasis') == 'per_carton_dimensions') ...[
              WorkflowPanel(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final fields = [
                      for (final name in ['lengthCm', 'widthCm', 'heightCm'])
                        field(name),
                    ];
                    if (constraints.maxWidth < 280 ||
                        MediaQuery.textScalerOf(context).scale(14) > 19) {
                      return Column(spacing: 12, children: fields);
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        for (final input in fields) Expanded(child: input),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 6),
              Text(
                s.replyDimensionsHelp,
                style: text.bodySmall?.copyWith(color: JahezColors.muted),
              ),
            ] else if (_value(line, 'cbmBasis').isNotEmpty)
              WorkflowPanel(child: field('cbmValue')),
            WorkflowSection(s.officeWeight),
            _measurementBasis(s, line, 'weightBasis', refresh),
            if (_value(line, 'weightBasis').isNotEmpty) ...[
              const SizedBox(height: 12),
              WorkflowPanel(child: field('weightValue')),
              if (_value(line, 'weightBasis') == 'per_carton') ...[
                const SizedBox(height: 6),
                Text(
                  s.replyWeightHelp,
                  style: text.bodySmall?.copyWith(color: JahezColors.muted),
                ),
              ],
            ],
            const SizedBox(height: 16),
            WorkflowPanel(
              color: JahezColors.lavender,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      const Icon(
                        Icons.calculate_outlined,
                        color: JahezColors.deep,
                      ),
                      Expanded(
                        child: Text(
                          s.replyCalculatedTotals,
                          style: text.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            Text(s.deliveryVolume, style: text.bodySmall),
                            Text(totals!.$1, style: text.titleMedium),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            Text(s.officeWeight, style: text.bodySmall),
                            Text(totals.$2, style: text.titleMedium),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ] else ...[
          WorkflowSection(s.deliveryPackingSection),
          WorkflowPanel(
            child: Row(
              children: [
                Expanded(child: Text(s.officeObservedTotal)),
                Text(
                  _previewTotal(line).isEmpty ? '—' : _previewTotal(line),
                  style: text.titleMedium,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(s.workerPackingOnReply, style: text.bodySmall),
          WorkflowSection(s.deliverySummaryGoods),
          WorkflowPanel(
            child: Column(
              spacing: 12,
              children: [
                for (final name in [
                  if (line['unexpectedKind'] != null ||
                      _review.customerDelivery)
                    'observedName',
                  'modelNo',
                  'observation',
                ])
                  field(name),
              ],
            ),
          ),
          WorkflowSection(s.officeCondition),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              for (final condition in ['ok', 'damaged'])
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: !_editable
                        ? null
                        : () {
                            _edit(line, 'condition', condition);
                            refresh();
                          },
                    style: OutlinedButton.styleFrom(
                      backgroundColor: _value(line, 'condition') == condition
                          ? (condition == 'ok'
                                ? WorkerTone.success.background
                                : WorkerTone.attention.background)
                          : Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 14,
                      ),
                    ),
                    icon: Icon(
                      _value(line, 'condition') == condition
                          ? Icons.check_circle_outline
                          : Icons.inventory_2_outlined,
                      size: 18,
                    ),
                    label: Text(
                      condition == 'ok' ? s.officeGood : s.officeDamaged,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  (String, String) _measurementTotals(WorkerStrings s, ReviewJson line) {
    double? number(String field) => double.tryParse(_value(line, field));
    final count = number('cartons');
    double? volume = number('cbmValue');
    final basis = _value(line, 'cbmBasis');
    if (basis == 'per_carton_dimensions') {
      final l = number('lengthCm'),
          w = number('widthCm'),
          h = number('heightCm');
      volume = l == null || w == null || h == null || count == null
          ? null
          : l * w * h * count / 1000000;
    } else if (basis == 'per_carton') {
      volume = volume == null || count == null ? null : volume * count;
    } else if (basis != 'row_total') {
      volume = null;
    }
    var weight = number('weightValue');
    if (_value(line, 'weightBasis') == 'per_carton') {
      weight = weight == null || count == null ? null : weight * count;
    } else if (_value(line, 'weightBasis') != 'row_total') {
      weight = null;
    }
    String show(double? value, String unit) => value == null || !value.isFinite
        ? s.deliveryBasisUnknown
        : '${value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '')} $unit';
    return (show(volume, 'CBM'), show(weight, 'kg'));
  }

  bool _usesTotal(ReviewJson line) =>
      _totalOnly[line['receiptLineId']] ??
      _value(line, 'unitsPerCarton').isEmpty;

  bool get _validCorrections {
    try {
      _corrections();
      return true;
    } on FormatException {
      return false;
    } on StateError {
      return false;
    }
  }

  String _previewTotal(ReviewJson line) {
    final cartons = int.tryParse(_value(line, 'cartons'));
    final units = int.tryParse(_value(line, 'unitsPerCarton'));
    if (units != null && cartons != null) return (cartons * units).toString();
    return _value(line, 'totalUnits');
  }
}

class _ReplyPhotoThumbnail extends StatefulWidget {
  const _ReplyPhotoThumbnail({super.key, required this.load});

  final Future<Uint8List?> Function() load;

  @override
  State<_ReplyPhotoThumbnail> createState() => _ReplyPhotoThumbnailState();
}

class _ReplyPhotoThumbnailState extends State<_ReplyPhotoThumbnail> {
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 54,
    height: 54,
    child: WorkerPhotoPreview(loadPhoto: widget.load, compact: true),
  );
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
